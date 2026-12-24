// Package core exposes the frpc client core to iOS through gomobile bind.
//
// It embeds frpc's client.Service (github.com/fatedier/frp/client), so the iOS
// app speaks the real frp protocol (TCP/QUIC/KCP/WebSocket, TLS, token/OIDC)
// without reimplementing any of it. The API surface is intentionally small and
// uses only types supported by gomobile bind: string, bool, error and one
// exported interface for the log callback.
//
// Typical Swift usage (gomobile bind with -prefix Frp):
//
//	let err = FrpCoreStart(configJSON)    // empty string means success
//	FrpCoreStop()
//	let text = FrpCoreLogs()
package core

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	goliblog "github.com/fatedier/golib/log"
	"github.com/samber/lo"

	"github.com/fatedier/frp/client"
	"github.com/fatedier/frp/pkg/config"
	"github.com/fatedier/frp/pkg/config/source"
	v1 "github.com/fatedier/frp/pkg/config/v1"
	"github.com/fatedier/frp/pkg/config/v1/validation"
	"github.com/fatedier/frp/pkg/policy/security"
	frplog "github.com/fatedier/frp/pkg/util/log"
	"github.com/fatedier/frp/pkg/util/version"
)

// Lifecycle status values returned by Status.
const (
	StatusStopped      = "stopped"
	StatusStarting     = "starting"
	StatusConnecting   = "connecting"
	StatusConnected    = "connected"
	StatusReconnecting = "reconnecting"
	StatusStopping     = "stopping"
	StatusError        = "error"
)

const (
	maxLogLines  = 500
	stopTimeout  = 5 * time.Second
	defaultLevel = "info"
)

// LogHandler receives one log line per call from frp's logger.
//
// Calls may come from arbitrary goroutines. Implementations that touch UIKit
// must dispatch to the main queue themselves, and must not call Start/Stop/
// Reload synchronously from inside OnLog (the log writer holds a lock while
// invoking the handler; dispatch those calls asynchronously instead).
type LogHandler interface {
	// OnLog is called for every log line emitted by the embedded frpc client.
	OnLog(line string)
}

type ringBuffer struct {
	mu    sync.Mutex
	lines []string
	next  int
	full  bool
}

func newRingBuffer(size int) *ringBuffer {
	return &ringBuffer{lines: make([]string, size)}
}

func (r *ringBuffer) add(line string) {
	r.mu.Lock()
	r.lines[r.next] = line
	r.next = (r.next + 1) % len(r.lines)
	if r.next == 0 {
		r.full = true
	}
	r.mu.Unlock()
}

func (r *ringBuffer) reset() {
	r.mu.Lock()
	for i := range r.lines {
		r.lines[i] = ""
	}
	r.next = 0
	r.full = false
	r.mu.Unlock()
}

func (r *ringBuffer) snapshot() []string {
	r.mu.Lock()
	defer r.mu.Unlock()
	if !r.full {
		out := make([]string, 0, r.next)
		for i := 0; i < r.next; i++ {
			if r.lines[i] != "" {
				out = append(out, r.lines[i])
			}
		}
		return out
	}
	out := make([]string, 0, len(r.lines))
	for i := 0; i < len(r.lines); i++ {
		out = append(out, r.lines[(r.next+i)%len(r.lines)])
	}
	return out
}

var (
	// opMu serializes Start/Stop/Reload so two lifecycle operations never
	// race each other.
	opMu sync.Mutex

	// stateMu protects the fields below. It is never held while calling into
	// client.Service or while invoking user callbacks.
	stateMu       sync.Mutex
	svc           *client.Service
	cancel        context.CancelCauseFunc
	done          chan struct{}
	status        = StatusStopped
	lastErr       string
	everConnected bool
	stopping      bool
	proxyNames    []string

	logs = newRingBuffer(maxLogLines)

	handlerMu sync.RWMutex
	handler   LogHandler
)

// bridgeLogWriter adapts frp's structured logger to the in-app ring buffer,
// the optional LogHandler callback and lightweight connection status tracking.
type bridgeLogWriter struct{}

func (w *bridgeLogWriter) Write(p []byte) (int, error) {
	text := strings.TrimRight(string(p), "\r\n")
	for _, line := range strings.Split(text, "\n") {
		line = strings.TrimRight(line, "\r")
		if line == "" {
			continue
		}
		recordLog(line)
	}
	return len(p), nil
}

