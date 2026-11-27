import Foundation

public enum ProxyProtocol: String, Codable, CaseIterable, Sendable {
    case vless
    case vmess
    case trojan
    case shadowsocks
    case hysteria2
    case tuic
    case socks
    case http

    public var displayName: String {
        switch self {
        case .vless: return "VLESS"
        case .vmess: return "VMess"
        case .trojan: return "Trojan"
        case .shadowsocks: return "SS"
        case .hysteria2: return "Hysteria2"
        case .tuic: return "TUIC"
        case .socks: return "SOCKS5"
        case .http: return "HTTP"
        }
    }
}

public enum TransportType: String, Codable, Sendable {
    case tcp
    case ws
    case grpc
    case http
    case httpupgrade
}

public struct TransportConfig: Codable, Equatable, Hashable, Sendable {
    public var type: TransportType
    public var path: String?
    public var host: String?
    public var serviceName: String?

    public init(type: TransportType = .tcp, path: String? = nil, host: String? = nil, serviceName: String? = nil) {
        self.type = type
        self.path = path
        self.host = host
        self.serviceName = serviceName
    }
}

public struct TLSConfig: Codable, Equatable, Hashable, Sendable {
    public var enabled: Bool
    public var serverName: String?
    public var insecure: Bool
    public var alpn: [String]
    public var fingerprint: String?
    public var realityPublicKey: String?
    public var realityShortId: String?

    public init(
        enabled: Bool = false,
        serverName: String? = nil,
        insecure: Bool = false,
        alpn: [String] = [],
        fingerprint: String? = nil,
        realityPublicKey: String? = nil,
        realityShortId: String? = nil
    ) {
        self.enabled = enabled
        self.serverName = serverName
        self.insecure = insecure
        self.alpn = alpn
        self.fingerprint = fingerprint
        self.realityPublicKey = realityPublicKey
        self.realityShortId = realityShortId
    }
}

public struct ProxyNode: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var protocolType: ProxyProtocol
    public var server: String
    public var port: Int
    public var uuid: String?
    public var password: String?
    public var method: String?
    public var flow: String?
    public var alterId: Int?
    public var security: String?
    public var tls: TLSConfig
    public var transport: TransportConfig
    public var congestionControl: String?
    public var upMbps: Int?
    public var downMbps: Int?
    public var obfsType: String?
    public var obfsPassword: String?
    public var udpRelayMode: String?
    public var subscriptionId: UUID?
    public var rawSingBoxOutbound: [String: JSONValue]?

    public init(
        id: UUID = UUID(),
        name: String,
        protocolType: ProxyProtocol,
        server: String,
        port: Int,
        uuid: String? = nil,
        password: String? = nil,
        method: String? = nil,
        flow: String? = nil,
        alterId: Int? = nil,
        security: String? = nil,
        tls: TLSConfig = TLSConfig(),
        transport: TransportConfig = TransportConfig(),
        congestionControl: String? = nil,
        upMbps: Int? = nil,
        downMbps: Int? = nil,
        obfsType: String? = nil,
        obfsPassword: String? = nil,
        udpRelayMode: String? = nil,
        subscriptionId: UUID? = nil,
        rawSingBoxOutbound: [String: JSONValue]? = nil
    ) {
        self.id = id
        self.name = name
        self.protocolType = protocolType
        self.server = server
        self.port = port
        self.uuid = uuid
        self.password = password
        self.method = method
        self.flow = flow
        self.alterId = alterId
        self.security = security
        self.tls = tls
        self.transport = transport
        self.congestionControl = congestionControl
        self.upMbps = upMbps
        self.downMbps = downMbps
        self.obfsType = obfsType
        self.obfsPassword = obfsPassword
        self.udpRelayMode = udpRelayMode
        self.subscriptionId = subscriptionId
        self.rawSingBoxOutbound = rawSingBoxOutbound
    }
}

public struct SubscriptionUsage: Codable, Equatable, Sendable {
    public var upload: Int64
    public var download: Int64
    public var total: Int64
    public var expireTimestamp: TimeInterval?

    public init(upload: Int64 = 0, download: Int64 = 0, total: Int64 = 0, expireTimestamp: TimeInterval? = nil) {
        self.upload = upload
        self.download = download
        self.total = total
        self.expireTimestamp = expireTimestamp
    }

