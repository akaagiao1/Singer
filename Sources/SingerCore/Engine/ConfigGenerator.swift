import Foundation

public enum ConfigGenerator {
    public static func generateJSONData(state: PersistedState, runtimeDirectory: URL, prettyPrinted: Bool = true) throws -> Data {
        let dict = buildConfigDictionary(state: state, runtimeDirectory: runtimeDirectory)
        let options: JSONSerialization.WritingOptions = prettyPrinted
            ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            : [.withoutEscapingSlashes]
        return try JSONSerialization.data(withJSONObject: dict, options: options)
    }

    public static func generatePrettyJSONString(state: PersistedState, runtimeDirectory: URL) -> String {
        do {
            let data = try generateJSONData(state: state, runtimeDirectory: runtimeDirectory, prettyPrinted: true)
            return String(data: data, encoding: .utf8) ?? "{}"
        } catch {
            return "{\n  \"error\": \"\(error.localizedDescription)\"\n}"
        }
    }

    public static func buildConfigDictionary(state: PersistedState, runtimeDirectory: URL) -> [String: Any] {
        let settings = state.settings
        let toggles = settings.routingToggles
        let hasNodes = !state.nodes.isEmpty

        // Deduplicate tags globally so every outbound tag is strictly unique
        let uniqueNodes = SubscriptionParser.deduplicateTags(state.nodes)
        let nodeTags = uniqueNodes.map { $0.name }

        // MARK: - 1. Log
        let logDict: [String: Any] = [
            "disabled": false,
            "level": "info",
            "timestamp": true
        ]

        // MARK: - 2. DNS (sing-box 1.12–1.14+ structured servers)
        var dnsServers: [[String: Any]] = [
            [
                "tag": "local_dns",
                "type": "udp",
                "server": settings.localDNS.isEmpty ? "223.5.5.5" : settings.localDNS
            ],
            [
                "tag": "remote_dns",
                "type": "https",
                "server": settings.remoteDNS.isEmpty ? "1.1.1.1" : settings.remoteDNS,
                "server_port": 443,
                "detour": hasNodes ? "Proxy" : "DIRECT"
            ]
        ]

        if settings.tunEnabled {
            dnsServers.append([
                "tag": "fakeip_dns",
                "type": "fakeip",
                "inet4_range": "198.18.0.0/15",
                "inet6_range": "fc00::/18"
            ])
        }

        var dnsRules: [[String: Any]] = [
            [
                "domain_suffix": [
                    "local", "lan", "arpa", "localhost",
                    "apple.com", "icloud.com", "icloud-content.com",
                    "mzstatic.com", "aaplimg.com", "cdn-apple.com",
                    "captive.apple.com", "push.apple.com", "time.apple.com"
                ],
                "server": "local_dns"
            ],
            [
                "clash_mode": "direct",
                "server": "local_dns"
            ]
        ]

        if toggles.cnDirect {
            dnsRules.append([
                "rule_set": ["geosite-cn"],
                "server": "local_dns"
            ])
        }

        if settings.tunEnabled {
            dnsRules.append([
                "query_type": ["A", "AAAA"],
                "server": "fakeip_dns"
            ])
        }

        let dnsDict: [String: Any] = [
            "servers": dnsServers,
            "rules": dnsRules,
            "final": "remote_dns",
            "strategy": "prefer_ipv4",
            "independent_cache": true,
            "reverse_mapping": true
        ]

        // MARK: - 3. Inbounds
        var inbounds: [[String: Any]] = [
            [
                "type": "mixed",
                "tag": "mixed-in",
                "listen": settings.allowLAN ? "0.0.0.0" : "127.0.0.1",
                "listen_port": settings.mixedPort
            ]
        ]

        if settings.tunEnabled {
            // Note: Do NOT exclude 172.19.0.0/16 or 198.18.0.0/15 so TUN + FakeIP work cleanly on macOS.
            inbounds.append([
                "type": "tun",
                "tag": "tun-in",
                "address": ["172.19.0.1/30", "fdfe:dcba:9876::1/126"],
                "mtu": 9000,
                "auto_route": true,
                "strict_route": true,
                "route_exclude_address": [
                    "10.0.0.0/8",
                    "169.254.0.0/16",
                    "172.17.0.0/16",
                    "172.18.0.0/16",
                    "192.168.0.0/16",
                    "224.0.0.0/4",
                    "fe80::/10",
                    "ff00::/8"
                ]
            ])
        }

        // MARK: - 4. Outbounds
        var outbounds: [[String: Any]] = []

        var proxyGroupMembers: [String] = []
        if hasNodes {
            proxyGroupMembers.append("Auto")
            proxyGroupMembers.append(contentsOf: nodeTags)
        }
        proxyGroupMembers.append("DIRECT")

        let proxyDefault = proxyGroupMembers.contains(state.selectedProxyTag)
            ? state.selectedProxyTag
            : (hasNodes ? "Auto" : "DIRECT")

        outbounds.append([
            "type": "selector",
            "tag": "Proxy",
            "outbounds": proxyGroupMembers,
            "default": proxyDefault
        ])

        if hasNodes {
            outbounds.append([
                "type": "urltest",
                "tag": "Auto",
                "outbounds": nodeTags,
                "url": "https://www.gstatic.com/generate_204",
                "interval": "3m",
                "tolerance": 50
            ])
        }

        if toggles.aiGroup {
            var aiMembers: [String] = ["Proxy"]
            if hasNodes {
                aiMembers.append("Auto")
                aiMembers.append(contentsOf: nodeTags)
            }
            aiMembers.append("DIRECT")
            let aiDefault = aiMembers.contains(state.selectedAITag) ? state.selectedAITag : "Proxy"
            outbounds.append([
                "type": "selector",
                "tag": "AI",
                "outbounds": aiMembers,
                "default": aiDefault
            ])
        }

        outbounds.append([
            "type": "direct",
            "tag": "DIRECT"
        ])

        for node in uniqueNodes {
            outbounds.append(buildNodeOutbound(node))
        }

        // MARK: - 5. Rule Sets
        let detourForDownloads = hasNodes ? "Proxy" : "DIRECT"
        var ruleSets: [[String: Any]] = []

        if toggles.aiGroup {
            ruleSets.append([
                "tag": "ai-services",
                "type": "inline",
                "rules": [
                    [
                        "domain_suffix": [
                            "openai.com", "chatgpt.com", "oaistatic.com", "oaiusercontent.com",
                            "anthropic.com", "claude.ai", "claude.com",
                            "gemini.google.com", "generativelanguage.googleapis.com", "aistudio.google.com", "makersuite.google.com", "deepmind.com",
                            "perplexity.ai", "x.ai", "grok.com",
                            "cursor.sh", "cursor.com", "cursor-cdn.com",
                            "githubcopilot.com", "copilot.github.com",
                            "poe.com", "mistral.ai", "groq.com", "huggingface.co", "hf.co"
                        ]
                    ]
                ]
            ])
        }

        if toggles.appleAndLanDirect {
            ruleSets.append([
                "tag": "apple-local",
                "type": "inline",
                "rules": [
                    [
                        "domain_suffix": [
                            "local", "lan", "home.arpa",
                            "captive.apple.com", "push.apple.com", "time.apple.com",
                            "icloud.com", "icloud-content.com", "apple.com",
                            "mzstatic.com", "cdn-apple.com", "aaplimg.com"
                        ]
                    ]
                ]
            ])
            ruleSets.append(remoteRuleSet(
                tag: "geosite-apple",
                repo: "sing-geosite",
                file: "geosite-apple.srs",
                mirror: settings.ruleSetMirror,
                detour: detourForDownloads
            ))
        }

        if toggles.adBlock {
            ruleSets.append(remoteRuleSet(
                tag: "geosite-category-ads-all",
                repo: "sing-geosite",
                file: "geosite-category-ads-all.srs",
                mirror: settings.ruleSetMirror,
                detour: detourForDownloads
            ))
        }

        if toggles.cnDirect {
            ruleSets.append(remoteRuleSet(
                tag: "geosite-cn",
                repo: "sing-geosite",
                file: "geosite-cn.srs",
                mirror: settings.ruleSetMirror,
                detour: detourForDownloads
            ))
            ruleSets.append(remoteRuleSet(
                tag: "geoip-cn",
                repo: "sing-geoip",
                file: "geoip-cn.srs",
                mirror: settings.ruleSetMirror,
                detour: detourForDownloads
            ))
        }

        // MARK: - 6. Route Rules (Strict order for sing-box 1.12+)
        var routeRules: [[String: Any]] = [
            ["action": "sniff"],
            ["protocol": "dns", "action": "hijack-dns"],
            ["clash_mode": "direct", "outbound": "DIRECT"],
            ["clash_mode": "global", "outbound": "Proxy"]
        ]

        // User custom rules
        for rule in state.customRules where rule.enabled {
            let trimmed = rule.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            var r: [String: Any] = [rule.type.rawValue: [trimmed]]
            switch rule.action {
            case .reject:
                r["action"] = "reject"
            case .ai:
                r["outbound"] = toggles.aiGroup ? "AI" : "Proxy"
            case .proxy:
                r["outbound"] = "Proxy"
            case .direct:
                r["outbound"] = "DIRECT"
            }
            routeRules.append(r)
        }

        // Always keep private/LAN traffic direct
        routeRules.append(["ip_is_private": true, "outbound": "DIRECT"])

        if toggles.appleAndLanDirect {
            routeRules.append([
                "rule_set": ["apple-local", "geosite-apple"],
                "outbound": "DIRECT"
            ])
        }

        if toggles.adBlock {
            routeRules.append([
                "rule_set": ["geosite-category-ads-all"],
                "action": "reject"
            ])
        }

        if toggles.aiGroup {
            routeRules.append([
                "rule_set": ["ai-services"],
                "outbound": "AI"
            ])
        }

        if toggles.cnDirect {
            routeRules.append([
                "rule_set": ["geosite-cn", "geoip-cn"],
                "outbound": "DIRECT"
            ])
        }

        let routeDict: [String: Any] = [
            "rule_set": ruleSets,
            "rules": routeRules,
            "final": "Proxy",
            "auto_detect_interface": true,
            "find_process": settings.findProcess,
            "default_domain_resolver": "local_dns"
        ]

        // MARK: - 7. Experimental (Cache + Clash API)
        let cachePath = runtimeDirectory.appendingPathComponent("cache.db").path
        let experimentalDict: [String: Any] = [
            "cache_file": [
                "enabled": true,
                "path": cachePath,
                "store_fakeip": true,
                "store_rdrc": true
            ],
            "clash_api": [
                "external_controller": "127.0.0.1:\(settings.clashAPIPort)",
                "secret": settings.clashAPISecret,
                "default_mode": settings.proxyMode.rawValue
            ]
        ]

        return [
            "log": logDict,
            "dns": dnsDict,
            "inbounds": inbounds,
            "outbounds": outbounds,
            "route": routeDict,
            "experimental": experimentalDict
        ]
    }

