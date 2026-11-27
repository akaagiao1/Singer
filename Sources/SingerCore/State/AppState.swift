import AppKit
import Combine
import Foundation

public enum SidebarTab: String, CaseIterable, Identifiable, Sendable {
    case dashboard = "总览"
    case nodes = "节点与订阅"
    case rules = "分流规则"
    case connections = "实时连接"
    case logs = "运行日志"
    case settings = "设置"

    public var id: String { rawValue }

    public var iconName: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.33percent"
        case .nodes: return "network"
        case .rules: return "arrow.triangle.branch"
        case .connections: return "point.3.connected.trianglepath.dotted"
        case .logs: return "terminal"
        case .settings: return "gearshape"
        }
    }
}

@MainActor
public final class AppState: ObservableObject {
    @Published public var selectedTab: SidebarTab = .dashboard
    @Published public var state: PersistedState

    @Published public var isRunning: Bool = false
    @Published public var isBusy: Bool = false
    @Published public var connectedAt: Date?
    @Published public var statusText: String = "未连接"
    @Published public var errorMessage: String?
    @Published public var toastMessage: String?

    @Published public var currentUpBps: Int64 = 0
    @Published public var currentDownBps: Int64 = 0
    @Published public var trafficHistory: [ClashTrafficPoint] = []
    @Published public var totalUpload: Int64 = 0
    @Published public var totalDownload: Int64 = 0
    @Published public var connections: [ClashConnection] = []
    @Published public var connectionHistory: [ClosedConnectionRecord] = []
    @Published public var processSummaries: [ProcessTrafficSummary] = []
    @Published public var trackedRequests: [TrackedRequest] = []
    @Published public var hostSummaries: [HostTrafficSummary] = []
    @Published public var deviceSummaries: [DeviceTrafficSummary] = []
    @Published public var logs: [CoreLogEntry] = []

    @Published public var latencies: [UUID: Int] = [:] // -1 means timeout/error, >0 means ms
    @Published public var testingNodeIDs: Set<UUID> = []
    @Published public var isTestingAll: Bool = false
    @Published public var isImporting: Bool = false

    @Published public var coreVersion: String?
    @Published public var tunHelperInstalled: Bool = false
    @Published public var isDownloadingCore: Bool = false
    @Published public var coreDownloadStatus: String = ""

    public let coreManager = CoreManager()
    public let clashAPI = ClashAPIClient()

    private var trafficTask: Task<Void, Never>?
    private var logsTask: Task<Void, Never>?
    private var connectionsPollTask: Task<Void, Never>?
    private var toastClearTask: Task<Void, Never>?
    private var lastActiveByID: [String: ClashConnection] = [:]
    private var nextSequenceID: Int = 1001
    private var trackedByID: [String: TrackedRequest] = [:]
    private var lastPollDate: Date = Date()

    public init() {
        self.state = Self.loadPersistedState(from: coreManager.stateURL)
        self.clashAPI.configure(port: state.settings.clashAPIPort, secret: state.settings.clashAPISecret)
        self.coreVersion = coreManager.coreVersionString()
        self.tunHelperInstalled = coreManager.isTUNHelperInstalled()
        seedEmptyTrafficHistory()
        bindCoreCallbacks()
    }

