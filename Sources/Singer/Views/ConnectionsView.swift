import AppKit
import SingerCore
import SwiftUI

private enum InspectorTopTab: String, CaseIterable, Identifiable {
    case recent = "Recent Requests"
    case active = "Active Connection"
    case dns = "DNS"
    case devices = "Devices"
    case stats = "Traffic Statistics"
    case logbook = "Logbook"

    var id: String { rawValue }
}

private enum SidebarFilterMode: String, CaseIterable, Identifiable {
    case byClient = "By Client"
    case byHost = "By Host"

    var id: String { rawValue }
}

private enum DetailInspectorTab: String, CaseIterable, Identifiable {
    case general = "General"
    case quickRules = "Quick Rules"

    var id: String { rawValue }
}

struct ConnectionsView: View {
    @EnvironmentObject private var appState: AppState

    @State private var topTab: InspectorTopTab = .recent
    @State private var sidebarMode: SidebarFilterMode = .byClient
    @State private var selectedClientFilter: String? = nil
    @State private var selectedHostFilter: String? = nil
    @State private var searchText: String = ""
    @State private var sortAscending: Bool = false
    @State private var selectedRequestID: String? = nil
    @State private var isDetailCollapsed: Bool = false
    @State private var detailTab: DetailInspectorTab = .general

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var baseRequests: [TrackedRequest] {
        let source = (topTab == .active) ? appState.trackedRequests.filter(\.isActive) : appState.trackedRequests
        let filtered = source.filter { req in
            if sidebarMode == .byClient, let client = selectedClientFilter {
                if req.connection.displayProcess != client { return false }
            } else if sidebarMode == .byHost, let host = selectedHostFilter {
                if req.connection.displayHostOnly != host { return false }
            }
            if !query.isEmpty {
                let c = req.connection
                let matched = c.displayDestination.lowercased().contains(query)
                    || c.displayProcess.lowercased().contains(query)
                    || req.policyDisplay.lowercased().contains(query)
                    || req.ruleTypeDisplay.lowercased().contains(query)
                    || req.rulePayloadDisplay.lowercased().contains(query)
                    || req.methodLabel.lowercased().contains(query)
                if !matched { return false }
            }
            return true
        }
        return sortAscending
            ? filtered.sorted { $0.sequenceID < $1.sequenceID }
            : filtered.sorted { $0.sequenceID > $1.sequenceID }
    }

    private var selectedRequest: TrackedRequest? {
        if let id = selectedRequestID, let found = baseRequests.first(where: { $0.id == id }) {
            return found
        }
        return baseRequests.first
    }

