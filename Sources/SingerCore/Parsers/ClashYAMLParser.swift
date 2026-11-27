import Foundation

/// Pure-Swift Clash YAML `proxies:` section parser supporting both inline `{...}` flow maps
/// and multi-line indented block maps (including nested ws-opts, grpc-opts, h2-opts, reality-opts).
public enum ClashYAMLParser {
    public static func parseNodes(from yamlText: String, subscriptionId: UUID? = nil) -> [ProxyNode] {
        let lines = yamlText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var inProxiesSection = false
        var proxiesSectionIndent = 0
        var rawItems: [[String: Any]] = []

        var currentItem: [String: Any]?
        var currentItemIndent = -1
        var currentNestedKey: String?
        var currentNestedIndent = -1
        var currentNestedDict: [String: Any] = [:]
        var currentNestedArrayKey: String?
        var currentNestedArray: [String] = []

        func flushNested() {
            if let arrayKey = currentNestedArrayKey, currentItem != nil {
                if let parent = currentNestedKey {
                    currentNestedDict[arrayKey] = currentNestedArray
                    currentItem?[parent] = currentNestedDict
                } else {
                    currentItem?[arrayKey] = currentNestedArray
                }
                currentNestedArrayKey = nil
                currentNestedArray = []
            }
            if let nestedKey = currentNestedKey, currentItem != nil, !currentNestedDict.isEmpty {
                currentItem?[nestedKey] = currentNestedDict
            }
            currentNestedKey = nil
            currentNestedIndent = -1
            currentNestedDict = [:]
        }

        func flushItem() {
            flushNested()
            if let item = currentItem, !item.isEmpty {
                rawItems.append(item)
            }
            currentItem = nil
            currentItemIndent = -1
        }

        for rawLine in lines {
            let trimmed = stripComment(rawLine).trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            let indent = leadingSpaces(rawLine)

            if !inProxiesSection {
                if trimmed == "proxies:" || trimmed.hasPrefix("proxies:") {
                    inProxiesSection = true
                    proxiesSectionIndent = indent
                }
                continue
            }

            // Exit proxies section if we hit another top-level / same-level key
            if indent <= proxiesSectionIndent && !trimmed.hasPrefix("-") {
                flushItem()
                inProxiesSection = false
                continue
            }

            // New proxy entry starting with `-`
            if trimmed.hasPrefix("- ") || trimmed == "-" {
                let isSameOrOuterListItem = (currentItemIndent == -1) || (indent <= currentItemIndent)
                if isSameOrOuterListItem {
                    flushItem()
                    currentItemIndent = indent
                    let afterDash = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                    if afterDash.hasPrefix("{") && afterDash.hasSuffix("}") {
                        if let parsed = parseFlowMap(afterDash) {
                            rawItems.append(parsed)
                        }
                        currentItem = nil
                        currentItemIndent = -1
                    } else {
                        currentItem = [:]
                        if !afterDash.isEmpty, let (k, v) = splitKeyValue(afterDash) {
                            applyKeyValue(key: k, rawValue: v, into: &currentItem!)
                        }
                    }
                    continue
                }
            }

            // Nested list item inside current proxy (e.g. alpn: \n - h2)
            if trimmed.hasPrefix("- ") && currentItem != nil {
                let val = unquote(String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces))
                if currentNestedArrayKey != nil {
                    currentNestedArray.append(val)
                }
                continue
            }

            guard currentItem != nil else { continue }

            if let (k, v) = splitKeyValue(trimmed) {
                if v.isEmpty {
                    // Opening a nested map or list
                    if indent > currentItemIndent {
                        if let nestedKey = currentNestedKey, indent > currentNestedIndent {
                            currentNestedArrayKey = k
                            currentNestedArray = []
                        } else {
                            flushNested()
                            // Heuristic: `alpn:` is typically an array; `ws-opts:` is a map
                            if k == "alpn" {
                                currentNestedArrayKey = k
                                currentNestedArray = []
                            } else {
                                currentNestedKey = k
                                currentNestedIndent = indent
                                currentNestedDict = [:]
                            }
                        }
                    }
                } else {
                    if let nestedKey = currentNestedKey, indent > currentNestedIndent {
                        applyKeyValue(key: k, rawValue: v, into: &currentNestedDict)
                        currentItem?[nestedKey] = currentNestedDict
                    } else {
                        flushNested()
                        applyKeyValue(key: k, rawValue: v, into: &currentItem!)
                    }
                }
            }
        }
        flushItem()