    public var used: Int64 { upload + download }
    public var progress: Double {
        guard total > 0 else { return 0 }
        return min(1.0, max(0.0, Double(used) / Double(total)))
    }
}

public struct Subscription: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var url: String
    public var lastUpdated: Date
    public var usage: SubscriptionUsage?

    public init(id: UUID = UUID(), name: String, url: String, lastUpdated: Date = Date(), usage: SubscriptionUsage? = nil) {
        self.id = id
        self.name = name
        self.url = url
        self.lastUpdated = lastUpdated
        self.usage = usage
    }
}

public enum ProxyMode: String, Codable, CaseIterable, Sendable {
    case rule = "rule"
    case global = "global"
    case direct = "direct"

    public var title: String {
        switch self {
        case .rule: return "智能分流"
        case .global: return "全局代理"
        case .direct: return "全部直连"
        }
    }
}

public struct RoutingToggles: Codable, Equatable, Sendable {
    public var cnDirect: Bool
    public var aiGroup: Bool
    public var appleAndLanDirect: Bool
    public var adBlock: Bool

    public init(
        cnDirect: Bool = true,
        aiGroup: Bool = true,
        appleAndLanDirect: Bool = true,
        adBlock: Bool = true
    ) {
        self.cnDirect = cnDirect
        self.aiGroup = aiGroup
        self.appleAndLanDirect = appleAndLanDirect
        self.adBlock = adBlock
    }
}

public enum CustomRuleType: String, Codable, CaseIterable, Sendable {
    case domainSuffix = "domain_suffix"
    case domainKeyword = "domain_keyword"
    case ipCIDR = "ip_cidr"
    case processName = "process_name"

    public var title: String {
        switch self {
        case .domainSuffix: return "域名后缀"
        case .domainKeyword: return "域名关键字"
        case .ipCIDR: return "IP 段 (CIDR)"
        case .processName: return "应用进程名"
        }
    }
}

public enum CustomRuleAction: String, Codable, CaseIterable, Sendable {
    case proxy = "Proxy"
    case ai = "AI"
    case direct = "DIRECT"
    case reject = "REJECT"

    public var title: String {
        switch self {
        case .proxy: return "走代理 (Proxy)"
        case .ai: return "走 AI 专线"
        case .direct: return "直接连接"
        case .reject: return "拦截屏蔽"
        }
    }
}

public struct CustomRule: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var type: CustomRuleType
    public var value: String
    public var action: CustomRuleAction
    public var enabled: Bool

    public init(id: UUID = UUID(), type: CustomRuleType, value: String, action: CustomRuleAction, enabled: Bool = true) {
        self.id = id
        self.type = type
        self.value = value
        self.action = action
        self.enabled = enabled
    }
}

public enum RuleSetMirror: String, Codable, CaseIterable, Sendable {
    case jsdelivr = "jsdelivr"
    case github = "github"

