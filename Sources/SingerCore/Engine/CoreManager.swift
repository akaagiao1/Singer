import Foundation
import Network

public enum CoreError: LocalizedError {
    case binaryNotFound
    case configValidationFailed(String)
    case startFailed(String)
    case helperInstallCancelledOrFailed(String)

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "未找到 sing-box 内核文件，请在「设置」中点击一键下载内核，或运行 scripts/setup_core.sh。"
        case .configValidationFailed(let detail):
            return "配置文件检查未通过：\(detail)"
        case .startFailed(let detail):
            return "启动 sing-box 内核失败：\(detail)"
        case .helperInstallCancelledOrFailed(let detail):
            return "透明代理授权未完成：\(detail)"
        }
    }
}

public final class CoreManager: @unchecked Sendable {
    public static let helperDirPath = "/Library/Application Support/Singer/bin"
    public static let helperCtlPath = "/Library/Application Support/Singer/bin/singer-ctl"
    public static let helperPidPath = "/var/run/singer-singbox.pid"
    public static let helperLogPath = "/tmp/singer-singbox-tun.log"
    public static let sudoersPath = "/etc/sudoers.d/singer"

    private var childProcess: Process?
    private var runningWithPrivilegedHelper = false
    private var pathMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "org.singer.network-monitor")

    public let appSupportDir: URL
    public let runtimeDir: URL
    public let configURL: URL
    public let stateURL: URL
    public let downloadedCoreURL: URL

    public var onOutputLog: (@Sendable (CoreLogEntry) -> Void)?
    public var onProcessExitedUnexpectedly: (@Sendable (Int32) -> Void)?
    public var onNetworkChanged: (@Sendable (String) -> Void)?

    public init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        self.appSupportDir = base.appendingPathComponent("Singer", isDirectory: true)
        self.runtimeDir = appSupportDir.appendingPathComponent("runtime", isDirectory: true)
        self.configURL = runtimeDir.appendingPathComponent("config.json")
        self.stateURL = appSupportDir.appendingPathComponent("state.json")
        self.downloadedCoreURL = appSupportDir.appendingPathComponent("bin/sing-box")

        try? fm.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: runtimeDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: downloadedCoreURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        startPathMonitor()
    }

    deinit {
        pathMonitor?.cancel()
    }

    // MARK: - Binary Discovery & Version

    public func locateSingBoxBinary() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("bin/sing-box"))
        }
        candidates.append(downloadedCoreURL)
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/sing-box"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/sing-box"))

        for url in candidates {
            if fm.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    public func coreVersionString() -> String? {
        guard let bin = locateSingBoxBinary() else { return nil }
        let (code, output) = runSyncCommand(executable: bin.path, arguments: ["version"])
        guard code == 0 else { return nil }
        return output.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func isTUNHelperInstalled() -> Bool {
        let fm = FileManager.default
        return fm.isExecutableFile(atPath: Self.helperCtlPath) && fm.fileExists(atPath: Self.sudoersPath)
    }

    // MARK: - Install / Uninstall Root Helper for Seamless TUN Mode

    public func installTUNHelper() throws {
        let currentUser = NSUserName()
        let helperScript = """
        #!/bin/bash
        set -euo pipefail
        PID_FILE="\(Self.helperPidPath)"
        LOG_FILE="\(Self.helperLogPath)"

        stop_core() {
          if [[ -f "$PID_FILE" ]]; then
            local PID
            PID=$(cat "$PID_FILE" 2>/dev/null || true)
            if [[ -n "${PID:-}" ]] && kill -0 "$PID" 2>/dev/null; then
              kill -TERM "$PID" 2>/dev/null || true
              for _ in $(seq 1 20); do
                if ! kill -0 "$PID" 2>/dev/null; then break; fi
                sleep 0.1
              done
              kill -KILL "$PID" 2>/dev/null || true
            fi
            rm -f "$PID_FILE"
          fi
        }

        case "${1:-}" in
          start)
            BIN="${2:-}"
            CFG="${3:-}"
            if [[ -z "$BIN" || -z "$CFG" || ! -x "$BIN" || ! -f "$CFG" ]]; then
              echo "Invalid binary or config path" >&2
              exit 1
            fi
            stop_core
            nohup "$BIN" run -c "$CFG" > "$LOG_FILE" 2>&1 &
            echo $! > "$PID_FILE"
            ;;
          stop)
            stop_core
            ;;
          status)
            if [[ -f "$PID_FILE" ]] && kill -0 "$(cat "$PID_FILE" 2>/dev/null || echo 0)" 2>/dev/null; then
              echo "running"
            else
              echo "stopped"
            fi
            ;;
          *)
            exit 1
            ;;
        esac
        """

        let tmpScript = FileManager.default.temporaryDirectory.appendingPathComponent("singer-ctl-\(UUID().uuidString).sh")
        let tmpSudoers = FileManager.default.temporaryDirectory.appendingPathComponent("singer-sudoers-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: tmpScript)
            try? FileManager.default.removeItem(at: tmpSudoers)
        }

        try helperScript.write(to: tmpScript, atomically: true, encoding: .utf8)
        let sudoersContent = "\(currentUser) ALL=(root) NOPASSWD: \(Self.helperCtlPath)\n"
        try sudoersContent.write(to: tmpSudoers, atomically: true, encoding: .utf8)

        let shellCmd = """
        mkdir -p '\(Self.helperDirPath)' && \
        cp '\(tmpScript.path)' '\(Self.helperCtlPath)' && \
        chown root:wheel '\(Self.helperCtlPath)' && \
        chmod 755 '\(Self.helperCtlPath)' && \
        /usr/sbin/visudo -cf '\(tmpSudoers.path)' && \
        cp '\(tmpSudoers.path)' '\(Self.sudoersPath)' && \
        chown root:wheel '\(Self.sudoersPath)' && \
        chmod 440 '\(Self.sudoersPath)'
        """
        try runWithAdminPrivileges(shellCmd)
    }

    public func uninstallTUNHelper() throws {
        stop()
        let shellCmd = """
        rm -f '\(Self.sudoersPath)' '\(Self.helperCtlPath)' '\(Self.helperPidPath)'
        """
        try runWithAdminPrivileges(shellCmd)
    }

    // MARK: - Download sing-box Core Inside App

    public func downloadLatestCore(progressHandler: (@Sendable (String) -> Void)? = nil) async throws -> URL {
        #if arch(arm64)
        let archName = "darwin-arm64"
        #else
        let archName = "darwin-amd64"
        #endif

        progressHandler?("正在查询最新 sing-box 版本...")
        let fallbackURL = "https://github.com/SagerNet/sing-box/releases/download/v1.12.12/sing-box-1.12.12-\(archName).tar.gz"
        var downloadURLString = fallbackURL

        if let apiURL = URL(string: "https://api.github.com/repos/SagerNet/sing-box/releases/latest") {
            var req = URLRequest(url: apiURL)
            req.timeoutInterval = 15
            if let (data, _) = try? await URLSession.shared.data(for: req),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let assets = json["assets"] as? [[String: Any]] {
                for asset in assets {
                    if let name = asset["name"] as? String,
                       name.contains(archName) && name.hasSuffix(".tar.gz"),
                       let url = asset["browser_download_url"] as? String {
                        downloadURLString = url
                        break
                    }
                }
            }
        }

        progressHandler?("正在下载内核压缩包...")
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("sb-dl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let archiveURL = tmpDir.appendingPathComponent("sing-box.tar.gz")
        let mirrorURLString = "https://ghfast.top/\(downloadURLString)"

        var downloadedData: Data?
        for candidate in [downloadURLString, mirrorURLString] {
            guard let url = URL(string: candidate) else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 60
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               data.count > 1_000_000 {
                downloadedData = data
                break
            }
        }

        guard let data = downloadedData else {
            throw CoreError.startFailed("内核下载失败，请检查网络连接或手动运行 scripts/setup_core.sh。")
        }

        try data.write(to: archiveURL)
        progressHandler?("正在解压安装内核...")

        let (tarCode, tarOut) = runSyncCommand(executable: "/usr/bin/tar", arguments: ["-xzf", archiveURL.path, "-C", tmpDir.path])
        guard tarCode == 0 else {
            throw CoreError.startFailed("解压内核失败：\(tarOut)")
        }

        guard let foundBinary = findExecutableNamed("sing-box", under: tmpDir) else {
            throw CoreError.startFailed("压缩包中未找到 sing-box 文件。")
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: downloadedCoreURL.path) {
            try fm.removeItem(at: downloadedCoreURL)
        }
        try fm.copyItem(at: foundBinary, to: downloadedCoreURL)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: downloadedCoreURL.path)
        progressHandler?("内核下载完成")
        return downloadedCoreURL
    }

    // MARK: - Start / Stop

    public func validateConfig(at configURL: URL, binaryURL: URL) throws {
        let (code, output) = runSyncCommand(executable: binaryURL.path, arguments: ["check", "-c", configURL.path])
        if code != 0 {
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            throw CoreError.configValidationFailed(trimmed.isEmpty ? "exit code \(code)" : trimmed)
        }
    }

    public func start(state: PersistedState) throws {
        stop()

        guard let binaryURL = locateSingBoxBinary() else {
            throw CoreError.binaryNotFound
        }

        let configData = try ConfigGenerator.generateJSONData(state: state, runtimeDirectory: runtimeDir, prettyPrinted: true)
        try configData.write(to: configURL, options: .atomic)
        try validateConfig(at: configURL, binaryURL: binaryURL)

        if state.settings.tunEnabled {
            if !isTUNHelperInstalled() {
                try installTUNHelper()
            }
            let (code, out) = runSyncCommand(
                executable: "/usr/bin/sudo",
                arguments: ["-n", Self.helperCtlPath, "start", binaryURL.path, configURL.path]
            )
            if code != 0 {
                throw CoreError.startFailed(out.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            runningWithPrivilegedHelper = true
            onOutputLog?(CoreLogEntry(level: "info", message: "已启动透明代理模式 (TUN + Mixed)"))
        } else {
            let process = Process()
            process.executableURL = binaryURL
            process.arguments = ["run", "-c", configURL.path]
            process.currentDirectoryURL = runtimeDir

            let outPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = outPipe

            outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
                for line in text.components(separatedBy: .newlines) where !line.isEmpty {
                    let level = line.lowercased().contains("error") || line.lowercased().contains("fatal") ? "error" : "info"
                    self?.onOutputLog?(CoreLogEntry(level: level, message: line))
                }
            }

            process.terminationHandler = { [weak self] proc in
                outPipe.fileHandleForReading.readabilityHandler = nil
                if proc.terminationStatus != 0 && proc.terminationReason != .exit {
                    self?.onProcessExitedUnexpectedly?(proc.terminationStatus)
                } else if proc.terminationStatus != 0 {
                    self?.onProcessExitedUnexpectedly?(proc.terminationStatus)
                }
            }

            try process.run()
            self.childProcess = process
            runningWithPrivilegedHelper = false
            onOutputLog?(CoreLogEntry(level: "info", message: "已启动 HTTP/SOCKS5 代理内核"))
        }

        if state.settings.systemProxyEnabled {
            SystemProxyManager.enableSystemProxy(port: state.settings.mixedPort)
        } else {
            SystemProxyManager.disableSystemProxy()
        }
    }

    public func stop() {
        SystemProxyManager.disableSystemProxy()

        if let process = childProcess {
            process.terminationHandler = nil
            if process.isRunning {
                process.terminate()
                process.waitUntilExit()
            }
            childProcess = nil
        }

        if runningWithPrivilegedHelper || isTUNHelperRunning() {
            if isTUNHelperInstalled() {
                _ = runSyncCommand(executable: "/usr/bin/sudo", arguments: ["-n", Self.helperCtlPath, "stop"])
            }
            runningWithPrivilegedHelper = false
        }
    }

    public func isTUNHelperRunning() -> Bool {
        guard isTUNHelperInstalled() else { return false }
        let (code, out) = runSyncCommand(executable: "/usr/bin/sudo", arguments: ["-n", Self.helperCtlPath, "status"])
        return code == 0 && out.trimmingCharacters(in: .whitespacesAndNewlines) == "running"
    }

    // MARK: - Helpers

    private func startPathMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let summary: String
            if path.status == .satisfied {
                if path.usesInterfaceType(.wifi) {
                    summary = "网络已切换：Wi-Fi 在线"
                } else if path.usesInterfaceType(.wiredEthernet) {
                    summary = "网络已切换：有线网络在线"
                } else {
                    summary = "网络连接正常"
                }
            } else {
                summary = "当前无可用网络连接"
            }
            self?.onNetworkChanged?(summary)
        }
        monitor.start(queue: monitorQueue)
        self.pathMonitor = monitor
    }

    private func runWithAdminPrivileges(_ shellCommand: String) throws {
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"
        let (code, out) = runSyncCommand(executable: "/usr/bin/osascript", arguments: ["-e", appleScript])
        if code != 0 {
            throw CoreError.helperInstallCancelledOrFailed(out.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    @discardableResult
    private func runSyncCommand(executable: String, arguments: [String]) -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
        } catch {
            return (-1, error.localizedDescription)
        }
    }

    private func findExecutableNamed(_ name: String, under directory: URL) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return nil
        }
        for case let fileURL as URL in enumerator {
            if fileURL.lastPathComponent == name {
                return fileURL
            }
        }
        return nil
    }
}
