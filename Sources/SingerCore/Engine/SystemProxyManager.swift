import Foundation

public enum SystemProxyManager {
    private static let bypassDomains = [
        "127.0.0.1",
        "localhost",
        "*.local",
        "10.0.0.0/8",
        "172.16.0.0/12",
        "192.168.0.0/16",
        "169.254.0.0/16",
        "100.64.0.0/10",
        "*.cn",
        "captive.apple.com"
    ]

    public static func activeNetworkServices() -> [String] {
        let output = runNetworkSetup(["-listallnetworkservices"])
        let lines = output.components(separatedBy: .newlines)
        var services: [String] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty
                || trimmed.hasPrefix("An asterisk")
                || trimmed.hasPrefix("*") {
                continue
            }
            services.append(trimmed)
        }
        if services.isEmpty {
            return ["Wi-Fi", "Ethernet"]
        }
        return services
    }

    public static func enableSystemProxy(port: Int) {
        let portStr = String(port)
        let services = activeNetworkServices()
        for service in services {
            _ = runNetworkSetup(["-setwebproxy", service, "127.0.0.1", portStr])
            _ = runNetworkSetup(["-setsecurewebproxy", service, "127.0.0.1", portStr])
            _ = runNetworkSetup(["-setsocksfirewallproxy", service, "127.0.0.1", portStr])
            _ = runNetworkSetup(["-setwebproxystate", service, "on"])
            _ = runNetworkSetup(["-setsecurewebproxystate", service, "on"])
            _ = runNetworkSetup(["-setsocksfirewallproxystate", service, "on"])
            _ = runNetworkSetup(["-setproxybypassdomains", service] + bypassDomains)
        }
    }

    public static func disableSystemProxy() {
        let services = activeNetworkServices()
        for service in services {
            _ = runNetworkSetup(["-setwebproxystate", service, "off"])
            _ = runNetworkSetup(["-setsecurewebproxystate", service, "off"])
            _ = runNetworkSetup(["-setsocksfirewallproxystate", service, "off"])
        }
    }

    @discardableResult
    private static func runNetworkSetup(_ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}
