import Foundation
import XCTest
@testable import SingerCore

final class SubscriptionParserTests: XCTestCase {
    func testParseVLESSRealityAndVision() throws {
        let uri = "vless://11111111-2222-3333-4444-555555555555@example.com:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=www.microsoft.com&fp=chrome&pbk=abcDEF123456&sid=1a2b&type=tcp#US-Reality"
        let res = try SubscriptionParser.parse(uri)
        XCTAssertEqual(res.nodes.count, 1)
        let node = res.nodes[0]
        XCTAssertEqual(node.name, "US-Reality")
        XCTAssertEqual(node.protocolType, .vless)
        XCTAssertEqual(node.server, "example.com")
        XCTAssertEqual(node.port, 443)
        XCTAssertEqual(node.flow, "xtls-rprx-vision")
        XCTAssertTrue(node.tls.enabled)
        XCTAssertEqual(node.tls.serverName, "www.microsoft.com")
        XCTAssertEqual(node.tls.realityPublicKey, "abcDEF123456")
        XCTAssertEqual(node.tls.realityShortId, "1a2b")
    }

    func testParseVMessBase64JSON() throws {
        let json = """
        {"v":"2","ps":"SG-WS","add":"sg.example.com","port":"443","id":"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee","aid":"0","scy":"auto","net":"ws","type":"none","host":"cdn.example.com","path":"/ws","tls":"tls","sni":"cdn.example.com"}
        """
        let b64 = Data(json.utf8).base64EncodedString()
        let res = try SubscriptionParser.parse("vmess://\(b64)")
        XCTAssertEqual(res.nodes.count, 1)
        let node = res.nodes[0]
        XCTAssertEqual(node.protocolType, .vmess)
        XCTAssertEqual(node.name, "SG-WS")
        XCTAssertEqual(node.transport.type, .ws)
        XCTAssertEqual(node.transport.path, "/ws")
        XCTAssertEqual(node.transport.host, "cdn.example.com")
        XCTAssertTrue(node.tls.enabled)
    }

    func testParseTrojanHysteria2TUICAndShadowsocks() throws {
        let lines = """
        trojan://secretpass@tr.example.com:443?sni=tr.example.com&alpn=h2,http/1.1#HK-Trojan
        hysteria2://hy2pass@hy.example.com:8443?sni=bing.com&obfs=salamander&obfs-password=obfspw#JP-Hy2
        tuic://99999999-8888-7777-6666-555555555555:tuicpass@tu.example.com:443?congestion_control=bbr&alpn=h3&sni=tu.example.com#TW-TUIC
        ss://YWVzLTEyOC1nY206c3NwYXNz@ss.example.com:8388#SG-SS
        """
        let res = try SubscriptionParser.parse(lines)
        XCTAssertEqual(res.nodes.count, 4)
        XCTAssertEqual(res.nodes.map(\.protocolType), [.trojan, .hysteria2, .tuic, .shadowsocks])
        XCTAssertEqual(res.nodes[1].obfsType, "salamander")
        XCTAssertEqual(res.nodes[1].obfsPassword, "obfspw")
        XCTAssertEqual(res.nodes[3].method, "aes-128-gcm")
        XCTAssertEqual(res.nodes[3].password, "sspass")
    }

    func testParseBase64Subscription() throws {
        let raw = """
        ss://YWVzLTI1Ni1nY206cGFzc3dvcmQ=@1.2.3.4:8888#Node1
        hy2://mypass@5.6.7.8:443?sni=example.org#Node2
        """
        let b64 = Data(raw.utf8).base64EncodedString()
        let res = try SubscriptionParser.parse(b64)
        XCTAssertEqual(res.nodes.count, 2)
        XCTAssertEqual(res.nodes[0].name, "Node1")
        XCTAssertEqual(res.nodes[1].name, "Node2")
    }

    func testParseClashYAMLBothFlowAndBlockSyntax() throws {
        let yaml = """
        mixed-port: 7890
        proxies:
          - {name: "🇭🇰 香港 01", type: ss, server: hk1.example.com, port: 443, cipher: aes-128-gcm, password: "pw1", udp: true}
          - name: "🇺🇸 美国 VLESS"
            type: vless
            server: us1.example.com
            port: 443
            uuid: 11111111-2222-3333-4444-555555555555
            tls: true
            servername: www.cloudflare.com
            client-fingerprint: chrome
            reality-opts:
              public-key: pubkey123
              short-id: 01ab
          - name: "🇯🇵 日本 Hy2"
            type: hysteria2
            server: jp1.example.com
            port: 8443
            password: hy2password
            sni: jp1.example.com
            skip-cert-verify: false
        proxy-groups:
          - name: Proxy
            type: select
        """
        let res = try SubscriptionParser.parse(yaml)
        XCTAssertEqual(res.nodes.count, 3)
        XCTAssertEqual(res.nodes[0].protocolType, .shadowsocks)
        XCTAssertEqual(res.nodes[1].protocolType, .vless)
        XCTAssertEqual(res.nodes[1].tls.realityPublicKey, "pubkey123")
        XCTAssertEqual(res.nodes[2].protocolType, .hysteria2)
    }