func recordLog(line string) {
	logs.add(line)

	stateMu.Lock()
	switch {
	case strings.Contains(line, "login to server success"):
		if svc != nil && !stopping {
			everConnected = true
			status = StatusConnected
		}
	case strings.Contains(line, "connect to server error"):
		if svc != nil && !stopping {
			if everConnected {
				status = StatusReconnecting
			} else {
				status = StatusConnecting
			}
		}
	case strings.Contains(line, "try to connect to server"):
		if svc != nil && !stopping {
			if everConnected {
				status = StatusReconnecting
			} else {
				status = StatusConnecting
			}
		}
	}
	stateMu.Unlock()

	handlerMu.RLock()
	h := handler
	handlerMu.RUnlock()
	if h != nil {
		h.OnLog(line)
	}
}

func appendInternalLog(msg string) {
	recordLog(time.Now().Format("2006-01-02 15:04:05.000") + " [W] " + msg)
}

func configureLogger(level string) {
	if level == "" {
		level = defaultLevel
	}
	lvl, err := goliblog.ParseLevel(level)
	if err != nil {
		lvl = goliblog.InfoLevel
	}
	// Replace the package-level logger used by every frp package. Logs go to
	// the in-memory ring buffer and the LogHandler instead of stdout/files.
	frplog.Logger = goliblog.New(
		goliblog.WithCaller(true),
		goliblog.AddCallerSkip(1),
		goliblog.WithLevel(lvl),
		goliblog.WithOutput(&bridgeLogWriter{}),
	)
}

type parsedConfig struct {
	common     *v1.ClientCommonConfig
	aggregator *source.Aggregator
	proxyNames []string
}

// parseConfig uses frp's own loader, so templates, defaults, proxy/visitor
// decoding and validation behave exactly like the frpc binary.
//
// The config is passed as JSON (all frp config formats are JSON-compatible;
// the iOS app builds JSON with Codable). The loader needs a file path because
// it supports template rendering and include files, so the payload is written
// to a short-lived private temp file inside the app sandbox.
func parseConfig(configJSON string) (*parsedConfig, error) {
	if strings.TrimSpace(configJSON) == "" {
		return nil, errors.New("empty config")
	}

	dir, err := os.MkdirTemp("", "frpc-ios-config-")
	if err != nil {
		return nil, fmt.Errorf("create temp dir: %w", err)
	}
	defer os.RemoveAll(dir)

	cfgPath := filepath.Join(dir, "frpc.json")
	if err := os.WriteFile(cfgPath, []byte(configJSON), 0o600); err != nil {
		return nil, fmt.Errorf("write temp config: %w", err)
	}

	result, err := config.LoadClientConfigResult(cfgPath, true)
	if err != nil {
		return nil, fmt.Errorf("parse config: %w", err)
	}
	if result.Common == nil {
		return nil, errors.New("config has no common section")
	}
	common := result.Common

	// iOS-specific guards and overrides.
	if common.VirtualNet.Address != "" {
		return nil, errors.New("virtualNet is not supported on iOS (TUN devices are unavailable in the app sandbox)")
	}
	if len(common.IncludeConfigFiles) > 0 {
		return nil, errors.New("includes are not supported in the iOS client; embed all rules in the config")
	}
	if common.Store.IsEnabled() {
		return nil, errors.New("config store is not supported in the iOS client")
	}

	// A mobile client should stay alive and keep retrying when the server is
	// temporarily unreachable (e.g. while switching Wi-Fi/cellular).
	common.LoginFailExit = lo.ToPtr(false)
	// No local admin/metrics HTTP server on iOS.
	common.WebServer.Port = 0
	common.WebServer.PprofEnable = false
	common.MetricsServer.Port = 0
	common.MetricsServer.PprofEnable = false
	// Logs are captured in-process; never write log files to the sandbox.
	common.Log.To = "console"
	common.Log.DisablePrintColor = true
	if err := common.Complete(); err != nil {
		return nil, fmt.Errorf("complete config: %w", err)
	}

	// Mirror cmd/frpc/sub/root.go: validate a filtered/completed copy, while
	// the aggregator stores the raw entries (client.Service filters and
	// completes them again on startup and reload).
	proxyCfgs, visitorCfgs := result.Proxies, result.Visitors
	checkedProxies, checkedVisitors := config.FilterClientConfigurers(common, proxyCfgs, visitorCfgs)
	checkedProxies = config.CompleteProxyConfigurers(checkedProxies)
	checkedVisitors = config.CompleteVisitorConfigurers(checkedVisitors)

	req := validation.GetClientConfigRequirements(common, checkedProxies, checkedVisitors)
	if req.VirtualNet {
		return nil, errors.New("virtualNet plugins are not supported on iOS")
	}

	unsafeFeatures := security.NewUnsafeFeatures(nil)
	if _, err := validation.ValidateAllClientConfig(common, checkedProxies, checkedVisitors, unsafeFeatures); err != nil {
		return nil, fmt.Errorf("invalid config: %w", err)
	}

	configSource := source.NewConfigSource()
	if err := configSource.ReplaceAll(proxyCfgs, visitorCfgs); err != nil {
		return nil, fmt.Errorf("invalid config: %w", err)
	}

	names := make([]string, 0, len(checkedProxies))
	for _, p := range checkedProxies {
		names = append(names, p.GetBaseConfig().Name)
	}

	return &parsedConfig{
		common:     common,
		aggregator: source.NewAggregator(configSource),
		proxyNames: names,
	}, nil
}

