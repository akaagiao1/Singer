import SingerCore
import SwiftUI
import UniformTypeIdentifiers

struct NodesView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var showImportSheet: Bool
    @State private var searchText = ""
    @State private var showFileImporter = false

    private var filteredNodes: [ProxyNode] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return appState.state.nodes }
        return appState.state.nodes.filter {
            $0.name.lowercased().contains(q)
                || $0.server.lowercased().contains(q)
                || $0.protocolType.displayName.lowercased().contains(q)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerActions

                if !appState.state.subscriptions.isEmpty {
                    subscriptionsSection
                }

                nodesSection
            }
            .padding(24)
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.yaml, .json, .plainText, .text],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                let accessed = url.startAccessingSecurityScopedResource()
                Task {
                    await appState.importFromFileURL(url)
                    if accessed { url.stopAccessingSecurityScopedResource() }
                }
            }
        }
    }

    private var headerActions: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("节点与订阅")
                    .font(.system(size: 20, weight: .bold))
                Text("支持机场订阅、Clash YAML、sing-box JSON 及各种单节点分享链接")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()

            Button {
                Task { await appState.importFromClipboard() }
            } label: {
                Label("剪贴板导入", systemImage: "doc.on.clipboard")
            }
            .buttonStyle(.bordered)

            Button {
                showFileImporter = true
            } label: {
                Label("导入文件", systemImage: "doc.badge.plus")
            }
            .buttonStyle(.bordered)

            Button {
                showImportSheet = true
            } label: {
                Label("添加订阅 / 链接", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var subscriptionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("机场订阅 (\(appState.state.subscriptions.count))")
                .font(.system(size: 14, weight: .semibold))

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14)], spacing: 14) {
                ForEach(appState.state.subscriptions) { sub in
                    let subNodeCount = appState.state.nodes.filter { $0.subscriptionId == sub.id }.count
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "cloud.fill")
                                .foregroundStyle(SurgeTheme.accentBlue)
                            Text(sub.name)
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                            Text("\(subNodeCount) 节点")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                        }

                        if let usage = sub.usage, usage.total > 0 {
                            VStack(alignment: .leading, spacing: 4) {
                                ProgressView(value: usage.progress)
                                    .tint(usage.progress > 0.85 ? SurgeTheme.dangerRed : SurgeTheme.accentBlue)
                                HStack {
                                    Text("已用 \(Formatters.bytes(usage.used)) / \(Formatters.bytes(usage.total))")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if let exp = usage.expireTimestamp, exp > 0 {
                                        Text("到期 \(Formatters.shortDate(exp))")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }

                        HStack {
                            Text("更新于 \(Formatters.shortTime(sub.lastUpdated))")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("更新") {
                                Task { await appState.refreshSubscription(sub) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(appState.isImporting)

                            Button(role: .destructive) {
                                Task { await appState.deleteSubscription(sub) }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .surgeCard(padding: 14)
                }
            }
        }
    }

    private var nodesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("全部节点 (\(filteredNodes.count))")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                TextField("搜索节点名称 / 服务器 / 协议", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)

                Button {
                    Task { await appState.testAllLatencies() }
                } label: {
                    Label(appState.isTestingAll ? "测速中..." : "全部测速", systemImage: "speedometer")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!appState.isRunning || appState.isTestingAll || appState.state.nodes.isEmpty)
            }

            if filteredNodes.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "tray")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text(appState.state.nodes.isEmpty ? "还没有导入任何节点" : "没有匹配的节点")
                        .font(.system(size: 14, weight: .medium))
                    if appState.state.nodes.isEmpty {
                        Button("立即导入订阅或节点链接") {
                            showImportSheet = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
                .surgeCard()
            } else {
                VStack(spacing: 8) {
                    ForEach(filteredNodes) { node in
                        nodeRow(node)
                    }
                }
            }
        }
    }

    private func nodeRow(_ node: ProxyNode) -> some View {
        let isSelected = appState.state.selectedProxyTag == node.name
        return HStack(spacing: 12) {
            Circle()
                .fill(isSelected ? SurgeTheme.activeGreen : Color.secondary.opacity(0.25))
                .frame(width: 8, height: 8)

            ProtocolBadge(protocolType: node.protocolType)

            VStack(alignment: .leading, spacing: 2) {
                Text(node.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text("\(node.server):\(node.port)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            LatencyBadge(
                latencyMs: appState.latencies[node.id],
                isTesting: appState.testingNodeIDs.contains(node.id)
            )

            Button {
                Task { await appState.testLatency(for: node) }
            } label: {
                Image(systemName: "bolt")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("测速")
            .disabled(!appState.isRunning)

            Button(isSelected ? "当前使用" : "选用") {
                Task { await appState.selectNode(node.name, forGroup: "Proxy") }
            }
            .buttonStyle(.borderedProminent)
            .tint(isSelected ? SurgeTheme.activeGreen : SurgeTheme.accentBlue)
            .controlSize(.small)

            Button(role: .destructive) {
                Task { await appState.deleteNode(node) }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .surgeCard(padding: 12)
    }
}

struct ImportSheetView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var inputText = ""
    @State private var customName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("小白无脑导入节点 / 订阅", systemImage: "plus.circle.fill")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button("关闭") { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }

            Text("直接粘贴任意机场订阅链接（http/https），或单条/多条分享链接（vless://、hysteria2://、vmess://、trojan://、ss://、tuic://），或整份 Clash YAML / sing-box JSON。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            TextField("订阅备注名称（可选，如：我的主力机场）", text: $customName)
                .textFieldStyle(.roundedBorder)

            TextEditor(text: $inputText)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 190)
                .padding(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                )

            HStack {
                Button {
                    if let clip = NSPasteboard.general.string(forType: .string) {
                        inputText = clip
                    }
                } label: {
                    Label("从剪贴板填充", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("取消") { dismiss() }
                    .buttonStyle(.bordered)

                Button {
                    Task {
                        let count = await appState.importFromText(inputText, customName: customName)
                        if count > 0 {
                            dismiss()
                        }
                    }
                } label: {
                    if appState.isImporting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("识别并导入")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(appState.isImporting || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 540)
    }
}