    private static func remoteRuleSet(tag: String, repo: String, file: String, mirror: RuleSetMirror, detour: String) -> [String: Any] {
        let url: String
        switch mirror {
        case .jsdelivr:
            url = "https://testingcf.jsdelivr.net/gh/SagerNet/\(repo)@rule-set/\(file)"
        case .github:
            url = "https://raw.githubusercontent.com/SagerNet/\(repo)/rule-set/\(file)"
        }
        return [
            "tag": tag,
            "type": "remote",
            "format": "binary",
            "url": url,
            "download_detour": detour,
            "update_interval": "24h"
        ]
    }

    private static func buildNodeOutbound(_ node: ProxyNode) -> [String: Any] {
        if let raw = node.rawSingBoxOutbound {
            var dict = raw.mapValues { $0.toAny() }
            dict["tag"] = node.name
            return dict
        }

        var out: [String: Any] = [
            "tag": node.name,
            "server": node.server,
            "server_port": node.port
        ]

        switch node.protocolType {
        case .vless:
            out["type"] = "vless"
            out["uuid"] = node.uuid ?? ""
            if let flow = node.flow, !flow.isEmpty {
                out["flow"] = flow
            }
            if let tlsDict = buildTLSDict(node.tls) {
                out["tls"] = tlsDict
            }
            if let transportDict = buildTransportDict(node.transport) {
                out["transport"] = transportDict
            }

        case .vmess:
            out["type"] = "vmess"
            out["uuid"] = node.uuid ?? ""
            out["security"] = node.security ?? "auto"
            out["alter_id"] = node.alterId ?? 0
            if let tlsDict = buildTLSDict(node.tls) {
                out["tls"] = tlsDict
            }
            if let transportDict = buildTransportDict(node.transport) {
                out["transport"] = transportDict
            }

        case .trojan:
            out["type"] = "trojan"
            out["password"] = node.password ?? ""
            if let tlsDict = buildTLSDict(node.tls) {
                out["tls"] = tlsDict
            }
            if let transportDict = buildTransportDict(node.transport) {
                out["transport"] = transportDict
            }

        case .shadowsocks:
            out["type"] = "shadowsocks"
            out["method"] = node.method ?? "aes-128-gcm"
            out["password"] = node.password ?? ""

        case .hysteria2:
            out["type"] = "hysteria2"
            out["password"] = node.password ?? ""
            if let up = node.upMbps { out["up_mbps"] = up }
            if let down = node.downMbps { out["down_mbps"] = down }
            if let obfsType = node.obfsType, !obfsType.isEmpty {
                var obfs: [String: Any] = ["type": obfsType]
                if let obfsPass = node.obfsPassword {
                    obfs["password"] = obfsPass
                }
                out["obfs"] = obfs
            }
            if let tlsDict = buildTLSDict(node.tls) {
                out["tls"] = tlsDict
            }

        case .tuic:
            out["type"] = "tuic"
            out["uuid"] = node.uuid ?? ""
            if let pwd = node.password, !pwd.isEmpty {
                out["password"] = pwd
            }
            out["congestion_control"] = node.congestionControl ?? "bbr"
            out["udp_relay_mode"] = node.udpRelayMode ?? "native"
            if let tlsDict = buildTLSDict(node.tls) {
                out["tls"] = tlsDict
            }

        case .socks:
            out["type"] = "socks"
            out["version"] = "5"
            if let u = node.uuid, !u.isEmpty { out["username"] = u }
            if let p = node.password, !p.isEmpty { out["password"] = p }

        case .http:
            out["type"] = "http"
            if let u = node.uuid, !u.isEmpty { out["username"] = u }
            if let p = node.password, !p.isEmpty { out["password"] = p }
            if let tlsDict = buildTLSDict(node.tls) {
                out["tls"] = tlsDict
            }
        }

        return out
    }