// Version returns the embedded frp version.
func Version() string {
	return version.Full()
}

// SetLogHandler installs the callback that receives log lines. Pass nil to
// remove it. Lines are always kept in an in-memory ring buffer, readable with
// Logs.
func SetLogHandler(h LogHandler) {
	handlerMu.Lock()
	handler = h
	handlerMu.Unlock()
}

// Logs returns the buffered log lines joined by newlines (most recent last).
func Logs() string {
	return strings.Join(logs.snapshot(), "\n")
}

// ClearLogs empties the in-memory log buffer.
func ClearLogs() {
	logs.reset()
}

// ValidateConfig parses and validates a config JSON using frp's own config
// loader and validator, without starting anything. It returns an empty string
// on success or a human-readable error message on failure.
//
// Error-returning variants are exposed as strings instead of Go errors so the
// generated Objective-C function signatures are plain NSString* returns and
// import identically across Swift versions (no NSError** convention to guess).
func ValidateConfig(configJSON string) string {
	if _, err := parseConfig(configJSON); err != nil {
		return err.Error()
	}
	return ""
}

// Status returns the current lifecycle status: stopped, starting, connecting,
// connected, reconnecting, stopping or error. "connecting", "connected" and
// "reconnecting" are derived from frpc's log output while the service runs.
func Status() string {
	stateMu.Lock()
	defer stateMu.Unlock()
	return status
}

// LastError returns the error message from the most recent unexpected stop.
func LastError() string {
	stateMu.Lock()
	defer stateMu.Unlock()
	return lastErr
}

// IsRunning reports whether a frpc service goroutine is currently active.
func IsRunning() bool {
	stateMu.Lock()
	defer stateMu.Unlock()
	return svc != nil && status != StatusStopping && status != StatusStopped
}

// Start validates configJSON and starts frpc in the background. It returns an
// empty string on success or an error message if the config is invalid or the
// service cannot be created.
//
// Connection failures and reconnects are reported asynchronously via Status,
// LastError and the log stream, because loginFailExit is forced to false and
// the client keeps retrying until Stop is called.
//
// Calling Start while already running restarts the client with the new config.
func Start(configJSON string) string {
	cfg, err := parseConfig(configJSON)
	if err != nil {
		return err.Error()
	}

	opMu.Lock()
	defer opMu.Unlock()

	stopLocked()
	if err := startLocked(cfg); err != nil {
		return err.Error()
	}
	return ""
}

// Stop stops the running frpc service and waits (up to a few seconds) for it
// to release its connections and local listeners. It is safe to call when
// already stopped.
func Stop() {
	opMu.Lock()
	defer opMu.Unlock()
	stopLocked()
}

// Reload applies a new config. It returns an empty string on success or an
// error message on failure.
//
// frpc's Service.UpdateConfigSource only hot-swaps proxies/visitors and keeps
// the original server address, credentials and transport settings, so Reload
// performs a full stop + start. That makes every field (server, token,
// protocol, TLS, rules) take effect predictably.
func Reload(configJSON string) string {
	cfg, err := parseConfig(configJSON)
	if err != nil {
		return err.Error()
	}

	opMu.Lock()
	defer opMu.Unlock()

	stateMu.Lock()
	running := svc != nil
	stateMu.Unlock()
	if !running {
		// Nothing to reload; the config was validated above.
		return ""
	}

	stopLocked()
	if err := startLocked(cfg); err != nil {
		return err.Error()
	}
	return ""
}