    public var title: String {
        switch self {
        case .jsdelivr: return "jsDelivr CDN（国内推荐）"
        case .github: return "GitHub Raw（官方源）"
        }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var mixedPort: Int
    public var clashAPIPort: Int
    public var clashAPISecret: String
    public var allowLAN: Bool
    public var systemProxyEnabled: Bool
    public var tunEnabled: Bool
    public var findProcess: Bool
    public var proxyMode: ProxyMode
    public var routingToggles: RoutingToggles
    public var ruleSetMirror: RuleSetMirror
    public var localDNS: String
    public var remoteDNS: String

    enum CodingKeys: String, CodingKey {
        case mixedPort, clashAPIPort, clashAPISecret, allowLAN, systemProxyEnabled, tunEnabled, findProcess, proxyMode, routingToggles, ruleSetMirror, localDNS, remoteDNS
    }

    public init(
        mixedPort: Int = 7890,
        clashAPIPort: Int = 19090,
        clashAPISecret: String = "singer-local",
        allowLAN: Bool = false,
        systemProxyEnabled: Bool = true,
        tunEnabled: Bool = false,
        findProcess: Bool = true,
        proxyMode: ProxyMode = .rule,
        routingToggles: RoutingToggles = RoutingToggles(),
        ruleSetMirror: RuleSetMirror = .jsdelivr,
        localDNS: String = "223.5.5.5",
        remoteDNS: String = "1.1.1.1"
    ) {
        self.mixedPort = mixedPort
        self.clashAPIPort = clashAPIPort
        self.clashAPISecret = clashAPISecret
        self.allowLAN = allowLAN
        self.systemProxyEnabled = systemProxyEnabled
        self.tunEnabled = tunEnabled
        self.findProcess = findProcess
        self.proxyMode = proxyMode
        self.routingToggles = routingToggles
        self.ruleSetMirror = ruleSetMirror
        self.localDNS = localDNS
        self.remoteDNS = remoteDNS
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        self.mixedPort = try c.decodeIfPresent(Int.self, forKey: .mixedPort) ?? defaults.mixedPort
        self.clashAPIPort = try c.decodeIfPresent(Int.self, forKey: .clashAPIPort) ?? defaults.clashAPIPort
        self.clashAPISecret = try c.decodeIfPresent(String.self, forKey: .clashAPISecret) ?? defaults.clashAPISecret
        self.allowLAN = try c.decodeIfPresent(Bool.self, forKey: .allowLAN) ?? defaults.allowLAN
        self.systemProxyEnabled = try c.decodeIfPresent(Bool.self, forKey: .systemProxyEnabled) ?? defaults.systemProxyEnabled
        self.tunEnabled = try c.decodeIfPresent(Bool.self, forKey: .tunEnabled) ?? defaults.tunEnabled
        self.findProcess = try c.decodeIfPresent(Bool.self, forKey: .findProcess) ?? defaults.findProcess
        self.proxyMode = try c.decodeIfPresent(ProxyMode.self, forKey: .proxyMode) ?? defaults.proxyMode
        self.routingToggles = try c.decodeIfPresent(RoutingToggles.self, forKey: .routingToggles) ?? defaults.routingToggles
        self.ruleSetMirror = try c.decodeIfPresent(RuleSetMirror.self, forKey: .ruleSetMirror) ?? defaults.ruleSetMirror
        self.localDNS = try c.decodeIfPresent(String.self, forKey: .localDNS) ?? defaults.localDNS
        self.remoteDNS = try c.decodeIfPresent(String.self, forKey: .remoteDNS) ?? defaults.remoteDNS
    }
}

public struct PersistedState: Codable, Equatable, Sendable {
    public var subscriptions: [Subscription]
    public var nodes: [ProxyNode]
    public var selectedProxyTag: String
    public var selectedAITag: String
    public var customRules: [CustomRule]
    public var settings: AppSettings

    public init(
        subscriptions: [Subscription] = [],
        nodes: [ProxyNode] = [],
        selectedProxyTag: String = "Auto",
        selectedAITag: String = "Proxy",
        customRules: [CustomRule] = [],
        settings: AppSettings = AppSettings()
    ) {
        self.subscriptions = subscriptions
        self.nodes = nodes
        self.selectedProxyTag = selectedProxyTag
        self.selectedAITag = selectedAITag
        self.customRules = customRules
        self.settings = settings
    }
}

/// Lightweight JSON container for preserving arbitrary sing-box outbound fields.
public enum JSONValue: Codable, Equatable, Hashable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? container.decode(Int.self) {
            self = .int(i)
        } else if let d = try? container.decode(Double.self) {
            self = .double(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let a = try? container.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? container.decode([String: JSONValue].self) {
            self = .object(o)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let v): try container.encode(v)
        case .int(let v): try container.encode(v)
        case .double(let v): try container.encode(v)
        case .bool(let v): try container.encode(v)
        case .array(let v): try container.encode(v)
        case .object(let v): try container.encode(v)
        case .null: try container.encodeNil()
        }
    }

    public func toAny() -> Any {
        switch self {
        case .string(let v): return v
        case .int(let v): return v
        case .double(let v): return v
        case .bool(let v): return v
        case .array(let v): return v.map { $0.toAny() }
        case .object(let v): return v.mapValues { $0.toAny() }
        case .null: return NSNull()
        }
    }

    public static func fromAny(_ any: Any) -> JSONValue {
        switch any {
        case let v as Bool: return .bool(v)
        case let v as Int: return .int(v)
        case let v as Double: return .double(v)
        case let v as String: return .string(v)
        case let v as [Any]: return .array(v.map { fromAny($0) })
        case let v as [String: Any]: return .object(v.mapValues { fromAny($0) })
        default: return .null
        }
    }
}
