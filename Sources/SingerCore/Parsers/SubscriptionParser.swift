import Foundation

public struct ImportResult: Sendable {
    public let nodes: [ProxyNode]
    public let detectedFormat: String
    public let usage: SubscriptionUsage?
    public let suggestedName: String?

    public init(nodes: [ProxyNode], detectedFormat: String, usage: SubscriptionUsage? = nil, suggestedName: String? = nil) {
        self.nodes = nodes
        self.detectedFormat = detectedFormat
        self.usage = usage
        self.suggestedName = suggestedName
    }
}

public enum SubscriptionImportError: LocalizedError {
    case invalidURL
    case networkFailure(String)
    case emptyContent
    case unsupportedFormat

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "订阅链接格式无效，请检查是否以 http:// 或 https:// 开头。"
        case .networkFailure(let detail):
            return "拉取订阅失败：\(detail)"
        case .emptyContent:
            return "输入内容为空，没有找到可导入的节点。"
        case .unsupportedFormat:
            return "未能识别的内容格式。支持分享链接（vless/vmess/trojan/ss/hysteria2/tuic）、Base64 订阅、Clash YAML 或 sing-box JSON。"
        }
    }
}

public enum SubscriptionParser {
    private static let supportedSchemes = ["vless://", "vmess://", "trojan://", "ss://", "hysteria2://", "hy2://", "tuic://", "socks5://", "socks://", "http://", "https://"]

    public static func fetchAndParseSubscription(urlString: String, subscriptionId: UUID) async throws -> ImportResult {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw SubscriptionImportError.invalidURL
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        // Using clash-verge / sing-box friendly User-Agent so airports return complete Clash YAML or sing-box configs
        request.setValue("clash-verge/v2.0.0", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw SubscriptionImportError.networkFailure(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw SubscriptionImportError.networkFailure("服务器返回 HTTP \(http.statusCode)")
        }

        guard let rawText = String(data: data, encoding: .utf8), !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SubscriptionImportError.emptyContent
        }

        var usage: SubscriptionUsage?
        var suggestedName: String?
        if let http = response as? HTTPURLResponse {
            if let userInfo = headerValue(http, name: "subscription-userinfo") {
                usage = parseUserInfo(userInfo)
            }
            if let disposition = headerValue(http, name: "content-disposition") {
                suggestedName = parseFilename(disposition)
            }
        }
        if suggestedName == nil {
            suggestedName = url.host
        }

        let parsed = try parse(rawText, subscriptionId: subscriptionId)
        return ImportResult(
            nodes: parsed.nodes,
            detectedFormat: parsed.detectedFormat,
            usage: usage,
            suggestedName: suggestedName
        )
    }

    public static func parse(_ rawInput: String, subscriptionId: UUID? = nil) throws -> ImportResult {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SubscriptionImportError.emptyContent }

        // 1. Try sing-box JSON (`outbounds` array)
        if trimmed.hasPrefix("{"), let jsonData = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
           let outbounds = obj["outbounds"] as? [[String: Any]] {
            let nodes = parseSingBoxOutbounds(outbounds, subscriptionId: subscriptionId)
            if !nodes.isEmpty {
                return ImportResult(nodes: deduplicateTags(nodes), detectedFormat: "sing-box JSON")
            }
        }

        // 2. Try Clash YAML (`proxies:`)
        if trimmed.contains("proxies:") {
            let yamlNodes = ClashYAMLParser.parseNodes(from: trimmed, subscriptionId: subscriptionId)
            if !yamlNodes.isEmpty {
                return ImportResult(nodes: deduplicateTags(yamlNodes), detectedFormat: "Clash YAML")
            }
        }

        // 3. Try plain URI lines
        let directURINodes = parseURILines(trimmed, subscriptionId: subscriptionId)
        if !directURINodes.isEmpty {
            return ImportResult(nodes: deduplicateTags(directURINodes), detectedFormat: "节点分享链接")
        }