func startLocked(cfg *parsedConfig) error {
	configureLogger(cfg.common.Log.Level)

	stateMu.Lock()
	lastErr = ""
	everConnected = false
	stopping = false
	status = StatusStarting
	stateMu.Unlock()

	svr, err := client.NewService(client.ServiceOptions{
		Common:                 cfg.common,
		ConfigSourceAggregator: cfg.aggregator,
		UnsafeFeatures:         security.NewUnsafeFeatures(nil),
	})
	if err != nil {
		setError(err)
		return err
	}

	ctx, cancelFn := context.WithCancelCause(context.Background())
	doneCh := make(chan struct{})

	stateMu.Lock()
	svc = svr
	cancel = cancelFn
	done = doneCh
	status = StatusConnecting
	proxyNames = cfg.proxyNames
	stateMu.Unlock()

	go func() {
		runErr := svr.Run(ctx)
		close(doneCh)

		var unexpectedErr error
		stateMu.Lock()
		if svc == svr && !stopping {
			// Run returned on its own (not via stopLocked, which sets stopping,
			// waits for doneCh and then clears the state itself).
			svc = nil
			cancel = nil
			done = nil
			proxyNames = nil
			if runErr != nil {
				lastErr = runErr.Error()
				status = StatusError
				unexpectedErr = runErr
			} else {
				status = StatusStopped
			}
		}
		stateMu.Unlock()

		if unexpectedErr != nil {
			recordLog(fmt.Sprintf("frpc stopped with error: %v", unexpectedErr))
		}
	}()

	return nil
}

func stopLocked() {
	stateMu.Lock()
	svr := svc
	doneCh := done
	cancelFn := cancel
	if svr == nil {
		stateMu.Unlock()
		return
	}
	stopping = true
	status = StatusStopping
	stateMu.Unlock()

	// GracefulClose cancels Run's context and tears down control connections,
	// proxies/visitors and any local listeners. Run's deferred stop() does the
	// cleanup before returning.
	if cancelFn != nil {
		cancelFn(nil)
	}
	svr.GracefulClose(0)

	timedOut := false
	select {
	case <-doneCh:
	case <-time.After(stopTimeout):
		timedOut = true
	}

	stateMu.Lock()
	if svc == svr {
		svc = nil
		cancel = nil
		done = nil
		proxyNames = nil
	}
	stopping = false
	status = StatusStopped
	stateMu.Unlock()

	if timedOut {
		appendInternalLog("frpc did not stop within timeout; the service may still be closing")
	}
}

func setError(err error) {
	stateMu.Lock()
	if svc == nil {
		status = StatusError
		lastErr = err.Error()
	}
	stateMu.Unlock()
}

// ProxyStatus describes the runtime state of one configured proxy.
type ProxyStatus struct {
	Name       string `json:"name"`
	Type       string `json:"type"`
	Status     string `json:"status"`
	Err        string `json:"err,omitempty"`
	RemoteAddr string `json:"remoteAddr,omitempty"`
}

// ProxyStatusJSON returns a JSON array describing the runtime state of each
// configured proxy (new, wait start, running, start error, ...). Returns "[]"
// when the service is not running.
func ProxyStatusJSON() string {
	stateMu.Lock()
	svr := svc
	names := append([]string(nil), proxyNames...)
	stateMu.Unlock()

	out := make([]ProxyStatus, 0, len(names))
	if svr != nil {
		exporter := svr.StatusExporter()
		for _, name := range names {
			ws, ok := exporter.GetProxyStatus(name)
			if !ok || ws == nil {
				out = append(out, ProxyStatus{Name: name, Status: "unknown"})
				continue
			}
			out = append(out, ProxyStatus{
				Name:       ws.Name,
				Type:       ws.Type,
				Status:     ws.Phase,
				Err:        ws.Err,
				RemoteAddr: ws.RemoteAddr,
			})
		}
	}
	b, err := json.Marshal(out)
	if err != nil {
		return "[]"
	}
	return string(b)
}
