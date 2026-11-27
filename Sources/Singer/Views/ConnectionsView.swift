import SingerCore
import SwiftUI

struct ConnectionsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var searchText = ""

    private var filteredConnections: [ClashConnection] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return appState.connections }
        return appState.connections.filter {
            $0.displayDestination.lowercased().contains(q)
                || $0.displayProcess.lowercased().contains(q)
                || $0.displayChain.lowercased().contains(q)
                || $0.rule.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("实时连接监控")
                        .font(.system(size: 20, weight: .bold))
                    Text("活跃连接 \(appState.connections.count) 个 · 累计下行 \(Formatters.bytes(appState.totalDownload)) · 累计上行 \(Formatters.bytes(appState.totalUpload))")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TextField("过滤进程 / 域名 / 规则", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)

                Button(role: .destructive) {
                    Task { await appState.clashAPI.closeAllConnections() }
                } label: {
                    Label("断开全部", systemImage: "xmark.circle")
                }
                .buttonStyle(.bordered)
                .disabled(!appState.isRunning || appState.connections.isEmpty)
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)

            if !appState.isRunning {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "network.slash")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text("代理未开启，开启后可实时查看每个软件的请求链路")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else if filteredConnections.isEmpty {
                Spacer()
                Text("当前暂无匹配的活跃连接")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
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
        }
    }

    private func connectionRow(_ conn: ClashConnection) -> some View {
        HStack(spacing: 12) {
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
                    Label(conn.displayProcess, systemImage: "app")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text("策略链：\(conn.displayChain.isEmpty ? "DIRECT" : conn.displayChain)")
                        .font(.system(size: 11))
                        .foregroundStyle(SurgeTheme.accentBlue)
                        .lineLimit(1)
                    if !conn.rule.isEmpty {
                        Text("· 规则 \(conn.rule)")
                            .font(.system(size: 11))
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
}
