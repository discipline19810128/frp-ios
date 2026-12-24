package core

import (
	"context"
	"fmt"
	"io"
	"net"
	"strings"
	"sync"
	"testing"
	"time"

	v1 "github.com/fatedier/frp/pkg/config/v1"
	"github.com/fatedier/frp/server"
)

func freePort(t *testing.T) int {
	t.Helper()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("reserve port: %v", err)
	}
	defer l.Close()
	return l.Addr().(*net.TCPAddr).Port
}

func startEchoServer(t *testing.T) (int, func()) {
	t.Helper()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen echo: %v", err)
	}
	var wg sync.WaitGroup
	go func() {
		for {
			c, err := l.Accept()
			if err != nil {
				return
			}
			wg.Add(1)
			go func() {
				defer wg.Done()
				defer c.Close()
				_, _ = io.Copy(c, c)
			}()
		}
	}()
	return l.Addr().(*net.TCPAddr).Port, func() {
		_ = l.Close()
		wg.Wait()
	}
}

func startFRPS(t *testing.T, token string) (int, func()) {
	t.Helper()
	port := freePort(t)
	cfg := &v1.ServerConfig{
		BindAddr:      "127.0.0.1",
		BindPort:      port,
		ProxyBindAddr: "127.0.0.1",
		Auth: v1.AuthServerConfig{
			Method: v1.AuthMethodToken,
			Token:  token,
		},
		Log: v1.LogConfig{To: "console", Level: "error", DisablePrintColor: true},
	}
	if err := cfg.Complete(); err != nil {
		t.Fatalf("complete server config: %v", err)
	}
	svr, err := server.NewService(cfg)
	if err != nil {
		t.Fatalf("new frps service: %v", err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		svr.Run(ctx)
	}()

	// Wait until frps accepts connections.
	deadline := time.Now().Add(5 * time.Second)
	for {
		c, err := net.DialTimeout("tcp", fmt.Sprintf("127.0.0.1:%d", port), 200*time.Millisecond)
		if err == nil {
			_ = c.Close()
			break
		}
		if time.Now().After(deadline) {
			cancel()
			t.Fatalf("frps did not start listening: %v", err)
		}
		time.Sleep(50 * time.Millisecond)
	}

	return port, func() {
		cancel()
		<-done
	}
}

func clientConfig(serverPort, localPort, remotePort int, token string) string {
	return fmt.Sprintf(`{
  "serverAddr": "127.0.0.1",
  "serverPort": %d,
  "auth": {"method": "token", "token": %q},
  "transport": {
    "protocol": "tcp",
    "tls": {"enable": true},
    "dialServerTimeout": 3,
    "tcpMux": true,
    "heartbeatInterval": -1,
    "heartbeatTimeout": -1
  },
  "log": {"to": "console", "level": "debug"},
  "proxies": [
    {"name": "echo-tcp", "type": "tcp", "localIP": "127.0.0.1", "localPort": %d, "remotePort": %d}
  ]
}`, serverPort, token, localPort, remotePort)
}

func waitFor(t *testing.T, timeout time.Duration, desc string, cond func() bool) {
	t.Helper()
	deadline := time.Now().Add(timeout)
	for {
		if cond() {
			return
		}
		if time.Now().After(deadline) {
			t.Fatalf("timed out waiting for %s (status=%q lastErr=%q logs=%q)", desc, Status(), LastError(), Logs())
		}
		time.Sleep(50 * time.Millisecond)
	}
}

type collectingHandler struct {
	mu    sync.Mutex
	lines []string
}

func (h *collectingHandler) OnLog(line string) {
	h.mu.Lock()
	h.lines = append(h.lines, line)
	h.mu.Unlock()
}

func (h *collectingHandler) contains(substr string) bool {
	h.mu.Lock()
	defer h.mu.Unlock()
	for _, l := range h.lines {
		if strings.Contains(l, substr) {
			return true
		}
	}
	return false
}

func TestValidateConfig(t *testing.T) {
	valid := clientConfig(7000, 22, 6000, "secret")
	if errMsg := ValidateConfig(valid); errMsg != "" {
		t.Fatalf("valid config rejected: %s", errMsg)
	}

	cases := []struct {
		name   string
		config string
		want   string
	}{
		{name: "empty", config: "  ", want: "empty config"},
		{name: "bad json", config: `{"serverAddr":`, want: "parse config"},
		{name: "bad protocol", config: `{"serverAddr":"127.0.0.1","transport":{"protocol":"udp"}}`, want: "invalid config"},
		{name: "unknown proxy type", config: `{"serverAddr":"127.0.0.1","proxies":[{"name":"p","type":"nope"}]}`, want: "parse config"},
		{name: "virtualNet", config: `{"serverAddr":"127.0.0.1","featureGates":{"VirtualNet":true},"virtualNet":{"address":"100.86.0.1/24"}}`, want: "virtualNet is not supported on iOS"},
		{name: "store", config: `{"serverAddr":"127.0.0.1","store":{"path":"state.json"}}`, want: "config store is not supported"},
		{name: "missing token field type", config: `{"serverAddr":"127.0.0.1","auth":{"token":123}}`, want: "parse config"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			errMsg := ValidateConfig(tc.config)
			if errMsg == "" {
				t.Fatalf("expected error containing %q, got success", tc.want)
			}
			if !strings.Contains(errMsg, tc.want) {
				t.Fatalf("expected error containing %q, got %q", tc.want, errMsg)
			}
		})
	}
}