        return rawItems.compactMap { convertClashProxy($0, subscriptionId: subscriptionId) }
    }

    private static func convertClashProxy(_ dict: [String: Any], subscriptionId: UUID?) -> ProxyNode? {
        guard
            let rawType = stringVal(dict["type"])?.lowercased(),
            let name = stringVal(dict["name"]),
            let server = stringVal(dict["server"]),
            let port = intVal(dict["port"]),
            !server.isEmpty,
            port > 0
        else { return nil }

        let tlsEnabled = boolVal(dict["tls"]) ?? (rawType == "trojan" || rawType == "hysteria2" || rawType == "hy2" || rawType == "tuic")
        let sni = stringVal(dict["sni"]) ?? stringVal(dict["servername"])
        let insecure = boolVal(dict["skip-cert-verify"]) ?? false
        let alpn = stringArrayVal(dict["alpn"])
        let fp = stringVal(dict["client-fingerprint"]) ?? stringVal(dict["fingerprint"])
        let realityOpts = dict["reality-opts"] as? [String: Any]
        let realityPub = stringVal(realityOpts?["public-key"])
        let realitySid = stringVal(realityOpts?["short-id"])
        let hasReality = realityPub != nil

        let tls = TLSConfig(
            enabled: tlsEnabled || hasReality,
            serverName: sni,
            insecure: insecure,
            alpn: alpn,
            fingerprint: fp ?? (hasReality ? "chrome" : nil),
            realityPublicKey: realityPub,
            realityShortId: realitySid
        )

        let network = stringVal(dict["network"])?.lowercased() ?? "tcp"
        var transport = TransportConfig(type: .tcp)
        if network == "ws" {
            let wsOpts = dict["ws-opts"] as? [String: Any]
            let headers = wsOpts?["headers"] as? [String: Any]
            transport = TransportConfig(
                type: .ws,
                path: stringVal(wsOpts?["path"]) ?? "/",
                host: stringVal(headers?["Host"]) ?? stringVal(headers?["host"])
            )
        } else if network == "grpc" {
            let grpcOpts = dict["grpc-opts"] as? [String: Any]
            transport = TransportConfig(
                type: .grpc,
                serviceName: stringVal(grpcOpts?["grpc-service-name"]) ?? ""
            )
        } else if network == "h2" || network == "http" {
            let h2Opts = dict["h2-opts"] as? [String: Any]
            let hosts = stringArrayVal(h2Opts?["host"])
            transport = TransportConfig(
                type: .http,
                path: stringVal(h2Opts?["path"]) ?? "/",
                host: hosts.first
            )
        }

        switch rawType {
        case "vless":
            guard let uuid = stringVal(dict["uuid"]) else { return nil }
            return ProxyNode(
                name: name,
                protocolType: .vless,
                server: server,
                port: port,
                uuid: uuid,
                flow: stringVal(dict["flow"]),
                tls: tls,
                transport: transport,
                subscriptionId: subscriptionId
            )
        case "vmess":
            guard let uuid = stringVal(dict["uuid"]) else { return nil }
            return ProxyNode(
                name: name,
                protocolType: .vmess,
                server: server,
                port: port,
                uuid: uuid,
                alterId: intVal(dict["alterId"]) ?? 0,
                security: stringVal(dict["cipher"]) ?? "auto",
                tls: tls,
                transport: transport,
                subscriptionId: subscriptionId
            )
        case "trojan":
            guard let password = stringVal(dict["password"]) else { return nil }
            return ProxyNode(
                name: name,
                protocolType: .trojan,
                server: server,
                port: port,
                password: password,
                tls: tls,
                transport: transport,
                subscriptionId: subscriptionId
            )
        case "ss", "shadowsocks":
            guard
                let password = stringVal(dict["password"]),
                let cipher = stringVal(dict["cipher"])
            else { return nil }
            return ProxyNode(
                name: name,
                protocolType: .shadowsocks,
                server: server,
                port: port,
                password: password,
                method: cipher,
                subscriptionId: subscriptionId
            )
        case "hysteria2", "hy2":
            guard let password = stringVal(dict["password"]) ?? stringVal(dict["auth"]) else { return nil }
            return ProxyNode(
                name: name,
                protocolType: .hysteria2,
                server: server,
                port: port,
                password: password,
                tls: tls,
                upMbps: parseSpeedMbps(dict["up"]),
                downMbps: parseSpeedMbps(dict["down"]),
                obfsType: stringVal(dict["obfs"]),
                obfsPassword: stringVal(dict["obfs-password"]),
                subscriptionId: subscriptionId
            )
        case "tuic":
            guard let uuid = stringVal(dict["uuid"]) else { return nil }
            return ProxyNode(
                name: name,
                protocolType: .tuic,
                server: server,
                port: port,
                uuid: uuid,
                password: stringVal(dict["password"]),
                tls: tls,
                congestionControl: stringVal(dict["congestion-controller"]) ?? "bbr",
                udpRelayMode: stringVal(dict["udp-relay-mode"]) ?? "native",
                subscriptionId: subscriptionId
            )
        case "socks5":
            return ProxyNode(
                name: name,
                protocolType: .socks,
                server: server,
                port: port,
                uuid: stringVal(dict["username"]),
                password: stringVal(dict["password"]),
                tls: tls,
                subscriptionId: subscriptionId
            )
        case "http":
            return ProxyNode(
                name: name,
                protocolType: .http,
                server: server,
                port: port,
                uuid: stringVal(dict["username"]),
                password: stringVal(dict["password"]),
                tls: tls,
                subscriptionId: subscriptionId
            )
        default:
            return nil
        }
    }

    // MARK: - Helpers

    private static func leadingSpaces(_ line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " { count += 1 }
            else if ch == "\t" { count += 2 }
            else { break }
        }
        return count
    }

    private static func stripComment(_ line: String) -> String {
        var inSingle = false
        var inDouble = false
        var result = ""
        for (idx, ch) in line.enumerated() {
            if ch == "'" && !inDouble {
                inSingle.toggle()
            } else if ch == "\"" && !inSingle {
                inDouble.toggle()
            } else if ch == "#" && !inSingle && !inDouble {
                let prevIndex = line.index(line.startIndex, offsetBy: max(0, idx - 1))
                if idx == 0 || line[prevIndex] == " " || line[prevIndex] == "\t" {
                    break
                }
            }
            result.append(ch)
        }
        return result
    }

    private static func splitKeyValue(_ text: String) -> (String, String)? {
        guard let colonIdx = text.firstIndex(of: ":") else { return nil }
        let key = unquote(String(text[..<colonIdx]).trimmingCharacters(in: .whitespaces))
        let val = String(text[text.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return nil }
        return (key, val)
    }

    private static func applyKeyValue(key: String, rawValue: String, into dict: inout [String: Any]) {
        if rawValue.hasPrefix("{") && rawValue.hasSuffix("}") {
            if let nested = parseFlowMap(rawValue) {
                dict[key] = nested
                return
            }
        }
        if rawValue.hasPrefix("[") && rawValue.hasSuffix("]") {
            dict[key] = parseFlowArray(rawValue)
            return
        }
        let cleaned = unquote(rawValue)
        if cleaned == "true" {
            dict[key] = true
        } else if cleaned == "false" {
            dict[key] = false
        } else if let i = Int(cleaned), !rawValue.hasPrefix("\""), !rawValue.hasPrefix("'") {
            dict[key] = i
        } else {
            dict[key] = cleaned
        }
    }

    private static func parseFlowMap(_ text: String) -> [String: Any]? {
        let inner = String(text.dropFirst().dropLast())
        let parts = splitTopLevelCommas(inner)
        var result: [String: Any] = [:]
        for part in parts {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, let (k, v) = splitKeyValue(trimmed) else { continue }
            applyKeyValue(key: k, rawValue: v, into: &result)
        }
        return result
    }

    private static func parseFlowArray(_ text: String) -> [String] {
        let inner = String(text.dropFirst().dropLast())
        return splitTopLevelCommas(inner)
            .map { unquote($0.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.isEmpty }
    }

    private static func splitTopLevelCommas(_ text: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var braceDepth = 0
        var bracketDepth = 0
        var inSingle = false
        var inDouble = false

        for ch in text {
            if ch == "'" && !inDouble {
                inSingle.toggle()
            } else if ch == "\"" && !inSingle {
                inDouble.toggle()
            } else if !inSingle && !inDouble {
                if ch == "{" { braceDepth += 1 }
                else if ch == "}" { braceDepth = max(0, braceDepth - 1) }
                else if ch == "[" { bracketDepth += 1 }
                else if ch == "]" { bracketDepth = max(0, bracketDepth - 1) }
                else if ch == "," && braceDepth == 0 && bracketDepth == 0 {
                    parts.append(current)
                    current = ""
                    continue
                }
            }
            current.append(ch)
        }
        if !current.isEmpty {
            parts.append(current)
        }
        return parts
    }

    private static func unquote(_ s: String) -> String {
        if (s.hasPrefix("\"") && s.hasSuffix("\"") && s.count >= 2)
            || (s.hasPrefix("'") && s.hasSuffix("'") && s.count >= 2) {
            return String(s.dropFirst().dropLast())
        }
        return s
    }

    private static func stringVal(_ any: Any?) -> String? {
        if let s = any as? String { return s.isEmpty ? nil : s }
        if let i = any as? Int { return String(i) }
        return nil
    }

    private static func intVal(_ any: Any?) -> Int? {
        if let i = any as? Int { return i }
        if let s = any as? String { return Int(s) }
        return nil
    }

    private static func boolVal(_ any: Any?) -> Bool? {
        if let b = any as? Bool { return b }
        if let s = any as? String {
            if s.lowercased() == "true" { return true }
            if s.lowercased() == "false" { return false }
        }
        return nil
    }

    private static func stringArrayVal(_ any: Any?) -> [String] {
        if let arr = any as? [String] { return arr }
        if let arr = any as? [Any] { return arr.compactMap { stringVal($0) } }
        return []
    }

    private static func parseSpeedMbps(_ any: Any?) -> Int? {
        if let i = any as? Int { return i }
        if let s = any as? String {
            let digits = s.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
            return Int(digits)
        }
        return nil
    }
}