    private func bindCoreCallbacks() {
        coreManager.onOutputLog = { [weak self] entry in
            Task { @MainActor [weak self] in
                self?.appendLog(entry)
            }
        }
        coreManager.onProcessExitedUnexpectedly = { [weak self] code in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                self.isRunning = false
                self.connectedAt = nil
                self.statusText = "内核异常退出 (code \(code))"
                self.errorMessage = "sing-box 内核意外退出，已自动还原系统代理，请查看「运行日志」排查。"
                SystemProxyManager.disableSystemProxy()
                self.stopStreaming()
            }
        }
        coreManager.onNetworkChanged = { [weak self] summary in
            Task { @MainActor [weak self] in
                self?.appendLog(CoreLogEntry(level: "info", message: summary))
            }
        }
    }

    // MARK: - Persistence

    private static func loadPersistedState(from url: URL) -> PersistedState {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return PersistedState()
        }
        return decoded
    }

    public func saveState() {
        do {
            let data = try JSONEncoder().encode(state)
            try data.write(to: coreManager.stateURL, options: .atomic)
        } catch {
            appendLog(CoreLogEntry(level: "error", message: "保存配置失败: \(error.localizedDescription)"))
        }
    }

    // MARK: - Start / Stop / Restart

    public func toggleConnection() async {
        if isRunning {
            stopConnection()
        } else {
            await startConnection()
        }
    }

    public func startConnection() async {
        guard !isBusy else { return }
        if state.nodes.isEmpty {
            errorMessage = "还没有任何可用节点，请先在「节点与订阅」中粘贴链接或导入订阅。"
            return
        }

        isBusy = true
        errorMessage = nil
        statusText = "正在启动..."
        clashAPI.configure(port: state.settings.clashAPIPort, secret: state.settings.clashAPISecret)

        do {
            try coreManager.start(state: state)
            tunHelperInstalled = coreManager.isTUNHelperInstalled()

            // Wait briefly until Clash API responds
            var apiReady = false
            for _ in 0..<25 {
                if await clashAPI.isReady() {
                    apiReady = true
                    break
                }
                try? await Task.sleep(nanoseconds: 150_000_000)
            }

            isRunning = true
            connectedAt = Date()
            statusText = state.settings.tunEnabled ? "透明代理运行中 (TUN)" : "HTTP 系统代理运行中"
            startStreaming()

            if !apiReady {
                appendLog(CoreLogEntry(level: "warning", message: "内核已启动，控制面板接口响应较慢。"))
            }
            showToast(state.settings.tunEnabled ? "已开启透明代理 (TUN)" : "代理已连接")
        } catch {
            isRunning = false
            connectedAt = nil
            statusText = "启动失败"
            errorMessage = error.localizedDescription
            coreManager.stop()
        }

        isBusy = false
    }

    public func stopConnection() {
        stopStreaming()
        coreManager.stop()
        isRunning = false
        connectedAt = nil
        currentUpBps = 0
        currentDownBps = 0

        let now = Date()
        for conn in lastActiveByID.values {
            connectionHistory.insert(ClosedConnectionRecord(connection: conn, closedAt: now), at: 0)
        }
        if connectionHistory.count > 300 {
            connectionHistory = Array(connectionHistory.prefix(300))
        }
        for (id, req) in trackedByID where req.isActive {
            var updated = req
            updated.isActive = false
            updated.closedAt = now
            updated.currentUpBps = 0
            updated.currentDownBps = 0
            trackedByID[id] = updated
        }
        lastActiveByID.removeAll()
        connections = []
        trackedRequests = trackedByID.values.sorted { $0.sequenceID < $1.sequenceID }
        rebuildProcessSummaries()

        statusText = "已断开"
        showToast("已断开代理并恢复系统网络")
    }

    public func restartIfRunning() async {
        saveState()
        guard isRunning else { return }
        await startConnection()
    }

    public func cleanupOnTerminate() {
        stopStreaming()
        coreManager.stop()
        saveState()
    }

    // MARK: - Toggles & Mode Changes

    public func setProxyMode(_ mode: ProxyMode) async {
        state.settings.proxyMode = mode
        saveState()
        if isRunning {
            try? await clashAPI.setMode(mode)
        }
    }

    public func setSystemProxyEnabled(_ enabled: Bool) {
        state.settings.systemProxyEnabled = enabled
        saveState()
        if isRunning {
            if enabled {
                SystemProxyManager.enableSystemProxy(port: state.settings.mixedPort)
                showToast("已开启系统 HTTP/SOCKS5 代理")
            } else {
                SystemProxyManager.disableSystemProxy()
                showToast("已关闭系统 HTTP 代理")
            }
        }
    }

    public func setTunEnabled(_ enabled: Bool) async {
        state.settings.tunEnabled = enabled
        saveState()
        if isRunning {
            await startConnection()
        }
    }

    public func selectNode(_ nodeName: String, forGroup group: String) async {
        if group == "Proxy" {
            state.selectedProxyTag = nodeName
        } else if group == "AI" {
            state.selectedAITag = nodeName
        }
        saveState()
        if isRunning {
            do {
                try await clashAPI.selectProxy(group: group, nodeName: nodeName)
                showToast("\(group) 已切换至：\(nodeName)")
            } catch {
                errorMessage = "切换节点失败：\(error.localizedDescription)"
            }
        }
    }

    // MARK: - Import & Subscriptions

    @discardableResult
    public func importFromText(_ rawText: String, customName: String? = nil) async -> Int {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "请输入订阅链接或节点内容。"
            return 0
        }

        isImporting = true
        errorMessage = nil
        defer { isImporting = false }

        // If the input looks like a single HTTP(S) subscription URL
        if (trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://")),
           !trimmed.contains("\n") {
            let subId = UUID()
            do {
                let result = try await SubscriptionParser.fetchAndParseSubscription(urlString: trimmed, subscriptionId: subId)
                let subName = (customName?.isEmpty == false ? customName : result.suggestedName) ?? "我的订阅"
                let sub = Subscription(id: subId, name: subName, url: trimmed, lastUpdated: Date(), usage: result.usage)
                state.subscriptions.append(sub)
                appendNodesDeduplicated(result.nodes)
                saveState()
                showToast("成功导入订阅「\(subName)」，共 \(result.nodes.count) 个节点 (\(result.detectedFormat))")
                if isRunning { await startConnection() }
                return result.nodes.count
            } catch {
                errorMessage = error.localizedDescription
                return 0
            }
        }

        // Otherwise parse as direct node links / Base64 / Clash YAML / sing-box JSON
        do {
            let result = try SubscriptionParser.parse(trimmed, subscriptionId: nil)
            appendNodesDeduplicated(result.nodes)
            saveState()
            showToast("成功导入 \(result.nodes.count) 个节点 (\(result.detectedFormat))")
            if isRunning { await startConnection() }
            return result.nodes.count
        } catch {
            errorMessage = error.localizedDescription
            return 0
        }
    }

    public func importFromClipboard() async {
        guard let str = NSPasteboard.general.string(forType: .string),
              !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "剪贴板里没有文本内容，请先复制节点链接或订阅地址。"
            return
        }
        await importFromText(str)
    }

    public func importFromFileURL(_ fileURL: URL) async {
        do {
            let text = try String(contentsOf: fileURL, encoding: .utf8)
            await importFromText(text)
        } catch {
            errorMessage = "读取文件失败：\(error.localizedDescription)"
        }
    }

    public func refreshSubscription(_ sub: Subscription) async {
        isImporting = true
        errorMessage = nil
        defer { isImporting = false }

        do {
            let result = try await SubscriptionParser.fetchAndParseSubscription(urlString: sub.url, subscriptionId: sub.id)
            // Replace nodes belonging to this subscription
            state.nodes.removeAll { $0.subscriptionId == sub.id }
            appendNodesDeduplicated(result.nodes)

            if let idx = state.subscriptions.firstIndex(where: { $0.id == sub.id }) {
                state.subscriptions[idx].lastUpdated = Date()
                if let usage = result.usage {
                    state.subscriptions[idx].usage = usage
                }
            }
            saveState()
            showToast("订阅「\(sub.name)」已更新，共 \(result.nodes.count) 个节点")
            if isRunning { await startConnection() }
        } catch {
            errorMessage = "更新订阅失败：\(error.localizedDescription)"
        }
    }

    public func deleteSubscription(_ sub: Subscription) async {
        state.subscriptions.removeAll { $0.id == sub.id }
        state.nodes.removeAll { $0.subscriptionId == sub.id }
        saveState()
        showToast("已删除订阅「\(sub.name)」")
        if isRunning { await startConnection() }
    }

    public func deleteNode(_ node: ProxyNode) async {
        state.nodes.removeAll { $0.id == node.id }
        latencies.removeValue(forKey: node.id)
        saveState()
        if isRunning { await startConnection() }
    }

    private func appendNodesDeduplicated(_ newNodes: [ProxyNode]) {
        let combined = state.nodes + newNodes
        state.nodes = SubscriptionParser.deduplicateTags(combined)
    }

    // MARK: - Latency Testing

    public func testLatency(for node: ProxyNode) async {
        guard isRunning else {
            errorMessage = "请先开启代理开关，再测试节点延迟。"
            return
        }
        testingNodeIDs.insert(node.id)
        let delay = await clashAPI.testDelay(nodeName: node.name)
        latencies[node.id] = delay ?? -1
        testingNodeIDs.remove(node.id)
    }

    public func testAllLatencies() async {
        guard isRunning else {
            errorMessage = "请先开启代理开关，再一键测速。"
            return
        }
        guard !isTestingAll else { return }
        isTestingAll = true
        let nodesSnapshot = state.nodes

        await withTaskGroup(of: (UUID, Int?).self) { group in
            for node in nodesSnapshot {
                testingNodeIDs.insert(node.id)
                group.addTask { [clashAPI] in
                    let delay = await clashAPI.testDelay(nodeName: node.name)
                    return (node.id, delay)
                }
            }
            for await (id, delay) in group {
                latencies[id] = delay ?? -1
                testingNodeIDs.remove(id)
            }
        }
        isTestingAll = false
        showToast("已完成全部节点测速")
    }

    // MARK: - Rules & Core Maintenance

    public func addCustomRule(type: CustomRuleType, value: String, action: CustomRuleAction) async {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state.customRules.insert(CustomRule(type: type, value: trimmed, action: action), at: 0)
        await restartIfRunning()
    }

    public func deleteCustomRule(_ rule: CustomRule) async {
        state.customRules.removeAll { $0.id == rule.id }
        await restartIfRunning()
    }

    public func installTUNHelperExplicitly() {
        do {
            try coreManager.installTUNHelper()
            tunHelperInstalled = coreManager.isTUNHelperInstalled()
            showToast("透明代理权限已授权，以后切换 TUN 模式不再弹窗输密码")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func uninstallTUNHelper() {
        do {
            if state.settings.tunEnabled {
                state.settings.tunEnabled = false
                saveState()
            }
            if isRunning {
                stopConnection()
            }
            try coreManager.uninstallTUNHelper()
            tunHelperInstalled = coreManager.isTUNHelperInstalled()
            showToast("已卸载透明代理后台授权")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func downloadCoreInApp() async {
        guard !isDownloadingCore else { return }
        isDownloadingCore = true
        errorMessage = nil
        do {
            _ = try await coreManager.downloadLatestCore { [weak self] msg in
                Task { @MainActor [weak self] in
                    self?.coreDownloadStatus = msg
                }
            }
            coreVersion = coreManager.coreVersionString()
            showToast("sing-box 内核安装成功")
        } catch {
            errorMessage = error.localizedDescription
        }
        isDownloadingCore = false
    }

    public func configPreviewText() -> String {
        ConfigGenerator.generatePrettyJSONString(state: state, runtimeDirectory: coreManager.runtimeDir)
    }

    public func showToast(_ text: String) {
        toastMessage = text
        toastClearTask?.cancel()
        toastClearTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled {
                toastMessage = nil
            }
        }
    }

    // MARK: - Streaming

    private func startStreaming() {
        stopStreaming()

        trafficTask = clashAPI.streamTraffic { [weak self] sample in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.currentUpBps = sample.up
                self.currentDownBps = sample.down
                self.trafficHistory.append(ClashTrafficPoint(up: sample.up, down: sample.down))
                if self.trafficHistory.count > 60 {
                    self.trafficHistory.removeFirst(self.trafficHistory.count - 60)
                }
            }
        }

        logsTask = clashAPI.streamLogs { [weak self] entry in
            Task { @MainActor [weak self] in
                self?.appendLog(entry)
            }
        }

        connectionsPollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                if let snap = await self.clashAPI.fetchConnections() {
                    self.totalUpload = snap.uploadTotal
                    self.totalDownload = snap.downloadTotal
                    let activeList = snap.connections ?? []
                    self.processConnectionsSnapshot(activeList)
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    public func clearConnectionHistory() {
        connectionHistory.removeAll()
        trackedByID = trackedByID.filter { $0.value.isActive }
        trackedRequests = trackedByID.values.sorted { $0.sequenceID < $1.sequenceID }
        rebuildProcessSummaries()
    }

    private func processConnectionsSnapshot(_ activeList: [ClashConnection]) {
        let activeIDs = Set(activeList.map(\.id))
        let now = Date()
        let dt = max(0.25, now.timeIntervalSince(lastPollDate))
        lastPollDate = now

        // Archive any connections that finished since the last poll
        var newlyClosed: [ClosedConnectionRecord] = []
        for (oldID, oldConn) in lastActiveByID where !activeIDs.contains(oldID) {
            newlyClosed.append(ClosedConnectionRecord(connection: oldConn, closedAt: now))
        }
        if !newlyClosed.isEmpty {
            connectionHistory.insert(contentsOf: newlyClosed, at: 0)
            if connectionHistory.count > 300 {
                connectionHistory = Array(connectionHistory.prefix(300))
            }
        }

        // Mark finished items in trackedByID
        for (id, req) in trackedByID where req.isActive && !activeIDs.contains(id) {
            var updated = req
            updated.isActive = false
            updated.closedAt = now
            updated.currentUpBps = 0
            updated.currentDownBps = 0
            trackedByID[id] = updated
        }

        // Update or insert active connections in trackedByID
        var nextMap: [String: ClashConnection] = [:]
        for conn in activeList {
            nextMap[conn.id] = conn
            if var existing = trackedByID[conn.id] {
                let upDelta = max(0, conn.upload - existing.connection.upload)
                let downDelta = max(0, conn.download - existing.connection.download)
                let upBps = Int64(Double(upDelta) / dt)
                let downBps = Int64(Double(downDelta) / dt)
                existing.connection = conn
                existing.isActive = true
                existing.closedAt = nil
                existing.currentUpBps = upBps
                existing.currentDownBps = downBps
                existing.maxUpBps = max(existing.maxUpBps, upBps)
                existing.maxDownBps = max(existing.maxDownBps, downBps)
                trackedByID[conn.id] = existing
            } else {
                let seq = nextSequenceID
                nextSequenceID += 1
                let startDate = Self.parseISO8601(conn.start) ?? now
                trackedByID[conn.id] = TrackedRequest(
                    id: conn.id,
                    sequenceID: seq,
                    connection: conn,
                    startDate: startDate,
                    closedAt: nil,
                    isActive: true
                )
            }
        }

        // Cap trackedByID at 500 entries by pruning oldest closed records
        if trackedByID.count > 500 {
            let closedSorted = trackedByID.values
                .filter { !$0.isActive }
                .sorted { $0.sequenceID < $1.sequenceID }
            let excess = trackedByID.count - 500
            for item in closedSorted.prefix(excess) {
                trackedByID.removeValue(forKey: item.id)
            }
        }

        lastActiveByID = nextMap
        connections = activeList
        trackedRequests = trackedByID.values.sorted { $0.sequenceID < $1.sequenceID }
        rebuildProcessSummaries()
    }

    private static func parseISO8601(_ raw: String) -> Date? {
        guard !raw.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = fractional.date(from: raw) { return d }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: raw)
    }

    private func rebuildProcessSummaries() {
        struct DomainAgg {
            var upload: Int64 = 0
            var download: Int64 = 0
            var activeCount: Int = 0
            var totalCount: Int = 0
            var lastChain: String = "DIRECT"
            var lastRule: String = ""
            var lastSeen: Date = Date.distantPast
        }

        struct ProcessAgg {
            var processName: String
            var processPath: String = ""
            var activeCount: Int = 0
            var totalCount: Int = 0
            var upload: Int64 = 0
            var download: Int64 = 0
            var domains: [String: DomainAgg] = [:]
        }

        struct HostAgg {
            var host: String
            var activeCount: Int = 0
            var totalCount: Int = 0
            var upload: Int64 = 0
            var download: Int64 = 0
            var lastPolicy: String = "DIRECT"
            var lastSeen: Date = Date.distantPast
        }

        struct DeviceAgg {
            var sourceIP: String
            var isLocal: Bool
            var activeCount: Int = 0
            var totalCount: Int = 0
            var upload: Int64 = 0
            var download: Int64 = 0
        }

        var byProcess: [String: ProcessAgg] = [:]
        var byHost: [String: HostAgg] = [:]
        var byDevice: [String: DeviceAgg] = [:]
        let now = Date()

        for req in trackedByID.values {
            let conn = req.connection
            let isActive = req.isActive
            let seenAt = req.closedAt ?? now
            let procName = conn.displayProcess
            let domain = conn.displayHostOnly
            let chain = req.policyDisplay

            var p = byProcess[procName] ?? ProcessAgg(processName: procName)
            if p.processPath.isEmpty && !conn.metadata.processPath.isEmpty {
                p.processPath = conn.metadata.processPath
            }
            if isActive { p.activeCount += 1 }
            p.totalCount += 1
            p.upload += conn.upload
            p.download += conn.download

            var d = p.domains[domain] ?? DomainAgg()
            d.upload += conn.upload
            d.download += conn.download
            if isActive { d.activeCount += 1 }
            d.totalCount += 1
            if seenAt >= d.lastSeen {
                d.lastSeen = seenAt
                d.lastChain = chain
                d.lastRule = req.ruleTypeDisplay
            }
            p.domains[domain] = d
            byProcess[procName] = p

            var h = byHost[domain] ?? HostAgg(host: domain)
            if isActive { h.activeCount += 1 }
            h.totalCount += 1
            h.upload += conn.upload
            h.download += conn.download
            if seenAt >= h.lastSeen {
                h.lastSeen = seenAt
                h.lastPolicy = chain
            }
            byHost[domain] = h

            let srcIP = conn.metadata.sourceIP.isEmpty ? "127.0.0.1" : conn.metadata.sourceIP
            let isLocal = srcIP == "127.0.0.1" || srcIP == "::1" || srcIP.hasPrefix("172.19.") || srcIP.hasPrefix("fe80:")
            var dev = byDevice[srcIP] ?? DeviceAgg(sourceIP: srcIP, isLocal: isLocal)
            if isActive { dev.activeCount += 1 }
            dev.totalCount += 1
            dev.upload += conn.upload
            dev.download += conn.download
            byDevice[srcIP] = dev
        }

        processSummaries = byProcess.values.map { p in
            let domainStats = p.domains.map { (domain, d) in
                ProcessDomainStat(
                    domain: domain,
                    upload: d.upload,
                    download: d.download,
                    activeCount: d.activeCount,
                    totalCount: d.totalCount,
                    lastChain: d.lastChain,
                    lastRule: d.lastRule,
                    lastSeen: d.lastSeen
                )
            }.sorted {
                if $0.activeCount != $1.activeCount { return $0.activeCount > $1.activeCount }
                return $0.totalTraffic > $1.totalTraffic
            }

            return ProcessTrafficSummary(
                processName: p.processName,
                processPath: p.processPath,
                activeCount: p.activeCount,
                totalCount: p.totalCount,
                upload: p.upload,
                download: p.download,
                domains: domainStats
            )
        }.sorted {
            if ($0.activeCount > 0) != ($1.activeCount > 0) {
                return $0.activeCount > 0
            }
            return $0.totalTraffic > $1.totalTraffic
        }

        hostSummaries = byHost.values.map { h in
            HostTrafficSummary(
                host: h.host,
                activeCount: h.activeCount,
                totalCount: h.totalCount,
                upload: h.upload,
                download: h.download,
                lastPolicy: h.lastPolicy,
                lastSeen: h.lastSeen
            )
        }.sorted {
            if ($0.activeCount != $1.activeCount) { return $0.activeCount > $1.activeCount }
            return $0.totalTraffic > $1.totalTraffic
        }

        deviceSummaries = byDevice.values.map { dev in
            DeviceTrafficSummary(
                sourceIP: dev.sourceIP,
                isLocal: dev.isLocal,
                activeCount: dev.activeCount,
                totalCount: dev.totalCount,
                upload: dev.upload,
                download: dev.download
            )
        }.sorted {
            if $0.isLocal != $1.isLocal { return $0.isLocal }
            return $0.totalTraffic > $1.totalTraffic
        }
    }

    private func stopStreaming() {
        trafficTask?.cancel()
        trafficTask = nil
        logsTask?.cancel()
        logsTask = nil
        connectionsPollTask?.cancel()
        connectionsPollTask = nil
    }

    private func appendLog(_ entry: CoreLogEntry) {
        logs.append(entry)
        if logs.count > 500 {
            logs.removeFirst(logs.count - 500)
        }
    }

    private func seedEmptyTrafficHistory() {
        let now = Date()
        trafficHistory = (0..<30).map { offset in
            ClashTrafficPoint(timestamp: now.addingTimeInterval(Double(offset - 30)), up: 0, down: 0)
        }
    }
}