    func testConfigGeneratorUsesModernSingBox112PlusSchema() throws {
        var state = PersistedState()
        state.nodes = [
            ProxyNode(
                name: "Test-VLESS",
                protocolType: .vless,
                server: "1.2.3.4",
                port: 443,
                uuid: "11111111-2222-3333-4444-555555555555",
                tls: TLSConfig(enabled: true, serverName: "example.com")
            )
        ]
        state.settings.tunEnabled = true

        let runtimeDir = URL(fileURLWithPath: "/tmp/singer-test")
        let data = try ConfigGenerator.generateJSONData(state: state, runtimeDirectory: runtimeDir, prettyPrinted: true)
        let jsonString = try XCTUnwrap(String(data: data, encoding: .utf8))

        // Verify modern fields exist
        XCTAssertTrue(jsonString.contains("\"default_domain_resolver\""))
        XCTAssertTrue(jsonString.contains("\"find_process\" : true"))
        XCTAssertTrue(jsonString.contains("\"fakeip\""))
        XCTAssertTrue(jsonString.contains("\"hijack-dns\""))
        XCTAssertTrue(jsonString.contains("\"ai-services\""))
        XCTAssertTrue(jsonString.contains("\"geosite-cn\""))

        // Verify deprecated/removed fields from sing-box < 1.12 are strictly absent
        XCTAssertFalse(jsonString.contains("\"inet4_address\""))
        XCTAssertFalse(jsonString.contains("\"interface_name\""))
        XCTAssertFalse(jsonString.contains("\"type\" : \"block\""))
        XCTAssertFalse(jsonString.contains("\"type\" : \"dns\""))
    }

    func testAppSettingsBackwardCompatibleDecoding() throws {
        let legacyJSON = """
        {"mixedPort":7890,"clashAPIPort":19090,"clashAPISecret":"singer-local","allowLAN":false,"systemProxyEnabled":true,"tunEnabled":false,"proxyMode":"rule","routingToggles":{"cnDirect":true,"aiGroup":true,"appleAndLanDirect":true,"adBlock":true},"ruleSetMirror":"jsdelivr","localDNS":"223.5.5.5","remoteDNS":"1.1.1.1"}
        """
        let data = try XCTUnwrap(legacyJSON.data(using: .utf8))
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertTrue(decoded.findProcess)
        XCTAssertEqual(decoded.mixedPort, 7890)
    }

    func testTrackedRequestHelpers() {
        let connHTTPS = ClashConnection(
            id: "1",
            metadata: ClashConnectionMetadata(network: "tcp", destinationPort: "443", host: "claude.ai"),
            chains: ["US-Node", "AI"],
            rule: "RuleSet",
            rulePayload: "ai-services"
        )
        let reqHTTPS = TrackedRequest(id: "1", sequenceID: 1001, connection: connHTTPS, startDate: Date())
        XCTAssertEqual(reqHTTPS.methodLabel, "HTTPS")
        XCTAssertEqual(reqHTTPS.policyDisplay, "AI → US-Node")
        XCTAssertEqual(reqHTTPS.ruleTypeDisplay, "RuleSet")

        let connHTTP = ClashConnection(
            id: "2",
            metadata: ClashConnectionMetadata(network: "tcp", destinationPort: "80", host: "example.org")
        )
        XCTAssertEqual(TrackedRequest(id: "2", sequenceID: 1002, connection: connHTTP, startDate: Date()).methodLabel, "HTTP")

        let connUDP = ClashConnection(
            id: "3",
            metadata: ClashConnectionMetadata(network: "udp", destinationPort: "443", host: "quic.example.com")
        )
        XCTAssertEqual(TrackedRequest(id: "3", sequenceID: 1003, connection: connUDP, startDate: Date()).methodLabel, "UDP")

        let connTCP = ClashConnection(
            id: "4",
            metadata: ClashConnectionMetadata(network: "tcp", destinationPort: "587", host: "smtp.example.net")
        )
        XCTAssertEqual(TrackedRequest(id: "4", sequenceID: 1004, connection: connTCP, startDate: Date()).methodLabel, "TCP")
    }
}
