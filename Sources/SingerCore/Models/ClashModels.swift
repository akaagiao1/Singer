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
