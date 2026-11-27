import Foundation

public struct ClashTrafficPoint: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let up: Int64
    public let down: Int64

    public init(id: UUID = UUID(), timestamp: Date = Date(), up: Int64, down: Int64) {
        self.id = id
        self.timestamp = timestamp
        self.up = up
        self.down = down
    }
}

public struct ClashTrafficResponse: Codable, Sendable {
    public let up: Int64
    public let down: Int64
}

public struct ClashConnectionsSnapshot: Codable, Sendable {
    public let downloadTotal: Int64
    public let uploadTotal: Int64
    public let connections: [ClashConnection]?

    public init(downloadTotal: Int64 = 0, uploadTotal: Int64 = 0, connections: [ClashConnection]? = nil) {
        self.downloadTotal = downloadTotal
        self.uploadTotal = uploadTotal
        self.connections = connections
    }
}

public struct ClashConnection: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let metadata: ClashConnectionMetadata
    public let upload: Int64
    public let download: Int64
    public let start: String
    public let chains: [String]
    public let rule: String
    public let rulePayload: String

    enum CodingKeys: String, CodingKey {
        case id, metadata, upload, download, start, chains, rule, rulePayload
    }

    public init(
        id: String,
        metadata: ClashConnectionMetadata = ClashConnectionMetadata(),
        upload: Int64 = 0,
        download: Int64 = 0,
        start: String = "",
        chains: [String] = [],
        rule: String = "",
        rulePayload: String = ""
    ) {
        self.id = id
        self.metadata = metadata
        self.upload = upload
        self.download = download
        self.start = start
        self.chains = chains
        self.rule = rule
        self.rulePayload = rulePayload
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.metadata = (try? container.decode(ClashConnectionMetadata.self, forKey: .metadata)) ?? ClashConnectionMetadata()
        self.upload = (try? container.decode(Int64.self, forKey: .upload)) ?? 0
        self.download = (try? container.decode(Int64.self, forKey: .download)) ?? 0
        self.start = (try? container.decode(String.self, forKey: .start)) ?? ""
        self.chains = (try? container.decode([String].self, forKey: .chains)) ?? []
        self.rule = (try? container.decode(String.self, forKey: .rule)) ?? ""
        self.rulePayload = (try? container.decode(String.self, forKey: .rulePayload)) ?? ""
    }

    public var displayHostOnly: String {
        if !metadata.host.isEmpty { return metadata.host }
        if !metadata.destinationIP.isEmpty { return metadata.destinationIP }
        return "未知目标"
    }

    public var displayDestination: String {
        if !metadata.host.isEmpty {
            return "\(metadata.host):\(metadata.destinationPort)"
        }
        if !metadata.destinationIP.isEmpty {
            return "\(metadata.destinationIP):\(metadata.destinationPort)"
        }
        return "未知目标"
    }

    public var displayProcess: String {
        if !metadata.process.isEmpty { return metadata.process }
        if !metadata.processPath.isEmpty {
            return URL(fileURLWithPath: metadata.processPath).lastPathComponent
        }
        return "系统 / 未知"
    }

    public var displayChain: String {
        chains.reversed().joined(separator: " → ")
    }
}

public struct ClosedConnectionRecord: Identifiable, Equatable, Sendable {
    public let id: String
    public let connection: ClashConnection
    public let closedAt: Date

    public init(connection: ClashConnection, closedAt: Date = Date()) {
        self.id = connection.id
        self.connection = connection
        self.closedAt = closedAt
    }
}

public struct ProcessDomainStat: Identifiable, Equatable, Sendable {
    public let id: String
    public let domain: String
    public let upload: Int64
    public let download: Int64
    public let activeCount: Int
    public let totalCount: Int
    public let lastChain: String
    public let lastRule: String
    public let lastSeen: Date

    public var totalTraffic: Int64 { upload + download }

    public init(
        domain: String,
        upload: Int64,
        download: Int64,
        activeCount: Int,
        totalCount: Int,
        lastChain: String,
        lastRule: String,
        lastSeen: Date
    ) {
        self.id = domain
        self.domain = domain
        self.upload = upload
        self.download = download
        self.activeCount = activeCount
        self.totalCount = totalCount
        self.lastChain = lastChain
        self.lastRule = lastRule
        self.lastSeen = lastSeen
    }
}

public struct ProcessTrafficSummary: Identifiable, Equatable, Sendable {
    public let id: String
    public let processName: String
    public let processPath: String
    public let activeCount: Int
    public let totalCount: Int
    public let upload: Int64
    public let download: Int64
    public let domains: [ProcessDomainStat]

    public var totalTraffic: Int64 { upload + download }

    public init(
        processName: String,
        processPath: String,
        activeCount: Int,
        totalCount: Int,
        upload: Int64,
        download: Int64,
        domains: [ProcessDomainStat]
    ) {
        self.id = processName
        self.processName = processName
        self.processPath = processPath
        self.activeCount = activeCount
        self.totalCount = totalCount
        self.upload = upload
        self.download = download
        self.domains = domains
    }
}

public struct TrackedRequest: Identifiable, Equatable, Sendable {
    public let id: String
    public let sequenceID: Int
    public var connection: ClashConnection
    public let startDate: Date
    public var closedAt: Date?
    public var isActive: Bool
    public var currentUpBps: Int64
    public var currentDownBps: Int64
    public var maxUpBps: Int64
    public var maxDownBps: Int64

