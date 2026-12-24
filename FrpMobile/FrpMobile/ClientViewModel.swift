import Foundation
import Combine
import FrpCore

// ClientViewModel owns the SwiftUI state and is the only place that talks to
// the gomobile-generated FrpCore bridge.
//
// Symbol names below come from `gomobile bind -prefix Frp` (verified with
// gobind's generated FrpCore.objc.h):
//   FrpCoreStart(NSString *) -> NSString *        (empty = success)
//   FrpCoreReload(NSString *) -> NSString *
//   FrpCoreValidateConfig(NSString *) -> NSString *
//   FrpCoreStop(), FrpCoreStatus(), FrpCoreIsRunning(), FrpCoreLastError(),
//   FrpCoreLogs(), FrpCoreClearLogs(), FrpCoreProxyStatusJSON(), FrpCoreVersion()
//   FrpCoreSetLogHandler(id<FrpCoreLogHandler>)
//   protocol FrpCoreLogHandler { - (void)onLog:(NSString *)line; }

final class ClientViewModel: NSObject, ObservableObject {
    private static let storageKey = "frp.settings.v1"

    // Server settings
    @Published var serverAddr: String = "" { didSet { persist() } }
    @Published var serverPort: Int = 7000 { didSet { persist() } }
    @Published var token: String = "" { didSet { persist() } }
    @Published var transportProtocol: TransportProtocol = .tcp { didSet { persist() } }
    @Published var tlsEnable: Bool = true { didSet { persist() } }
    @Published var logLevel: String = "info" { didSet { persist() } }

    // Rules
    @Published var proxies: [ProxyRule] = [] { didSet { persist() } }
    @Published var visitors: [VisitorRule] = [] { didSet { persist() } }

    // Runtime state (read-only from the UI)
    @Published private(set) var status: String = FrpCoreStatusStopped
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var lastError: String = ""
    @Published private(set) var errorMessage: String?
    @Published private(set) var proxyStatuses: [ProxyStatusItem] = []
    @Published private(set) var logs: [String] = []

    private var timer: Timer?
    private var lastProxyStatusJSON: String = ""
    private var lastLogText: String = ""

    override init() {
        super.init()
        loadPersisted()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    deinit {
        timer?.invalidate()
    }

    // MARK: - Config building

    func wireConfig() -> FrpClientConfig {
        FrpClientConfig(
            serverAddr: serverAddr.trimmingCharacters(in: .whitespacesAndNewlines),
            serverPort: serverPort,
            auth: .init(token: token),
            transport: .init(protocolName: transportProtocol.rawValue, tls: .init(enable: tlsEnable)),
            log: .init(level: logLevel),
            proxies: proxies,
            visitors: visitors
        )
    }

    func configJSONString() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(wireConfig()),
              let text = String(data: data, encoding: .utf8) else {
            return ""
        }
        return text
    }

    // MARK: - Actions

    /// Validates the current form without starting frpc. Returns "" on success.
    func validateConfig() -> String {
        FrpCoreValidateConfig(configJSONString())
    }

    func start() {
        errorMessage = nil
        let err = FrpCoreStart(configJSONString())
        if !err.isEmpty {
            errorMessage = err
        }
        refresh()
    }

    func stop() {
        FrpCoreStop()
        errorMessage = nil
        refresh()
    }

    /// Restarts the client with the current form (all fields take effect).
    func reload() {
        errorMessage = nil
        let err = FrpCoreReload(configJSONString())
        if !err.isEmpty {
            errorMessage = err
        }
        refresh()
    }

    func clearLogs() {
        FrpCoreClearLogs()
        lastLogText = ""
        logs.removeAll()
    }

    func refresh() {
        let newStatus = FrpCoreStatus()
        if status != newStatus {
            status = newStatus
        }
        let running = FrpCoreIsRunning()
        if isRunning != running {
            isRunning = running
        }
        let newLastError = FrpCoreLastError()
        if lastError != newLastError {
            lastError = newLastError
        }
        let psJSON = FrpCoreProxyStatusJSON()
        if psJSON != lastProxyStatusJSON {
            lastProxyStatusJSON = psJSON
            if let data = psJSON.data(using: .utf8),
               let items = try? JSONDecoder().decode([ProxyStatusItem].self, from: data) {
                proxyStatuses = items
            } else {
                proxyStatuses = []
            }
        }
        // Poll the Go-side ring buffer instead of using the gomobile log
        // handler protocol: gobind generates a class and a protocol with the
        // same name, which Swift resolves to the class (cannot conform to it
        // from Swift), and polling also works across Swift/Xcode versions.
        let logText = FrpCoreLogs()
        if logText != lastLogText {
            lastLogText = logText
            logs = logText.isEmpty ? [] : logText.components(separatedBy: "\n")
        }
    }

    // MARK: - Persistence

    private func persist() {
        let settings = PersistedSettings(
            serverAddr: serverAddr,
            serverPort: serverPort,
            token: token,
            transportProtocol: transportProtocol,
            tlsEnable: tlsEnable,
            logLevel: logLevel,
            proxies: proxies,
            visitors: visitors
        )
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    private func loadPersisted() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              let settings = try? JSONDecoder().decode(PersistedSettings.self, from: data) else {
            return
        }
        serverAddr = settings.serverAddr
        serverPort = settings.serverPort
        token = settings.token
        transportProtocol = settings.transportProtocol
        tlsEnable = settings.tlsEnable
        logLevel = settings.logLevel
        proxies = settings.proxies
        visitors = settings.visitors
    }
}
