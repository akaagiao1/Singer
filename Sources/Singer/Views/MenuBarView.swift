import AppKit
import SingerCore
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Top Master Toggle
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Singer")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    Text(appState.statusText)
                        .font(.system(size: 11))
                        .foregroundStyle(appState.isRunning ? SurgeTheme.activeGreen : .secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { appState.isRunning },
                    set: { _ in Task { await appState.toggleConnection() } }
                ))
                .toggleStyle(.switch)
                .controlSize(.large)
                .labelsHidden()
                .disabled(appState.isBusy)
            }

            // Live Speed Pills
            if appState.isRunning {
                HStack(spacing: 10) {
                    speedChip(icon: "arrow.down", title: "下行", value: Formatters.speed(appState.currentDownBps), color: SurgeTheme.accentBlue)
                    speedChip(icon: "arrow.up", title: "上行", value: Formatters.speed(appState.currentUpBps), color: SurgeTheme.activeGreen)
                }
            }

            // Quick Mode Picker
            Picker("运行模式", selection: Binding(
                get: { appState.state.settings.proxyMode },
                set: { newMode in Task { await appState.setProxyMode(newMode) } }
            )) {
                ForEach(ProxyMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            // System Proxy & TUN Quick Switches
            HStack(spacing: 8) {
                quickFeatureButton(
                    title: "HTTP 代理",
                    icon: "globe",
                    active: appState.state.settings.systemProxyEnabled
                ) {
                    appState.setSystemProxyEnabled(!appState.state.settings.systemProxyEnabled)
                }

                quickFeatureButton(
                    title: "透明代理 (TUN)",
                    icon: "shield.lefthalf.filled",
                    active: appState.state.settings.tunEnabled
                ) {
                    Task { await appState.setTunEnabled(!appState.state.settings.tunEnabled) }
                }
            }

            Divider()

            // Proxy & AI Selectors
            VStack(spacing: 8) {
                HStack {
                    Label("默认代理", systemImage: "paperplane.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { appState.state.selectedProxyTag },
                        set: { tag in Task { await appState.selectNode(tag, forGroup: "Proxy") } }
                    )) {
                        Text("Auto (自动测速)").tag("Auto")
                        ForEach(appState.state.nodes) { node in
                            Text(node.name).tag(node.name)
                        }
                        Text("DIRECT (直连)").tag("DIRECT")
                    }
                    .labelsHidden()
                    .frame(width: 175)
                }

                if appState.state.settings.routingToggles.aiGroup {
                    HStack {
                        Label("AI 专线", systemImage: "sparkles")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(SurgeTheme.aiPurple)
                        Spacer()
                        Picker("", selection: Binding(
                            get: { appState.state.selectedAITag },
                            set: { tag in Task { await appState.selectNode(tag, forGroup: "AI") } }
                        )) {
                            Text("跟随 Proxy").tag("Proxy")
                            Text("Auto (自动测速)").tag("Auto")
                            ForEach(appState.state.nodes) { node in
                                Text(node.name).tag(node.name)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 175)
                    }
                }
            }

            Divider()

            // Footer Actions
            HStack(spacing: 8) {
                Button {
                    Task { await appState.importFromClipboard() }
                } label: {
                    Label("粘贴导入", systemImage: "doc.on.clipboard")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button("监控面板") {
                    openWindow(id: "inspector")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("打开主界面") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("退出") {
                    appState.cleanupOnTerminate()
                    NSApp.terminate(nil)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
    }

    private func speedChip(icon: String, title: String, value: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func quickFeatureButton(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .foregroundStyle(active ? .white : .primary)
            .background(
                active ? SurgeTheme.accentBlue : Color.primary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }
}
