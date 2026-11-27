import AppKit
import SingerCore
import SwiftUI

private enum ConnectionMonitorTab: String, CaseIterable, Identifiable {
    case processes = "按软件分组"
    case active = "活跃连接"
    case history = "最近历史"

    var id: String { rawValue }
}

struct ConnectionsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selectedTab: ConnectionMonitorTab = .processes
    @State private var searchText = ""
    @State private var expandedProcesses: Set<String> = []
    @State private var hasAutoExpandedFirst = false

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredProcesses: [ProcessTrafficSummary] {
        guard !query.isEmpty else { return appState.processSummaries }
        return appState.processSummaries.compactMap { summary in
            if summary.processName.lowercased().contains(query) {
                return summary
            }
            let matchingDomains = summary.domains.filter {
                $0.domain.lowercased().contains(query)
                    || $0.lastChain.lowercased().contains(query)
                    || $0.lastRule.lowercased().contains(query)
            }
            guard !matchingDomains.isEmpty else { return nil }
            return ProcessTrafficSummary(
                processName: summary.processName,
                processPath: summary.processPath,
                activeCount: summary.activeCount,
                totalCount: summary.totalCount,
                upload: summary.upload,
                download: summary.download,
                domains: matchingDomains
            )
        }
    }

    private var filteredConnections: [ClashConnection] {
        guard !query.isEmpty else { return appState.connections }
        return appState.connections.filter {
            $0.displayDestination.lowercased().contains(query)
                || $0.displayProcess.lowercased().contains(query)
                || $0.displayChain.lowercased().contains(query)
                || $0.rule.lowercased().contains(query)
        }
    }

    private var filteredHistory: [ClosedConnectionRecord] {
        guard !query.isEmpty else { return appState.connectionHistory }
        return appState.connectionHistory.filter {
            $0.connection.displayDestination.lowercased().contains(query)
                || $0.connection.displayProcess.lowercased().contains(query)
                || $0.connection.displayChain.lowercased().contains(query)
                || $0.connection.rule.lowercased().contains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection

            if !appState.state.settings.findProcess {
                findProcessDisabledBanner
            }

            contentArea
        }
        .onChange(of: appState.processSummaries.first?.id) {
            if !hasAutoExpandedFirst, let firstID = appState.processSummaries.first?.id {
                expandedProcesses.insert(firstID)
                hasAutoExpandedFirst = true
            }
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("实时连接与进程监控")
                        .font(.system(size: 20, weight: .bold))
                    Text("活跃连接 \(appState.connections.count) 个 · 已识别软件 \(appState.processSummaries.count) 个 · 累计下行 \(Formatters.bytes(appState.totalDownload)) · 累计上行 \(Formatters.bytes(appState.totalUpload))")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()

                TextField("过滤软件 / 域名 / 节点 / 规则", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)

                if selectedTab == .history {
                    Button {
                        appState.clearConnectionHistory()
                    } label: {
                        Label("清空历史", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                    .disabled(appState.connectionHistory.isEmpty)
                } else {
                    Button(role: .destructive) {
                        Task { await appState.clashAPI.closeAllConnections() }
                    } label: {
                        Label("断开全部", systemImage: "xmark.circle")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!appState.isRunning || appState.connections.isEmpty)
                }
            }

            Picker("", selection: $selectedTab) {
                ForEach(ConnectionMonitorTab.allCases) { tab in
                    Text(tabTitle(tab)).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 360)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
    }

    private func tabTitle(_ tab: ConnectionMonitorTab) -> String {
        switch tab {
        case .processes: return "按软件分组 (\(appState.processSummaries.count))"
        case .active: return "活跃连接 (\(appState.connections.count))"
        case .history: return "最近历史 (\(appState.connectionHistory.count))"
        }
    }

    private var findProcessDisabledBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(SurgeTheme.warnAmber)
            Text("当前关闭了进程探测，无法区分具体软件名称。")
                .font(.system(size: 12))
            Spacer()
            Button("立即开启进程识别") {
                appState.state.settings.findProcess = true
                Task { await appState.restartIfRunning() }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(SurgeTheme.warnAmber.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 24)
    }

    @ViewBuilder
    private var contentArea: some View {
        switch selectedTab {
        case .processes:
            if filteredProcesses.isEmpty {
                emptyPlaceholder(
                    icon: appState.isRunning ? "app.dashed" : "network.slash",
                    message: appState.isRunning ? "暂无已捕获的软件流量，打开任意网页或 App 试试" : "代理未开启（若之前有历史记录仍可在此查看）"
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredProcesses) { summary in
                            processCard(summary)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }

        case .active:
            if !appState.isRunning {
                emptyPlaceholder(icon: "network.slash", message: "代理未开启，开启后可实时查看每个软件的活跃连接")
            } else if filteredConnections.isEmpty {
                emptyPlaceholder(icon: "checkmark.circle", message: "当前暂无匹配的活跃连接")
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredConnections) { conn in
                            connectionRow(conn)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }

        case .history:
            if filteredHistory.isEmpty {
                emptyPlaceholder(icon: "clock.arrow.circlepath", message: "暂无已结束的连接历史记录")
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredHistory) { record in
                            historyRow(record)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    private func emptyPlaceholder(icon: String, message: String) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Process Summary Card

    private func processCard(_ summary: ProcessTrafficSummary) -> some View {
        let isExpanded = expandedProcesses.contains(summary.id) || !query.isEmpty

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    if expandedProcesses.contains(summary.id) {
                        expandedProcesses.remove(summary.id)
                    } else {
                        expandedProcesses.insert(summary.id)
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    appIconView(for: summary.processPath)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(summary.processName)
                                .font(.system(size: 14, weight: .semibold))
                            if summary.activeCount > 0 {
                                Text("\(summary.activeCount) 活跃")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(SurgeTheme.activeGreen)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(SurgeTheme.activeGreen.opacity(0.14), in: Capsule())
                            }
                        }
                        Text("访问 \(summary.domains.count) 个域名 · 共 \(summary.totalCount) 次连接")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        Text("↓ \(Formatters.bytes(summary.download))")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(SurgeTheme.accentBlue)
                        Text("↑ \(Formatters.bytes(summary.upload))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(SurgeTheme.activeGreen)
                    }

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded && !summary.domains.isEmpty {
                Divider()
                    .padding(.vertical, 10)

                VStack(spacing: 6) {
                    ForEach(summary.domains) { item in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(item.activeCount > 0 ? SurgeTheme.activeGreen : Color.secondary.opacity(0.35))
                                .frame(width: 6, height: 6)

                            Text(item.domain)
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .lineLimit(1)

                            if item.totalCount > 1 {
                                Text("×\(item.totalCount)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            chainBadge(item.lastChain)

                            Text("↓ \(Formatters.bytes(item.download))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(SurgeTheme.accentBlue)
                                .frame(width: 78, alignment: .trailing)

                            Text("↑ \(Formatters.bytes(item.upload))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(SurgeTheme.activeGreen)
                                .frame(width: 72, alignment: .trailing)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
        .surgeCard(padding: 14)
    }

    // MARK: - Active & History Rows

    private func connectionRow(_ conn: ClashConnection) -> some View {
        HStack(spacing: 12) {
            appIconView(for: conn.metadata.processPath, size: 28)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(conn.displayDestination)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                    Text(conn.metadata.network.uppercased())
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                HStack(spacing: 8) {
                    Text(conn.displayProcess)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    chainBadge(conn.displayChain.isEmpty ? "DIRECT" : conn.displayChain)
                    if !conn.rule.isEmpty {
                        Text("规则 \(conn.rule)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("↓ \(Formatters.bytes(conn.download))")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(SurgeTheme.accentBlue)
                Text("↑ \(Formatters.bytes(conn.upload))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(SurgeTheme.activeGreen)
            }

            Button {
                Task { await appState.clashAPI.closeConnection(id: conn.id) }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("断开此连接")
        }
        .surgeCard(padding: 12)
    }

    private func historyRow(_ record: ClosedConnectionRecord) -> some View {
        let conn = record.connection
        return HStack(spacing: 12) {
            appIconView(for: conn.metadata.processPath, size: 26)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(conn.displayDestination)
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                    Text(Formatters.shortTime(record.closedAt))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Text(conn.displayProcess)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    chainBadge(conn.displayChain.isEmpty ? "DIRECT" : conn.displayChain)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("↓ \(Formatters.bytes(conn.download))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(SurgeTheme.accentBlue)
                Text("↑ \(Formatters.bytes(conn.upload))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(SurgeTheme.activeGreen)
            }
        }
        .surgeCard(padding: 11)
    }

    // MARK: - Helpers

    private func chainBadge(_ chain: String) -> some View {
        let isDirect = chain.uppercased() == "DIRECT"
        let isAI = chain.hasPrefix("AI")
        let color: Color = isDirect ? SurgeTheme.activeGreen : (isAI ? SurgeTheme.aiPurple : SurgeTheme.accentBlue)
        return Text(chain)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
            .lineLimit(1)
    }

    @ViewBuilder
    private func appIconView(for processPath: String, size: CGFloat = 32) -> some View {
        if let nsImage = resolveAppIcon(from: processPath) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: size, height: size)
                Image(systemName: "app.fill")
                    .font(.system(size: size * 0.48))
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