func TestParseConfigMobileOverrides(t *testing.T) {
	// loginFailExit defaults to true in frpc; a mobile client must override it
	// to false so it keeps retrying instead of exiting on the first failure.
	cfg, err := parseConfig(`{"serverAddr":"127.0.0.1","serverPort":7001,"webServer":{"port":7400},"metricsServer":{"port":7401},"log":{"to":"/tmp/frpc.log","level":"warn"}}`)
	if err != nil {
		t.Fatalf("parseConfig: %v", err)
	}
	if cfg.common.LoginFailExit == nil || *cfg.common.LoginFailExit {
		t.Fatalf("expected loginFailExit=false, got %v", cfg.common.LoginFailExit)
	}
	if cfg.common.WebServer.Port != 0 || cfg.common.MetricsServer.Port != 0 {
		t.Fatalf("expected admin/metrics listeners disabled, got web=%d metrics=%d", cfg.common.WebServer.Port, cfg.common.MetricsServer.Port)
	}
	if cfg.common.Log.To != "console" || cfg.common.Log.Level != "warn" {
		t.Fatalf("unexpected log config: %+v", cfg.common.Log)
	}
}

func TestStartStopEndToEnd(t *testing.T) {
	const token = "ios-test-token"
	echoPort, stopEcho := startEchoServer(t)
	defer stopEcho()

	frpsPort, stopFRPS := startFRPS(t, token)
	defer stopFRPS()

	remotePort := freePort(t)
	cfg := clientConfig(frpsPort, echoPort, remotePort, token)

	h := &collectingHandler{}
	SetLogHandler(h)
	defer SetLogHandler(nil)
	ClearLogs()

	if errMsg := Start(cfg); errMsg != "" {
		t.Fatalf("Start: %s", errMsg)
	}
	defer Stop()

	waitFor(t, 10*time.Second, "connected status", func() bool {
		return Status() == StatusConnected
	})
	if !IsRunning() {
		t.Fatalf("expected IsRunning()=true while connected")
	}
	if !h.contains("login to server success") {
		t.Fatalf("log handler did not receive login success; handler lines=%v", h.lines)
	}
	if !strings.Contains(Logs(), "login to server success") {
		t.Fatalf("Logs() missing login success: %q", Logs())
	}

	waitFor(t, 10*time.Second, "proxy running", func() bool {
		return strings.Contains(ProxyStatusJSON(), `"status":"running"`)
	})

	// The remote port exposed by frps must forward to our local echo server.
	var conn net.Conn
	var err error
	waitFor(t, 10*time.Second, "tcp proxy dial", func() bool {
		conn, err = net.DialTimeout("tcp", fmt.Sprintf("127.0.0.1:%d", remotePort), 500*time.Millisecond)
		return err == nil
	})
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(5 * time.Second))
	if _, err := conn.Write([]byte("hello frp ios")); err != nil {
		t.Fatalf("write through proxy: %v", err)
	}
	buf := make([]byte, len("hello frp ios"))
	if _, err := io.ReadFull(conn, buf); err != nil {
		t.Fatalf("read through proxy: %v", err)
	}
	if string(buf) != "hello frp ios" {
		t.Fatalf("echo mismatch: %q", string(buf))
	}
	_ = conn.Close()

	// Reload with an extra proxy rule must restart cleanly and keep working.
	newRemotePort := freePort(t)
	reloaded := fmt.Sprintf(`{
  "serverAddr": "127.0.0.1",
  "serverPort": %d,
  "auth": {"method": "token", "token": %q},
  "transport": {"protocol": "tcp", "tls": {"enable": true}, "dialServerTimeout": 3},
  "log": {"to": "console", "level": "debug"},
  "proxies": [
    {"name": "echo-tcp", "type": "tcp", "localIP": "127.0.0.1", "localPort": %d, "remotePort": %d}
  ]
}`, frpsPort, token, echoPort, newRemotePort)
	if errMsg := Reload(reloaded); errMsg != "" {
		t.Fatalf("Reload: %s", errMsg)
	}
	waitFor(t, 10*time.Second, "reloaded proxy", func() bool {
		c, err := net.DialTimeout("tcp", fmt.Sprintf("127.0.0.1:%d", newRemotePort), 300*time.Millisecond)
		if err == nil {
			_ = c.Close()
			return true
		}
		return false
	})

	Stop()
	if Status() != StatusStopped {
		t.Fatalf("expected status stopped after Stop, got %q (lastErr=%q)", Status(), LastError())
	}
	if IsRunning() {
		t.Fatal("expected IsRunning()=false after Stop")
	}
	if ProxyStatusJSON() != "[]" {
		t.Fatalf("expected empty proxy status after Stop, got %s", ProxyStatusJSON())
	}
}

func TestReloadWhenStoppedOnlyValidates(t *testing.T) {
	if errMsg := Reload(`{"serverAddr":"127.0.0.1","serverPort":7000}`); errMsg != "" {
		t.Fatalf("Reload while stopped should validate successfully: %s", errMsg)
	}
	if Status() != StatusStopped {
		t.Fatalf("expected stopped, got %q", Status())
	}
	if errMsg := Reload(`{invalid`); errMsg == "" {
		t.Fatal("expected validation error for invalid config")
	}
}

func TestStartInvalidConfigDoesNotRun(t *testing.T) {
	if errMsg := Start(`{"serverAddr":"127.0.0.1","transport":{"protocol":"udp"}}`); errMsg == "" {
		t.Fatal("expected Start to reject invalid transport protocol")
	}
	if IsRunning() {
		t.Fatal("service must not be running after failed Start")
	}
	if Status() != StatusStopped {
		t.Fatalf("expected stopped, got %q", Status())
	}
}
