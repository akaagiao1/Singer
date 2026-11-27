import SingerCore
import SwiftUI

struct MainContentView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openWindow) private var openWindow
    @State private var showImportSheet = false

    var body: some View {
        NavigationSplitView {
            List(SidebarTab.allCases, selection: $appState.selectedTab) { tab in
                Label {
                    HStack {
                        Text(tab.rawValue)
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        if tab == .nodes && !appState.state.nodes.isEmpty {
                            Text("\(appState.state.nodes.count)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        } else if tab == .connections && !appState.connections.isEmpty {
                            Text("\(appState.connections.count)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(SurgeTheme.accentBlue)
                        }
                    }
                } icon: {
                    Image(systemName: tab.iconName)
                        .foregroundStyle(appState.selectedTab == tab ? SurgeTheme.accentBlue : .secondary)
                }
                .tag(tab)
                .padding(.vertical, 3)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 250)
            .safeAreaInset(edge: .bottom) {
                sidebarFooter
            }
        } detail: {
            ZStack(alignment: .top) {
                Color(nsColor: .windowBackgroundColor).ignoresSafeArea()

                Group {
                    switch appState.selectedTab {
                    case .dashboard:
                        DashboardView(showImportSheet: $showImportSheet)
                    case .nodes:
                        NodesView(showImportSheet: $showImportSheet)
                    case .rules:
                        RulesView()
                    case .connections:
                        ConnectionsView()
                    case .logs:
                        LogsView()
                    case .settings:
                        SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let err = appState.errorMessage {
                    errorBanner(err)
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                } else if let toast = appState.toastMessage {
                    toastBanner(toast)
                        .padding(.top, 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: appState.errorMessage)
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: appState.toastMessage)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    openWindow(id: "inspector")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Label("独立监控面板", systemImage: "macwindow.on.rectangle")
                }
                .help("打开 Surge 风格独立进程与请求监控面板")

                Button {
                    showImportSheet = true
                } label: {
                    Label("快速导入节点", systemImage: "plus.circle.fill")
                }
                .help("导入机场订阅或粘贴节点链接")

                Button {
                    Task { await appState.toggleConnection() }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(appState.isRunning ? SurgeTheme.activeGreen : Color.secondary.opacity(0.5))
                            .frame(width: 8, height: 8)
                        Text(appState.isRunning ? "运行中" : "已停止")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.quaternary.opacity(0.6), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $showImportSheet) {
            ImportSheetView()
                .environmentObject(appState)
        }
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack(spacing: 8) {
                Circle()
                    .fill(appState.isRunning ? SurgeTheme.activeGreen : Color.gray.opacity(0.45))
                    .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                    Text(appState.isRunning ? "sing-box 运行中" : "内核待命")
                        .font(.system(size: 11, weight: .semibold))
                    Text(appState.state.settings.tunEnabled ? "模式：透明代理 (TUN)" : "模式：HTTP 系统代理")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(.ultraThinMaterial)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(SurgeTheme.dangerRed)
            Text(message)
                .font(.system(size: 12.5))
                .lineLimit(3)
            Spacer()
            Button {
                appState.errorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(SurgeTheme.dangerRed.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }

    private func toastBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(SurgeTheme.activeGreen)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(SurgeTheme.subtleBorder, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}
