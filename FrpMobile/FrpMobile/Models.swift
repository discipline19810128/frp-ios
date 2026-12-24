import Foundation

// MARK: - Transport protocol

enum TransportProtocol: String, CaseIterable, Identifiable, Codable {
    case tcp
    case quic
    case kcp
    case websocket
    case wss

    var id: String { rawValue }
}

// MARK: - Wire models
//
// These mirror the subset of the frp v1 client config schema that the UI
// exposes. Encoding them with JSONEncoder produces the JSON handed to the Go
// bridge (FrpCoreStart / FrpCoreReload), where frp's own strict config loader
// parses and validates it.

struct FrpClientConfig: Codable {
    var serverAddr: String
    var serverPort: Int
    var auth: Auth
    var transport: Transport
    var log: Log
    var proxies: [ProxyRule]
    var visitors: [VisitorRule]

    struct Auth: Codable {
        var method: String
        var token: String

        init(token: String) {
            self.method = "token"
            self.token = token
        }
    }

    struct Transport: Codable {
        var protocolName: String
        var tls: TLS

        enum CodingKeys: String, CodingKey {
            case protocolName = "protocol"
            case tls
        }
    }

    struct TLS: Codable {
        var enable: Bool
    }

    struct Log: Codable {
        var to: String
        var level: String

        init(level: String) {
            self.to = "console"
            self.level = level
        }
    }
}

// MARK: - Proxy rule (frpc "proxies")

struct ProxyRule: Identifiable, Hashable, Codable {
    enum RuleType: String, CaseIterable, Identifiable, Codable {
        case tcp
        case udp
        case http
        case https

        var id: String { rawValue }
    }

    var id = UUID()
    var name: String
    var type: RuleType
    var localIP: String
    var localPort: Int
    var remotePort: Int
    /// Comma separated list of custom domains (http/https only).
    var customDomainsText: String
    var subdomain: String

    init(
        id: UUID = UUID(),
        name: String,
        type: RuleType = .tcp,
        localIP: String = "127.0.0.1",
        localPort: Int = 22,
        remotePort: Int = 6000,
        customDomainsText: String = "",
        subdomain: String = ""
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.localIP = localIP
        self.localPort = localPort
        self.remotePort = remotePort
        self.customDomainsText = customDomainsText
        self.subdomain = subdomain
    }

    var customDomains: [String] {
        customDomainsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var summary: String {
        switch type {
        case .tcp, .udp:
            return "\(localIP):\(localPort) → frps:\(remotePort)"
        case .http, .https:
            let hosts = customDomains + (subdomain.isEmpty ? [] : ["\(subdomain).*"])
            return hosts.isEmpty ? "未配置域名" : hosts.joined(separator: ", ")
        }
    }

    var explanation: String {
        switch type {
        case .tcp, .udp:
            return "frpc 把 frps 上 remotePort 的流量转发到本机 localIP:localPort。"
        case .http, .https:
            return "通过 frps 的 vhost HTTP/HTTPS 端口按域名访问本机服务，需要填写 customDomains 或 subdomain。"
        }
    }

    // Only emit fields that exist for the selected frp proxy type; frpc runs in
    // strict mode and rejects unknown fields.
    enum CodingKeys: String, CodingKey {
        case name, type, localIP, localPort, remotePort, customDomains, subdomain
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = UUID()
        name = try c.decode(String.self, forKey: .name)
        type = try c.decodeIfPresent(RuleType.self, forKey: .type) ?? .tcp
        localIP = try c.decodeIfPresent(String.self, forKey: .localIP) ?? "127.0.0.1"
        localPort = try c.decodeIfPresent(Int.self, forKey: .localPort) ?? 22
        remotePort = try c.decodeIfPresent(Int.self, forKey: .remotePort) ?? 6000
        if let domains = try c.decodeIfPresent([String].self, forKey: .customDomains) {
            customDomainsText = domains.joined(separator: ", ")
        } else {
            customDomainsText = ""
        }
        subdomain = try c.decodeIfPresent(String.self, forKey: .subdomain) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(type.rawValue, forKey: .type)
        try c.encode(localIP, forKey: .localIP)
        try c.encode(localPort, forKey: .localPort)
        switch type {
        case .tcp, .udp:
            try c.encode(remotePort, forKey: .remotePort)
        case .http, .https:
            if !customDomains.isEmpty {
                try c.encode(customDomains, forKey: .customDomains)
            }
            if !subdomain.isEmpty {
                try c.encode(subdomain, forKey: .subdomain)
            }
        }
    }
}

// MARK: - Visitor rule (frpc "visitors")
//
// Visitors are the most useful mode on iPhone: frpc binds a local port on the
// phone (127.0.0.1:bindPort) and tunnels connections through frps to a service
// published by another frpc (e.g. an SSH or HTTP server behind NAT).

struct VisitorRule: Identifiable, Hashable, Codable {
    enum VisitorType: String, CaseIterable, Identifiable, Codable {
        case stcp
        case sudp
        case xtcp

        var id: String { rawValue }
    }

    var id = UUID()
    var name: String
    var type: VisitorType
    var serverName: String
    var secretKey: String
    var bindAddr: String
    var bindPort: Int

    init(
        id: UUID = UUID(),
        name: String,
        type: VisitorType = .stcp,
        serverName: String = "",
        secretKey: String = "",
        bindAddr: String = "127.0.0.1",
        bindPort: Int = 1080
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.serverName = serverName
        self.secretKey = secretKey
        self.bindAddr = bindAddr
        self.bindPort = bindPort
    }

    var summary: String {
        "127.0.0.1:\(bindPort) → \(serverName.isEmpty ? "?" : serverName)"
    }

    var explanation: String {
        "在本机 bindAddr:bindPort 监听，把连接经 frps 转发到 serverName 对应的 \(type.rawValue) 服务；secretKey 需与提供方一致。"
    }

    enum CodingKeys: String, CodingKey {
        case name, type, serverName, secretKey, bindAddr, bindPort
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = UUID()
        name = try c.decode(String.self, forKey: .name)
        type = try c.decodeIfPresent(VisitorType.self, forKey: .type) ?? .stcp
        serverName = try c.decodeIfPresent(String.self, forKey: .serverName) ?? ""
        secretKey = try c.decodeIfPresent(String.self, forKey: .secretKey) ?? ""
        bindAddr = try c.decodeIfPresent(String.self, forKey: .bindAddr) ?? "127.0.0.1"
        bindPort = try c.decodeIfPresent(Int.self, forKey: .bindPort) ?? 1080
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(type.rawValue, forKey: .type)
        try c.encode(serverName, forKey: .serverName)
        try c.encode(secretKey, forKey: .secretKey)
        try c.encode(bindAddr, forKey: .bindAddr)
        try c.encode(bindPort, forKey: .bindPort)
    }
}

// MARK: - Persistence

struct PersistedSettings: Codable {
    var serverAddr: String
    var serverPort: Int
    var token: String
    var transportProtocol: TransportProtocol
    var tlsEnable: Bool
    var logLevel: String
    var proxies: [ProxyRule]
    var visitors: [VisitorRule]
}

// MARK: - Runtime proxy status (decoded from FrpCoreProxyStatusJSON)

struct ProxyStatusItem: Codable, Identifiable {
    var name: String
    var type: String
    var status: String
    var err: String?
    var remoteAddr: String?

    var id: String { name }
}