    var body: some View {
        HStack(spacing: 0) {
            leftSidebar
                .frame(width: 196)
                .background(.ultraThinMaterial)

            Divider()

            VStack(spacing: 0) {
                topBar

                if !appState.state.settings.findProcess {
                    findProcessHintBar
                }

                Divider()

                mainPanelBody
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Left Sidebar (By Client / By Host)

    private var leftSidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $sidebarMode) {
                ForEach(SidebarFilterMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.top, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    sectionLabel("Requests")

                    sidebarAllRow(
                        title: sidebarMode == .byClient ? "All Clients" : "All Hosts",
                        count: topTab == .active ? appState.connections.count : appState.trackedRequests.count,
                        isSelected: sidebarMode == .byClient ? (selectedClientFilter == nil) : (selectedHostFilter == nil)
                    ) {
                        selectedClientFilter = nil
                        selectedHostFilter = nil
                    }

                    if sidebarMode == .byClient {
                        sectionLabel("Local Processes")
                            .padding(.top, 8)

                        if appState.processSummaries.isEmpty {
                            Text("暂无捕获进程")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                        } else {
                            ForEach(appState.processSummaries) { proc in
                                sidebarProcessRow(proc)
                            }
                        }

                        let remoteDevices = appState.deviceSummaries.filter { !$0.isLocal }
                        if !remoteDevices.isEmpty {
                            sectionLabel("Remote Clients")
                                .padding(.top, 8)
                            ForEach(remoteDevices) { dev in
                                HStack(spacing: 7) {
                                    Image(systemName: "desktopcomputer")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                    Text(dev.sourceIP)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(dev.totalCount)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                            }
                        }
                    } else {
                        sectionLabel("Hosts")
                            .padding(.top, 8)

                        if appState.hostSummaries.isEmpty {
                            Text("暂无访问域名")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                        } else {
                            ForEach(appState.hostSummaries) { hostItem in
                                sidebarHostRow(hostItem)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 2)
    }

    private func sidebarAllRow(title: String, count: Int, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: "tray.full.fill")
                    .font(.system(size: 11.5))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Text("\(count)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                isSelected ? SurgeTheme.accentBlue : Color.clear,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sidebarProcessRow(_ proc: ProcessTrafficSummary) -> some View {
        let isSelected = selectedClientFilter == proc.processName
        return Button {
            selectedClientFilter = proc.processName
            if topTab != .recent && topTab != .active {
                topTab = .recent
            }
        } label: {
            HStack(spacing: 7) {
                appIconView(for: proc.processPath, size: 17)
                Text(proc.processName)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer()
                if proc.activeCount > 0 {
                    Circle()
                        .fill(isSelected ? Color.white : SurgeTheme.activeGreen)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                isSelected ? SurgeTheme.accentBlue : Color.clear,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sidebarHostRow(_ item: HostTrafficSummary) -> some View {
        let isSelected = selectedHostFilter == item.host
        return Button {
            selectedHostFilter = item.host
            if topTab != .recent && topTab != .active {
                topTab = .recent
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(item.activeCount > 0 ? (isSelected ? Color.white : SurgeTheme.activeGreen) : Color.secondary.opacity(0.4))
                    .frame(width: 6, height: 6)
                Text(item.host)
                    .font(.system(size: 11.5, design: .monospaced))
                    .lineLimit(1)
                Spacer()
                Text(Formatters.bytes(item.totalTraffic))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                isSelected ? SurgeTheme.accentBlue : Color.clear,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Top Tab Bar & Filter

    private var topBar: some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(InspectorTopTab.allCases) { tab in
                        let isSelected = topTab == tab
                        Button {
                            topTab = tab
                        } label: {
                            Text(tab.rawValue)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .background(
                                    isSelected ? Color.primary.opacity(0.11) : Color.clear,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                TextField("Filter", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(width: 150)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.06), in: Capsule())

            if topTab == .recent {
                Button("清空") {
                    appState.clearConnectionHistory()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(appState.trackedRequests.isEmpty)
            } else if topTab == .active {
                Button(role: .destructive) {
                    Task { await appState.clashAPI.closeAllConnections() }
                } label: {
                    Text("断开全部")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!appState.isRunning || appState.connections.isEmpty)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.bar)
    }

    private var findProcessHintBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(SurgeTheme.warnAmber)
            Text("当前未开启进程识别（find_process），Client 列将显示为「系统 / 未知」。")
                .font(.system(size: 11.5))
            Spacer()
            Button("开启进程识别") {
                appState.state.settings.findProcess = true
                Task { await appState.restartIfRunning() }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(SurgeTheme.warnAmber.opacity(0.12))
    }

    // MARK: - Main Panel Switcher

    @ViewBuilder
    private var mainPanelBody: some View {
        switch topTab {
        case .recent, .active:
            requestsTableAndInspector
        case .dns:
            dnsOverviewPanel
        case .devices:
            devicesOverviewPanel
        case .stats:
            trafficStatsPanel
        case .logbook:
            embeddedLogbookPanel
        }
    }

    // MARK: - Surge-style 11-Column Request Table + Bottom Inspector

    private var requestsTableAndInspector: some View {
        VStack(spacing: 0) {
            tableHeaderRow
            Divider()

            if baseRequests.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: appState.isRunning ? "waveform.path" : "network.slash")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text(appState.isRunning ? "暂无匹配的网络请求，打开浏览器或任意 App 即可实时捕获" : "代理未开启（已关闭时的历史请求仍会保留在此）")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(baseRequests.enumerated()), id: \.element.id) { index, req in
                            requestTableRow(req, isEven: index.isMultiple(of: 2), isSelected: selectedRequest?.id == req.id)
                                .onTapGesture {
                                    selectedRequestID = req.id
                                    if isDetailCollapsed {
                                        isDetailCollapsed = false
                                    }
                                }
                        }
                    }
                }
            }

            if let selected = selectedRequest {
                Divider()
                bottomInspector(for: selected)
            }
        }
    }

    private var tableHeaderRow: some View {
        HStack(spacing: 8) {
            Spacer().frame(width: 10)

            Button {
                sortAscending.toggle()
            } label: {
                HStack(spacing: 2) {
                    Text("ID")
                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5))
                }
                .frame(width: 44, alignment: .leading)
            }
            .buttonStyle(.plain)

            Text("Date").frame(width: 62, alignment: .leading)
            Text("Client").frame(width: 126, alignment: .leading)
            Text("Rule").frame(width: 170, alignment: .leading)
            Text("Policy").frame(width: 125, alignment: .leading)
            Text("Up").frame(width: 62, alignment: .trailing)
            Text("Down").frame(width: 66, alignment: .trailing)
            Text("Duration").frame(width: 58, alignment: .trailing)
            Text("Method").frame(width: 56, alignment: .center)
            Text("URL").frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.03))
    }

    private func requestTableRow(_ req: TrackedRequest, isEven: Bool, isSelected: Bool) -> some View {
        let conn = req.connection
        let rowBg: Color = isSelected
            ? SurgeTheme.accentBlue
            : (isEven ? Color.clear : Color.primary.opacity(0.025))

        return HStack(spacing: 8) {
            Circle()
                .fill(req.isActive ? SurgeTheme.warnAmber : SurgeTheme.activeGreen)
                .frame(width: 7, height: 7)
                .frame(width: 10)

            Text("\(req.sequenceID)")
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 44, alignment: .leading)
                .foregroundStyle(isSelected ? .white : .secondary)

            Text(Formatters.shortTime(req.startDate))
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 62, alignment: .leading)

            HStack(spacing: 5) {
                appIconView(for: conn.metadata.processPath, size: 15)
                Text(conn.displayProcess)
                    .font(.system(size: 11.5))
                    .lineLimit(1)
            }
            .frame(width: 126, alignment: .leading)

            HStack(spacing: 4) {
                Text(req.ruleTypeDisplay)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(isSelected ? .white.opacity(0.8) : .secondary)
                    .lineLimit(1)
                if !req.rulePayloadDisplay.isEmpty {
                    Text(req.rulePayloadDisplay)
                        .font(.system(size: 11))
                        .lineLimit(1)
                }
            }
            .frame(width: 170, alignment: .leading)

            Text(req.policyDisplay)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isSelected ? .white : (req.policyDisplay == "DIRECT" ? SurgeTheme.activeGreen : SurgeTheme.accentBlue))
                .lineLimit(1)
                .frame(width: 125, alignment: .leading)

            Text(Formatters.bytes(conn.upload))
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 62, alignment: .trailing)

            Text(Formatters.bytes(conn.download))
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 66, alignment: .trailing)

            TimelineView(.periodic(from: .now, by: 1.0)) { context in
                Text(Formatters.duration(req.durationSeconds(now: context.date)))
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 58, alignment: .trailing)
            }

            methodBadge(req.methodLabel)
                .frame(width: 56, alignment: .center)

            Text(conn.displayDestination)
                .font(.system(size: 11.5, design: .monospaced))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(isSelected ? .white : .primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(rowBg)
        .contentShape(Rectangle())
    }

    // MARK: - Bottom Collapsible Inspector

    private func bottomInspector(for req: TrackedRequest) -> some View {
        let conn = req.connection
        return VStack(alignment: .leading, spacing: 0) {
            // Proxy Control & Collapse Bar
            HStack(spacing: 8) {
                Menu("Proxy Control") {
                    if req.isActive {
                        Button("断开此连接", role: .destructive) {
                            Task { await appState.clashAPI.closeConnection(id: req.id) }
                        }
                    }
                    Button("复制域名 (\(conn.displayHostOnly))") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(conn.displayHostOnly, forType: .string)
                        appState.showToast("已复制域名：\(conn.displayHostOnly)")
                    }
                    Divider()
                    Button("将此域名设为直连 (DIRECT)") {
                        Task { await appState.addCustomRule(type: .domainSuffix, value: conn.displayHostOnly, action: .direct) }
                    }
                    Button("将此域名设为走代理 (Proxy)") {
                        Task { await appState.addCustomRule(type: .domainSuffix, value: conn.displayHostOnly, action: .proxy) }
                    }
                    Button("将此域名设为 AI 专线") {
                        Task { await appState.addCustomRule(type: .domainSuffix, value: conn.displayHostOnly, action: .ai) }
                    }
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)
                .frame(width: 120)

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isDetailCollapsed.toggle()
                    }
                } label: {
                    Image(systemName: isDetailCollapsed ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(4)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.03))

            if !isDetailCollapsed {
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        appIconView(for: conn.metadata.processPath, size: 30)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(conn.displayProcess)
                                .font(.system(size: 13.5, weight: .bold))
                            HStack(spacing: 6) {
                                methodBadge(req.methodLabel)
                                Text(conn.displayDestination)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }

                        Spacer()

                        HStack(spacing: 5) {
                            Circle()
                                .fill(req.isActive ? SurgeTheme.warnAmber : SurgeTheme.activeGreen)
                                .frame(width: 7, height: 7)
                            Text(req.isActive ? "Active" : "Completed")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                    }

                    Picker("", selection: $detailTab) {
                        ForEach(DetailInspectorTab.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 210)

                    if detailTab == .general {
                        HStack(alignment: .top, spacing: 10) {
                            inspectorBox(title: "Traffic & Bandwidth") {
                                kvRow("Total Upload", Formatters.bytes(conn.upload))
                                kvRow("Total Download", Formatters.bytes(conn.download))
                                kvRow("Current Speed", "↑\(Formatters.speed(req.currentUpBps)) ↓\(Formatters.speed(req.currentDownBps))")
                                kvRow("Max Bandwidth", "↑\(Formatters.speed(req.maxUpBps)) ↓\(Formatters.speed(req.maxDownBps))")
                            }

                            inspectorBox(title: "Policy & Address") {
                                kvRow("Rule", req.rulePayloadDisplay.isEmpty ? req.ruleTypeDisplay : "\(req.ruleTypeDisplay) \(req.rulePayloadDisplay)")
                                kvRow("Policy", req.policyDisplay)
                                kvRow("Client Address", "\(conn.metadata.sourceIP.isEmpty ? "127.0.0.1" : conn.metadata.sourceIP):\(conn.metadata.sourcePort)")
                                kvRow("Remote IP", conn.metadata.destinationIP.isEmpty ? "N/A" : conn.metadata.destinationIP)
                            }

                            inspectorBox(title: "Misc & Process") {
                                kvRow("Hostname", conn.displayHostOnly)
                                kvRow("Start Time", Formatters.fullDateTime(req.startDate))
                                kvRow("Network / DNS", "\(conn.metadata.network.uppercased()) · \(conn.metadata.dnsMode.isEmpty ? "normal" : conn.metadata.dnsMode)")
                                kvRow("Process Path", conn.metadata.processPath.isEmpty ? conn.displayProcess : conn.metadata.processPath)
                            }
                        }
                    } else {
                        HStack(spacing: 10) {
                            Button("将域名 \(conn.displayHostOnly) 设为直连") {
                                Task { await appState.addCustomRule(type: .domainSuffix, value: conn.displayHostOnly, action: .direct) }
                            }
                            .buttonStyle(.bordered)

                            Button("将域名 \(conn.displayHostOnly) 走代理") {
                                Task { await appState.addCustomRule(type: .domainSuffix, value: conn.displayHostOnly, action: .proxy) }
                            }
                            .buttonStyle(.borderedProminent)

                            Button("将域名 \(conn.displayHostOnly) 走 AI 专线") {
                                Task { await appState.addCustomRule(type: .domainSuffix, value: conn.displayHostOnly, action: .ai) }
                            }
                            .buttonStyle(.bordered)

                            if !conn.metadata.process.isEmpty {
                                Button("将进程 \(conn.displayProcess) 强制直连") {
                                    Task { await appState.addCustomRule(type: .processName, value: conn.displayProcess, action: .direct) }
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
                .padding(14)
                .background(.regularMaterial)
            }
        }
    }

    private func inspectorBox<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(SurgeTheme.subtleBorder, lineWidth: 1)
        )
    }

    private func kvRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("\(key):")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
    }

    // MARK: - Other Top Tabs (DNS / Devices / Traffic Statistics / Logbook)

    private var dnsOverviewPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    inspectorBox(title: "本地直连 DNS (local_dns)") {
                        kvRow("服务器", appState.state.settings.localDNS)
                        kvRow("用途", "国内网站、Apple、.local、节点域名")
                    }
                    inspectorBox(title: "远程加密 DNS (remote_dns)") {
                        kvRow("服务器", "https://\(appState.state.settings.remoteDNS)/dns-query")
                        kvRow("用途", "海外未命中直连域名 (走 Proxy)")
                    }
                    inspectorBox(title: "FakeIP 引擎 (TUN 专属)") {
                        kvRow("状态", appState.state.settings.tunEnabled ? "已开启 (198.18.0.0/15)" : "当前为 HTTP 模式未启用")
                        kvRow("反向映射", "已启用 (面板显示真实域名)")
                    }
                }

                Text("已捕获域名解析记录 (\(appState.hostSummaries.count))")
                    .font(.system(size: 13.5, weight: .semibold))

                ForEach(appState.hostSummaries) { item in
                    HStack {
                        Circle()
                            .fill(item.activeCount > 0 ? SurgeTheme.activeGreen : Color.secondary.opacity(0.4))
                            .frame(width: 7, height: 7)
                        Text(item.host)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                        Spacer()
                        Text(item.lastPolicy)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(item.lastPolicy == "DIRECT" ? SurgeTheme.activeGreen : SurgeTheme.accentBlue)
                        Text("连接 \(item.totalCount) 次")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .trailing)
                    }
                    .surgeCard(padding: 10)
                }
            }
            .padding(18)
        }
    }

    private var devicesOverviewPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("已连接设备 (\(appState.deviceSummaries.count))")
                    .font(.system(size: 14, weight: .semibold))

                ForEach(appState.deviceSummaries) { dev in
                    HStack(spacing: 12) {
                        Image(systemName: dev.isLocal ? "macmini.fill" : "iphone")
                            .font(.system(size: 22))
                            .foregroundStyle(SurgeTheme.accentBlue)
                            .frame(width: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dev.isLocal ? "本机 Mac (\(dev.sourceIP))" : "局域网设备 (\(dev.sourceIP))")
                                .font(.system(size: 13.5, weight: .semibold))
                            Text("活跃连接 \(dev.activeCount) 个 · 累计请求 \(dev.totalCount) 次")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("↓ \(Formatters.bytes(dev.download))")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(SurgeTheme.accentBlue)
                            Text("↑ \(Formatters.bytes(dev.upload))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(SurgeTheme.activeGreen)
                        }
                    }
                    .surgeCard(padding: 14)
                }
            }
            .padding(18)
        }
    }

    private var trafficStatsPanel: some View {
        let maxTraffic = max(1, appState.processSummaries.map(\.totalTraffic).max() ?? 1)
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("按软件进程流量排行")
                    .font(.system(size: 14, weight: .semibold))

                ForEach(appState.processSummaries) { proc in
                    let ratio = Double(proc.totalTraffic) / Double(maxTraffic)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            appIconView(for: proc.processPath, size: 24)
                            Text(proc.processName)
                                .font(.system(size: 13, weight: .semibold))
                            Text("\(proc.domains.count) 个域名 · \(proc.totalCount) 次请求")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("↓ \(Formatters.bytes(proc.download))  ↑ \(Formatters.bytes(proc.upload))")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        }

                        GeometryReader { geo in
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                                .overlay(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(LinearGradient(colors: [SurgeTheme.accentBlue, SurgeTheme.accentCyan], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(4, geo.size.width * ratio))
                                }
                        }
                        .frame(height: 6)
                    }
                    .surgeCard(padding: 12)
                    .onTapGesture {
                        selectedClientFilter = proc.processName
                        sidebarMode = .byClient
                        topTab = .recent
                    }
                }
            }
            .padding(18)
        }
    }

    private var embeddedLogbookPanel: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(appState.logs) { entry in
                    HStack(alignment: .top, spacing: 8) {
                        Text(Formatters.shortTime(entry.timestamp))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text(entry.level.uppercased())
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(entry.level == "error" ? SurgeTheme.dangerRed : SurgeTheme.accentBlue)
                            .frame(width: 52, alignment: .leading)
                        Text(entry.message)
                            .font(.system(size: 11.5, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(16)
        }
    }

    // MARK: - Helpers

    private func methodBadge(_ method: String) -> some View {
        let color: Color
        switch method {
        case "HTTPS": color = SurgeTheme.warnAmber
        case "HTTP": color = SurgeTheme.accentBlue
        case "UDP": color = SurgeTheme.aiPurple
        default: color = Color.teal
        }
        return Text(method)
            .font(.system(size: 9.5, weight: .bold, design: .rounded))
            .foregroundStyle(.black.opacity(0.85))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.90), in: Capsule())
    }

    @ViewBuilder
    private func appIconView(for processPath: String, size: CGFloat) -> some View {
        if let nsImage = resolveAppIcon(from: processPath) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: max(3, size * 0.22), style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: max(3, size * 0.22), style: .continuous)
                    .fill(Color.primary.opacity(0.09))
                    .frame(width: size, height: size)
                Image(systemName: "terminal.fill")
                    .font(.system(size: size * 0.5))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func resolveAppIcon(from processPath: String) -> NSImage? {
        guard !processPath.isEmpty else { return nil }
        if let range = processPath.range(of: ".app/") {
            let bundlePath = String(processPath[..<range.upperBound].dropLast())
            return NSWorkspace.shared.icon(forFile: bundlePath)
        }
        if FileManager.default.fileExists(atPath: processPath) {
            return NSWorkspace.shared.icon(forFile: processPath)
        }
        return nil
    }
}
