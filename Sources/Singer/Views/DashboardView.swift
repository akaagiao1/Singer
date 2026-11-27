import Charts
import SingerCore
import SwiftUI
import UniformTypeIdentifiers

struct DashboardView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var showImportSheet: Bool
    @State private var isDropTargeted = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                heroControlCard

                HStack(alignment: .top, spacing: 18) {
                    trafficChartCard
                    quickDropCard
                }

                strategyGroupsSection
            }
            .padding(24)
        }
    }

    // MARK: - Hero Control Card

    private var heroControlCard: some View {
        VStack(spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: appState.isRunning
                                    ? [SurgeTheme.activeGreen.opacity(0.25), SurgeTheme.accentCyan.opacity(0.15)]
                                    : [Color.secondary.opacity(0.15), Color.secondary.opacity(0.05)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 56, height: 56)
                    Image(systemName: appState.isRunning ? "bolt.shield.fill" : "bolt.shield")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(appState.isRunning ? SurgeTheme.activeGreen : .secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        Text(appState.isRunning ? "Singer 正在保护你的网络" : "代理服务已停止")
                            .font(.system(size: 19, weight: .bold))
                        if appState.isRunning {
                            TimelineView(.periodic(from: .now, by: 1.0)) { context in
                                Text(Formatters.uptime(since: appState.connectedAt, now: context.date))
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(SurgeTheme.activeGreen)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(SurgeTheme.activeGreen.opacity(0.14), in: Capsule())
                            }
                        }
                    }

                    Text(statusSubtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    Task { await appState.toggleConnection() }
                } label: {
                    HStack(spacing: 8) {
                        if appState.isBusy {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: appState.isRunning ? "stop.fill" : "play.fill")
                        }
                        Text(appState.isRunning ? "停止代理" : "立即开启")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .foregroundStyle(.white)
                    .background(
                        appState.isRunning ? SurgeTheme.dangerRed : SurgeTheme.accentBlue,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(appState.isBusy)
            }

            Divider()

            HStack(spacing: 14) {
                // Mode Segmented
                VStack(alignment: .leading, spacing: 5) {
                    Text("出站模式")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Picker("", selection: Binding(
                        get: { appState.state.settings.proxyMode },
                        set: { mode in Task { await appState.setProxyMode(mode) } }
                    )) {
                        ForEach(ProxyMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 260)
                }

                Spacer()

                // HTTP System Proxy Toggle
                modeTogglePill(
                    title: "HTTP 系统代理",
                    subtitle: "端口 \(appState.state.settings.mixedPort)",
                    icon: "globe",
                    isOn: Binding(
                        get: { appState.state.settings.systemProxyEnabled },
                        set: { appState.setSystemProxyEnabled($0) }
                    )
                )

                // TUN Transparent Proxy Toggle
                modeTogglePill(
                    title: "透明代理 (TUN)",
                    subtitle: "接管终端与全系统流量",
                    icon: "shield.lefthalf.filled",
                    isOn: Binding(
                        get: { appState.state.settings.tunEnabled },
                        set: { val in Task { await appState.setTunEnabled(val) } }
                    )
                )
            }
        }
        .surgeCard(padding: 20)
    }

    private var statusSubtitle: String {
        if appState.state.nodes.isEmpty {
            return "提示：先在右侧或右上角导入机场订阅 / 节点链接，即可一键上网"
        }
        if appState.isRunning {
            return "当前节点：\(appState.state.selectedProxyTag) · 活跃连接 \(appState.connections.count) 个 · 已载入 \(appState.state.nodes.count) 个节点"
        }
        return "已就绪 \(appState.state.nodes.count) 个节点 · 点击右侧「立即开启」开始加速"
    }

    private func modeTogglePill(title: String, subtitle: String, icon: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isOn.wrappedValue ? SurgeTheme.accentBlue : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Traffic Chart

    private var trafficChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("实时流量监控", systemImage: "waveform.path.ecg")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                HStack(spacing: 16) {
                    metricBadge(title: "下载", speed: Formatters.speed(appState.currentDownBps), total: Formatters.bytes(appState.totalDownload), color: SurgeTheme.accentBlue)
                    metricBadge(title: "上传", speed: Formatters.speed(appState.currentUpBps), total: Formatters.bytes(appState.totalUpload), color: SurgeTheme.activeGreen)
                }
            }

            Chart {
                ForEach(appState.trafficHistory) { point in
                    AreaMark(
                        x: .value("时间", point.timestamp),
                        y: .value("下载", Double(point.down) / 1024.0)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [SurgeTheme.accentBlue.opacity(0.35), SurgeTheme.accentBlue.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("时间", point.timestamp),
                        y: .value("下载", Double(point.down) / 1024.0)
                    )
                    .foregroundStyle(SurgeTheme.accentBlue)
                    .lineStyle(StrokeStyle(lineWidth: 2))

                    LineMark(
                        x: .value("时间", point.timestamp),
                        y: .value("上传", Double(point.up) / 1024.0)
                    )
                    .foregroundStyle(SurgeTheme.activeGreen)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading) { val in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3]))
                    AxisValueLabel {
                        if let kb = val.as(Double.self) {
                            Text(kb >= 1024 ? String(format: "%.1fM", kb / 1024) : "\(Int(kb))K")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .frame(height: 150)
        }
        .surgeCard()
    }

    private func metricBadge(title: String, speed: String, total: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(title) \(speed)")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                Text("累计 \(total)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Beginner Quick Drop Import Card

    private var quickDropCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("小白无脑导入", systemImage: "wand.and.stars")
                .font(.system(size: 14, weight: .semibold))

            VStack(spacing: 10) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(isDropTargeted ? SurgeTheme.accentBlue : .secondary)
                Text("把 Clash 配置 / 节点文本拖到这里")
                    .font(.system(size: 12.5, weight: .medium))
                Text("支持机场订阅 URL、Clash YAML、vless / hysteria2 / vmess / trojan / ss / tuic")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 8) {
                    Button {
                        Task { await appState.importFromClipboard() }
                    } label: {
                        Label("一键从剪贴板导入", systemImage: "doc.on.clipboard")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("手动输入") {
                        showImportSheet = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 145)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isDropTargeted ? SurgeTheme.accentBlue : Color.secondary.opacity(0.25),
                        style: StrokeStyle(lineWidth: 1.5, dash: [6])
                    )
                    .background(isDropTargeted ? SurgeTheme.accentBlue.opacity(0.08) : Color.clear)
            )
            .onDrop(of: [.fileURL, .plainText], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers)
            }
        }
        .frame(width: 310)
        .surgeCard()
    }

    // MARK: - Strategy Groups (Surge Style Cards)

    private var strategyGroupsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("策略组与节点快速切换")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Button {
                    Task { await appState.testAllLatencies() }
                } label: {
                    Label(appState.isTestingAll ? "测速中..." : "一键测速", systemImage: "speedometer")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!appState.isRunning || appState.isTestingAll || appState.state.nodes.isEmpty)
            }

            strategyGroupCard(
                title: "Proxy（默认国外代理）",
                subtitle: "所有海外流量与未命中直连的请求",
                icon: "paperplane.fill",
                iconColor: SurgeTheme.accentBlue,
                groupName: "Proxy",
                selectedTag: appState.state.selectedProxyTag,
                includeProxyPointer: false
            )

            if appState.state.settings.routingToggles.aiGroup {
                strategyGroupCard(
                    title: "AI 专线（ChatGPT / Claude / Gemini）",
                    subtitle: "建议选择美国 / 新加坡 / 日本等支持 AI 的干净节点",
                    icon: "sparkles",
                    iconColor: SurgeTheme.aiPurple,
                    groupName: "AI",
                    selectedTag: appState.state.selectedAITag,
                    includeProxyPointer: true
                )
            }
        }
    }

    private func strategyGroupCard(
        title: String,
        subtitle: String,
        icon: String,
        iconColor: Color,
        groupName: String,
        selectedTag: String,
        includeProxyPointer: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(iconColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("当前：\(selectedTag)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(iconColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(iconColor.opacity(0.12), in: Capsule())
            }

            if appState.state.nodes.isEmpty {
                Text("暂无节点，点击右上角「+ 快速导入节点」添加即可。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                let columns = [GridItem(.adaptive(minimum: 185, maximum: 260), spacing: 10)]
                LazyVGrid(columns: columns, spacing: 10) {
                    if includeProxyPointer {
                        nodeChoiceChip(name: "Proxy", subtitle: "跟随默认代理", latency: nil, isSelected: selectedTag == "Proxy") {
                            Task { await appState.selectNode("Proxy", forGroup: groupName) }
                        }
                    }
                    nodeChoiceChip(name: "Auto", subtitle: "自动选最快节点", latency: nil, isSelected: selectedTag == "Auto") {
                        Task { await appState.selectNode("Auto", forGroup: groupName) }
                    }
                    ForEach(appState.state.nodes) { node in
                        nodeChoiceChip(
                            name: node.name,
                            subtitle: node.protocolType.displayName,
                            latency: appState.latencies[node.id],
                            isSelected: selectedTag == node.name
                        ) {
                            Task { await appState.selectNode(node.name, forGroup: groupName) }
                        }
                    }
                }
            }
        }
        .surgeCard()
    }

    private func nodeChoiceChip(
        name: String,
        subtitle: String,
        latency: Int?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
                }
                Spacer()
                if let ms = latency {
                    Text(ms < 0 ? "超时" : "\(ms)ms")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(isSelected ? .white : (ms < 0 ? SurgeTheme.dangerRed : (ms < 180 ? SurgeTheme.activeGreen : SurgeTheme.warnAmber)))
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                isSelected ? SurgeTheme.accentBlue : Color.primary.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                        Task { @MainActor in
                            await appState.importFromFileURL(url)
                        }
                    } else if let url = item as? URL {
                        Task { @MainActor in
                            await appState.importFromFileURL(url)
                        }
                    }
                }
                return true
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                    if let str = item as? String {
                        Task { @MainActor in
                            await appState.importFromText(str)
                        }
                    } else if let data = item as? Data, let str = String(data: data, encoding: .utf8) {
                        Task { @MainActor in
                            await appState.importFromText(str)
                        }
                    }
                }
                return true
            }
        }
        return false
    }
}