    private static func buildTLSDict(_ tls: TLSConfig) -> [String: Any]? {
        guard tls.enabled else { return nil }
        var dict: [String: Any] = [
            "enabled": true,
            "insecure": tls.insecure
        ]
        if let sni = tls.serverName, !sni.isEmpty {
            dict["server_name"] = sni
        }
        if !tls.alpn.isEmpty {
            dict["alpn"] = tls.alpn
        }
        if let fp = tls.fingerprint, !fp.isEmpty {
            dict["utls"] = [
                "enabled": true,
                "fingerprint": fp
            ]
        }
        if let pbk = tls.realityPublicKey, !pbk.isEmpty {
            var reality: [String: Any] = [
                "enabled": true,
                "public_key": pbk
            ]
            if let sid = tls.realityShortId {
                reality["short_id"] = sid
            }
            dict["reality"] = reality
        }
        return dict
    }

    private static func buildTransportDict(_ transport: TransportConfig) -> [String: Any]? {
        switch transport.type {
        case .tcp:
            return nil
        case .ws:
            var dict: [String: Any] = [
                "type": "ws",
                "path": transport.path ?? "/"
            ]
            if let host = transport.host, !host.isEmpty {
                dict["headers"] = ["Host": host]
            }
            return dict
        case .grpc:
            return [
                "type": "grpc",
                "service_name": transport.serviceName ?? ""
            ]
        case .http:
            var dict: [String: Any] = [
                "type": "http",
                "path": transport.path ?? "/"
            ]
            if let host = transport.host, !host.isEmpty {
                dict["host"] = [host]
            }
            return dict
        case .httpupgrade:
            var dict: [String: Any] = [
                "type": "httpupgrade",
                "path": transport.path ?? "/"
            ]
            if let host = transport.host, !host.isEmpty {
                dict["host"] = host
            }
            return dict
        }
    }
}