        // 4. Try Base64-decoded URI list
        if let decoded = decodeBase64Flexible(trimmed) {
            let decodedNodes = parseURILines(decoded, subscriptionId: subscriptionId)
            if !decodedNodes.isEmpty {
                return ImportResult(nodes: deduplicateTags(decodedNodes), detectedFormat: "Base64 订阅")
            }
            if decoded.contains("proxies:") {
                let yamlNodes = ClashYAMLParser.parseNodes(from: decoded, subscriptionId: subscriptionId)
                if !yamlNodes.isEmpty {
                    return ImportResult(nodes: deduplicateTags(yamlNodes), detectedFormat: "Base64 Clash YAML")
                }
            }
        }

        throw SubscriptionImportError.unsupportedFormat
    }

    public static func parseURILines(_ text: String, subscriptionId: UUID? = nil) -> [ProxyNode] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var nodes: [ProxyNode] = []

        for rawLine in normalized.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let lower = line.lowercased()
            if lower.hasPrefix("vless://") {
                if let n = parseVLESS(line, subscriptionId: subscriptionId) { nodes.append(n) }
            } else if lower.hasPrefix("vmess://") {
                if let n = parseVMess(line, subscriptionId: subscriptionId) { nodes.append(n) }
            } else if lower.hasPrefix("trojan://") {
                if let n = parseTrojan(line, subscriptionId: subscriptionId) { nodes.append(n) }
            } else if lower.hasPrefix("ss://") {
                if let n = parseShadowsocks(line, subscriptionId: subscriptionId) { nodes.append(n) }
            } else if lower.hasPrefix("hysteria2://") || lower.hasPrefix("hy2://") {
                if let n = parseHysteria2(line, subscriptionId: subscriptionId) { nodes.append(n) }
            } else if lower.hasPrefix("tuic://") {
                if let n = parseTUIC(line, subscriptionId: subscriptionId) { nodes.append(n) }
            } else if lower.hasPrefix("socks5://") || lower.hasPrefix("socks://") {
                if let n = parseSocksOrHTTP(line, protocolType: .socks, subscriptionId: subscriptionId) { nodes.append(n) }
            }
        }
        return nodes
    }

    // MARK: - URI Parsers

    private static func parseVLESS(_ uri: String, subscriptionId: UUID?) -> ProxyNode? {
        guard let parts = splitURI(uri),
              let uuid = parts.username, !uuid.isEmpty,
              let host = parts.host, !host.isEmpty,
              let port = parts.port else { return nil }

        let q = parts.query
        let security = (q["security"] ?? "").lowercased()
        let tlsEnabled = security == "tls" || security == "reality" || security == "xtls"
        let sni = nonEmpty(q["sni"]) ?? nonEmpty(q["peer"])
        let alpn = (q["alpn"] ?? "").split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let pbk = nonEmpty(q["pbk"])
        let sid = nonEmpty(q["sid"])
        let fp = nonEmpty(q["fp"]) ?? (pbk != nil ? "chrome" : nil)
        let insecure = q["allowInsecure"] == "1" || q["insecure"] == "1"

        let transport = parseTransportFromQuery(q)
        let name = nonEmpty(parts.fragment) ?? "\(host):\(port)"

        return ProxyNode(
            name: name,
            protocolType: .vless,
            server: host,
            port: port,
            uuid: uuid,
            flow: nonEmpty(q["flow"]),
            tls: TLSConfig(
                enabled: tlsEnabled,
                serverName: sni,
                insecure: insecure,
                alpn: alpn,
                fingerprint: fp,
                realityPublicKey: pbk,
                realityShortId: sid
            ),
            transport: transport,
            subscriptionId: subscriptionId
        )
    }

    private static func parseVMess(_ uri: String, subscriptionId: UUID?) -> ProxyNode? {
        let payload = String(uri.dropFirst("vmess://".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let decoded = decodeBase64Flexible(payload),
              let data = decoded.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        guard let server = jsonString(json["add"]),
              let uuid = jsonString(json["id"]),
              let port = jsonInt(json["port"]), port > 0 else { return nil }

        let ps = jsonString(json["ps"]) ?? "\(server):\(port)"
        let aid = jsonInt(json["aid"]) ?? 0
        let scy = jsonString(json["scy"]) ?? "auto"
        let net = (jsonString(json["net"]) ?? "tcp").lowercased()
        let tlsStr = (jsonString(json["tls"]) ?? "").lowercased()
        let tlsEnabled = tlsStr == "tls"
        let sni = jsonString(json["sni"]) ?? jsonString(json["host"])
        let host = jsonString(json["host"])
        let path = jsonString(json["path"]) ?? "/"
        let alpn = (jsonString(json["alpn"]) ?? "").split(separator: ",").map(String.init)
        let fp = jsonString(json["fp"])

        let transport: TransportConfig
        switch net {
        case "ws":
            transport = TransportConfig(type: .ws, path: path, host: host)
        case "grpc":
            transport = TransportConfig(type: .grpc, serviceName: path)
        case "h2", "http":
            transport = TransportConfig(type: .http, path: path, host: host)
        default:
            transport = TransportConfig(type: .tcp)
        }

        return ProxyNode(
            name: ps,
            protocolType: .vmess,
            server: server,
            port: port,
            uuid: uuid,
            alterId: aid,
            security: scy,
            tls: TLSConfig(enabled: tlsEnabled, serverName: sni, alpn: alpn, fingerprint: fp),
            transport: transport,
            subscriptionId: subscriptionId
        )
    }

    private static func parseTrojan(_ uri: String, subscriptionId: UUID?) -> ProxyNode? {
        guard let parts = splitURI(uri),
              let password = parts.username, !password.isEmpty,
              let host = parts.host, !host.isEmpty,
              let port = parts.port else { return nil }

        let q = parts.query
        let sni = nonEmpty(q["sni"]) ?? nonEmpty(q["peer"]) ?? host
        let alpn = (q["alpn"] ?? "").split(separator: ",").map(String.init)
        let insecure = q["allowInsecure"] == "1" || q["insecure"] == "1"
        let fp = nonEmpty(q["fp"])
        let name = nonEmpty(parts.fragment) ?? "\(host):\(port)"

        return ProxyNode(
            name: name,
            protocolType: .trojan,
            server: host,
            port: port,
            password: password,
            tls: TLSConfig(enabled: true, serverName: sni, insecure: insecure, alpn: alpn, fingerprint: fp),
            transport: parseTransportFromQuery(q),
            subscriptionId: subscriptionId
        )
    }

    private static func parseShadowsocks(_ uri: String, subscriptionId: UUID?) -> ProxyNode? {
        // Supports both SIP002 (`ss://base64(method:pass)@host:port#name` or `ss://method:pass@host:port#name`)
        // and legacy (`ss://base64(method:pass@host:port)#name`)
        var body = String(uri.dropFirst("ss://".count))
        var fragmentName: String?
        if let hashIdx = body.firstIndex(of: "#") {
            fragmentName = String(body[body.index(after: hashIdx)...]).removingPercentEncoding
            body = String(body[..<hashIdx])
        }
        // Strip optional plugin query
        if let qIdx = body.firstIndex(of: "?") {
            body = String(body[..<qIdx])
        }

        if body.contains("@") {
            guard let atIdx = body.lastIndex(of: "@") else { return nil }
            let userInfoRaw = String(body[..<atIdx])
            let hostPortRaw = String(body[body.index(after: atIdx)...])
            guard let (host, port) = splitHostPort(hostPortRaw) else { return nil }

            let decodedUser = decodeBase64Flexible(userInfoRaw) ?? (userInfoRaw.removingPercentEncoding ?? userInfoRaw)
            guard let colonIdx = decodedUser.firstIndex(of: ":") else { return nil }
            let method = String(decodedUser[..<colonIdx])
            let password = String(decodedUser[decodedUser.index(after: colonIdx)...])
            return ProxyNode(
                name: nonEmpty(fragmentName) ?? "\(host):\(port)",
                protocolType: .shadowsocks,
                server: host,
                port: port,
                password: password,
                method: method,
                subscriptionId: subscriptionId
            )
        } else {
            guard let decoded = decodeBase64Flexible(body),
                  let atIdx = decoded.lastIndex(of: "@") else { return nil }
            let userPart = String(decoded[..<atIdx])
            let hostPortPart = String(decoded[decoded.index(after: atIdx)...])
            guard let (host, port) = splitHostPort(hostPortPart),
                  let colonIdx = userPart.firstIndex(of: ":") else { return nil }
            let method = String(userPart[..<colonIdx])
            let password = String(userPart[userPart.index(after: colonIdx)...])
            return ProxyNode(
                name: nonEmpty(fragmentName) ?? "\(host):\(port)",
                protocolType: .shadowsocks,
                server: host,
                port: port,
                password: password,
                method: method,
                subscriptionId: subscriptionId
            )
        }
    }

    private static func parseHysteria2(_ uri: String, subscriptionId: UUID?) -> ProxyNode? {
        guard let parts = splitURI(uri),
              let host = parts.host, !host.isEmpty else { return nil }
        let port = parts.port ?? 443
        let password = parts.rawUserInfo ?? parts.username ?? ""
        guard !password.isEmpty else { return nil }

        let q = parts.query
        let sni = nonEmpty(q["sni"]) ?? host
        let insecure = q["insecure"] == "1" || q["allowInsecure"] == "1"
        let obfs = nonEmpty(q["obfs"])
        let obfsPassword = nonEmpty(q["obfs-password"])
        let name = nonEmpty(parts.fragment) ?? "\(host):\(port)"

        return ProxyNode(
            name: name,
            protocolType: .hysteria2,
            server: host,
            port: port,
            password: password,
            tls: TLSConfig(enabled: true, serverName: sni, insecure: insecure, alpn: ["h3"]),
            obfsType: obfs,
            obfsPassword: obfsPassword,
            subscriptionId: subscriptionId
        )
    }

    private static func parseTUIC(_ uri: String, subscriptionId: UUID?) -> ProxyNode? {
        guard let parts = splitURI(uri),
              let uuid = parts.username, !uuid.isEmpty,
              let host = parts.host, !host.isEmpty else { return nil }
        let port = parts.port ?? 443
        let q = parts.query
        let sni = nonEmpty(q["sni"]) ?? host
        let insecure = q["allow_insecure"] == "1" || q["insecure"] == "1"
        let alpn = (q["alpn"] ?? "h3").split(separator: ",").map(String.init)
        let cc = nonEmpty(q["congestion_control"]) ?? "bbr"
        let udpMode = nonEmpty(q["udp_relay_mode"]) ?? "native"
        let name = nonEmpty(parts.fragment) ?? "\(host):\(port)"

        return ProxyNode(
            name: name,
            protocolType: .tuic,
            server: host,
            port: port,
            uuid: uuid,
            password: parts.password ?? "",
            tls: TLSConfig(enabled: true, serverName: sni, insecure: insecure, alpn: alpn),
            congestionControl: cc,
            udpRelayMode: udpMode,
            subscriptionId: subscriptionId
        )
    }

    private static func parseSocksOrHTTP(_ uri: String, protocolType: ProxyProtocol, subscriptionId: UUID?) -> ProxyNode? {
        guard let parts = splitURI(uri),
              let host = parts.host, !host.isEmpty,
              let port = parts.port else { return nil }
        let name = nonEmpty(parts.fragment) ?? "\(host):\(port)"
        return ProxyNode(
            name: name,
            protocolType: protocolType,
            server: host,
            port: port,
            uuid: parts.username,
            password: parts.password,
            subscriptionId: subscriptionId
        )
    }

    private static func parseSingBoxOutbounds(_ outbounds: [[String: Any]], subscriptionId: UUID?) -> [ProxyNode] {
        var nodes: [ProxyNode] = []
        let proxyTypes: [String: ProxyProtocol] = [
            "vless": .vless,
            "vmess": .vmess,
            "trojan": .trojan,
            "shadowsocks": .shadowsocks,
            "hysteria2": .hysteria2,
            "tuic": .tuic,
            "socks": .socks,
            "http": .http
        ]
        for outbound in outbounds {
            guard let typeStr = (outbound["type"] as? String)?.lowercased(),
                  let proto = proxyTypes[typeStr],
                  let tag = outbound["tag"] as? String,
                  let server = outbound["server"] as? String,
                  let port = jsonInt(outbound["server_port"]) else { continue }

            var jsonMap: [String: JSONValue] = [:]
            for (k, v) in outbound {
                jsonMap[k] = JSONValue.fromAny(v)
            }
            nodes.append(
                ProxyNode(
                    name: tag,
                    protocolType: proto,
                    server: server,
                    port: port,
                    subscriptionId: subscriptionId,
                    rawSingBoxOutbound: jsonMap
                )
            )
        }
        return nodes
    }

    // MARK: - Helpers

    private struct URIParts {
        let username: String?
        let password: String?
        let rawUserInfo: String?
        let host: String?
        let port: Int?
        let query: [String: String]
        let fragment: String?
    }

    private static func splitURI(_ uri: String) -> URIParts? {
        guard let schemeRange = uri.range(of: "://") else { return nil }
        var rest = String(uri[schemeRange.upperBound...])

        var fragment: String?
        if let hashIdx = rest.firstIndex(of: "#") {
            let rawFrag = String(rest[rest.index(after: hashIdx)...])
            fragment = rawFrag.removingPercentEncoding ?? rawFrag
            rest = String(rest[..<hashIdx])
        }

        var queryMap: [String: String] = [:]
        if let qIdx = rest.firstIndex(of: "?") {
            let qStr = String(rest[rest.index(after: qIdx)...])
            rest = String(rest[..<qIdx])
            for pair in qStr.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2 {
                    let k = String(kv[0]).removingPercentEncoding ?? String(kv[0])
                    let v = String(kv[1]).removingPercentEncoding ?? String(kv[1])
                    queryMap[k] = v
                }
            }
        }

        if let slashIdx = rest.firstIndex(of: "/") {
            rest = String(rest[..<slashIdx])
        }

        var username: String?
        var password: String?
        var rawUserInfo: String?
        var hostPort = rest
        if let atIdx = rest.lastIndex(of: "@") {
            let userInfo = String(rest[..<atIdx])
            rawUserInfo = userInfo.removingPercentEncoding ?? userInfo
            hostPort = String(rest[rest.index(after: atIdx)...])
            if let colonIdx = userInfo.firstIndex(of: ":") {
                let u = String(userInfo[..<colonIdx])
                let p = String(userInfo[userInfo.index(after: colonIdx)...])
                username = u.removingPercentEncoding ?? u
                password = p.removingPercentEncoding ?? p
            } else {
                username = userInfo.removingPercentEncoding ?? userInfo
            }
        }

        let (host, port) = splitHostPort(hostPort) ?? (nil, nil)
        return URIParts(
            username: username,
            password: password,
            rawUserInfo: rawUserInfo,
            host: host,
            port: port,
            query: queryMap,
            fragment: fragment
        )
    }

    private static func splitHostPort(_ hostPort: String) -> (String, Int)? {
        if hostPort.hasPrefix("[") {
            guard let closeIdx = hostPort.firstIndex(of: "]") else { return nil }
            let host = String(hostPort[hostPort.index(after: hostPort.startIndex)..<closeIdx])
            let after = String(hostPort[hostPort.index(after: closeIdx)...])
            if after.hasPrefix(":"), let port = Int(after.dropFirst()) {
                return (host, port)
            }
            return nil
        }
        guard let colonIdx = hostPort.lastIndex(of: ":") else { return nil }
        let host = String(hostPort[..<colonIdx])
        guard let port = Int(hostPort[hostPort.index(after: colonIdx)...]) else { return nil }
        return (host, port)
    }

    private static func parseTransportFromQuery(_ q: [String: String]) -> TransportConfig {
        let type = (q["type"] ?? "tcp").lowercased()
        switch type {
        case "ws":
            return TransportConfig(type: .ws, path: nonEmpty(q["path"]) ?? "/", host: nonEmpty(q["host"]))
        case "grpc":
            return TransportConfig(type: .grpc, serviceName: nonEmpty(q["serviceName"]) ?? nonEmpty(q["path"]) ?? "")
        case "http", "h2":
            return TransportConfig(type: .http, path: nonEmpty(q["path"]) ?? "/", host: nonEmpty(q["host"]))
        case "httpupgrade":
            return TransportConfig(type: .httpupgrade, path: nonEmpty(q["path"]) ?? "/", host: nonEmpty(q["host"]))
        default:
            return TransportConfig(type: .tcp)
        }
    }

    public static func decodeBase64Flexible(_ input: String) -> String? {
        var cleaned = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: " ", with: "")
        let remainder = cleaned.count % 4
        if remainder != 0 {
            cleaned += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: cleaned) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func deduplicateTags(_ nodes: [ProxyNode]) -> [ProxyNode] {
        var counts: [String: Int] = [:]
        return nodes.map { node in
            var copy = node
            let base = copy.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanBase = base.isEmpty ? "\(copy.server):\(copy.port)" : base
            let seen = counts[cleanBase, default: 0]
            counts[cleanBase] = seen + 1
            copy.name = seen == 0 ? cleanBase : "\(cleanBase) (\(seen + 1))"
            return copy
        }
    }

    private static func headerValue(_ response: HTTPURLResponse, name: String) -> String? {
        for (k, v) in response.allHeaderFields {
            if String(describing: k).lowercased() == name.lowercased() {
                return String(describing: v)
            }
        }
        return nil
    }

    private static func parseUserInfo(_ header: String) -> SubscriptionUsage {
        var upload: Int64 = 0
        var download: Int64 = 0
        var total: Int64 = 0
        var expire: TimeInterval?

        for part in header.split(separator: ";") {
            let kv = part.trimmingCharacters(in: .whitespaces).split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let k = kv[0].lowercased()
            let v = String(kv[1])
            switch k {
            case "upload": upload = Int64(v) ?? 0
            case "download": download = Int64(v) ?? 0
            case "total": total = Int64(v) ?? 0
            case "expire": expire = TimeInterval(v)
            default: break
            }
        }
        return SubscriptionUsage(upload: upload, download: download, total: total, expireTimestamp: expire)
    }

    private static func parseFilename(_ disposition: String) -> String? {
        if let range = disposition.range(of: "filename*=UTF-8''", options: .caseInsensitive) {
            let raw = String(disposition[range.upperBound...]).split(separator: ";").first.map(String.init)
            return raw?.removingPercentEncoding
        }
        if let range = disposition.range(of: "filename=", options: .caseInsensitive) {
            let raw = String(disposition[range.upperBound...]).split(separator: ";").first.map(String.init)
            return raw?.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        }
        return nil
    }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    private static func jsonString(_ any: Any?) -> String? {
        if let s = any as? String { return s.isEmpty ? nil : s }
        if let i = any as? Int { return String(i) }
        return nil
    }

    private static func jsonInt(_ any: Any?) -> Int? {
        if let i = any as? Int { return i }
        if let s = any as? String { return Int(s) }
        return nil
    }
}