    public init(
        id: String,
        sequenceID: Int,
        connection: ClashConnection,
        startDate: Date,
        closedAt: Date? = nil,
        isActive: Bool = true,
        currentUpBps: Int64 = 0,
        currentDownBps: Int64 = 0,
        maxUpBps: Int64 = 0,
        maxDownBps: Int64 = 0
    ) {
        self.id = id
        self.sequenceID = sequenceID
        self.connection = connection
        self.startDate = startDate
        self.closedAt = closedAt
        self.isActive = isActive
        self.currentUpBps = currentUpBps
        self.currentDownBps = currentDownBps
        self.maxUpBps = maxUpBps
        self.maxDownBps = maxDownBps
    }

    public var methodLabel: String {
        if connection.metadata.network.lowercased() == "udp" { return "UDP" }
        if connection.metadata.destinationPort == "443" { return "HTTPS" }
        if connection.metadata.destinationPort == "80" { return "HTTP" }
        return "TCP"
    }

    public func durationSeconds(now: Date = Date()) -> Int {
        max(0, Int((closedAt ?? now).timeIntervalSince(startDate)))
    }

    public var policyDisplay: String {
        connection.displayChain.isEmpty ? "DIRECT" : connection.displayChain
    }

    public var ruleTypeDisplay: String {
        connection.rule.isEmpty ? "FINAL" : connection.rule
    }

    public var rulePayloadDisplay: String {
        connection.rulePayload
    }
}

public struct HostTrafficSummary: Identifiable, Equatable, Sendable {
    public let id: String
    public let host: String
    public let activeCount: Int
    public let totalCount: Int
    public let upload: Int64
    public let download: Int64
    public let lastPolicy: String
    public let lastSeen: Date

    public var totalTraffic: Int64 { upload + download }

    public init(
        host: String,
        activeCount: Int,
        totalCount: Int,
        upload: Int64,
        download: Int64,
        lastPolicy: String,
        lastSeen: Date
    ) {
        self.id = host
        self.host = host
        self.activeCount = activeCount
        self.totalCount = totalCount
        self.upload = upload
        self.download = download
        self.lastPolicy = lastPolicy
        self.lastSeen = lastSeen
    }
}

public struct DeviceTrafficSummary: Identifiable, Equatable, Sendable {
    public let id: String
    public let sourceIP: String
    public let isLocal: Bool
    public let activeCount: Int
    public let totalCount: Int
    public let upload: Int64
    public let download: Int64

    public var totalTraffic: Int64 { upload + download }

    public init(
        sourceIP: String,
        isLocal: Bool,
        activeCount: Int,
        totalCount: Int,
        upload: Int64,
        download: Int64
    ) {
        self.id = sourceIP
        self.sourceIP = sourceIP
        self.isLocal = isLocal
        self.activeCount = activeCount
        self.totalCount = totalCount
        self.upload = upload
        self.download = download
    }
}

public struct ClashConnectionMetadata: Codable, Equatable, Sendable {
    public let network: String
    public let type: String
    public let sourceIP: String
    public let destinationIP: String
    public let sourcePort: String
    public let destinationPort: String
    public let host: String
    public let dnsMode: String
    public let process: String
    public let processPath: String

    enum CodingKeys: String, CodingKey {
        case network, type, sourceIP, destinationIP, sourcePort, destinationPort, host, dnsMode, process, processPath
    }

    public init(
        network: String = "",
        type: String = "",
        sourceIP: String = "",
        destinationIP: String = "",
        sourcePort: String = "",
        destinationPort: String = "",
        host: String = "",
        dnsMode: String = "",
        process: String = "",
        processPath: String = ""
    ) {
        self.network = network
        self.type = type
        self.sourceIP = sourceIP
        self.destinationIP = destinationIP
        self.sourcePort = sourcePort
        self.destinationPort = destinationPort
        self.host = host
        self.dnsMode = dnsMode
        self.process = process
        self.processPath = processPath
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.network = (try? c.decode(String.self, forKey: .network)) ?? ""
        self.type = (try? c.decode(String.self, forKey: .type)) ?? ""
        self.sourceIP = (try? c.decode(String.self, forKey: .sourceIP)) ?? ""
        self.destinationIP = (try? c.decode(String.self, forKey: .destinationIP)) ?? ""
        self.sourcePort = (try? c.decode(String.self, forKey: .sourcePort)) ?? ""
        self.destinationPort = (try? c.decode(String.self, forKey: .destinationPort)) ?? ""
        self.host = (try? c.decode(String.self, forKey: .host)) ?? ""
        self.dnsMode = (try? c.decode(String.self, forKey: .dnsMode)) ?? ""
        self.process = (try? c.decode(String.self, forKey: .process)) ?? ""
        self.processPath = (try? c.decode(String.self, forKey: .processPath)) ?? ""
    }
}

public struct ClashDelayResponse: Codable, Sendable {
    public let delay: Int?
    public let message: String?
}

public struct ClashProxiesResponse: Codable, Sendable {
    public let proxies: [String: ClashProxyInfo]
}

public struct ClashProxyInfo: Codable, Sendable {
    public let name: String?
    public let type: String?
    public let now: String?
    public let all: [String]?
}

public struct CoreLogEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let level: String
    public let message: String

    public init(id: UUID = UUID(), timestamp: Date = Date(), level: String, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.level = level.lowercased()
        self.message = message
    }
}

public struct ClashLogPayload: Codable, Sendable {
    public let type: String
    public let payload: String
}
