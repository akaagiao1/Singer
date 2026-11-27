import AppKit
import SingerCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showConfigPreview = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("偏好设置")
                    .font(.system(size: 20, weight: .bold))

                coreSection
                tunHelperSection
                networkSection
                advancedSection
            }
            .padding(24)
        }
        .sheet(isPresented: $showConfigPreview) {
            ConfigPreviewSheet(jsonText: appState.configPreviewText())
        }
    }

    private var coreSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("sing-box 内核状态", systemImage: "cpu")
                .font(.system(size: 14, weight: .semibold))

            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(appState.coreVersion ?? "尚未安装 sing-box 内核")
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(appState.coreVersion != nil ? SurgeTheme.activeGreen : SurgeTheme.dangerRed)
                    if let url = appState.coreManager.locateSingBoxBinary() {
                        Text("路径：\(url.path)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("点击右侧按钮自动从 GitHub 下载最新版 macOS 内核")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    Task { await appState.downloadCoreInApp() }
                } label: {
                    if appState.isDownloadingCore {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(appState.coreDownloadStatus)
                        }
                    } else {
                        Label(appState.coreVersion == nil ? "一键下载内核" : "更新内核", systemImage: "arrow.down.circle")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(appState.isDownloadingCore)
            }
        }
        .surgeCard()
    }

    private var tunHelperSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("透明代理 (TUN) 权限授权", systemImage: "lock.shield")
                .font(.system(size: 14, weight: .semibold))

            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(appState.tunHelperInstalled ? "已安装后台授权助手 (免密无感切换)" : "尚未授权（首次开启 TUN 模式时会弹窗输入一次开机密码）")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(appState.tunHelperInstalled ? SurgeTheme.activeGreen : .secondary)
                    Text("仅用于以 root 权限创建 utun 虚拟网卡，只授权给 \(CoreManager.helperCtlPath)。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()

                if appState.tunHelperInstalled {
                    Button(role: .destructive) {
                        appState.uninstallTUNHelper()
                    } label: {
                        Text("卸载授权")
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button("立即授权") {
                        appState.installTUNHelperExplicitly()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .surgeCard()
    }

    private var networkSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("端口与网络设置", systemImage: "network")
                .font(.system(size: 14, weight: .semibold))

            HStack {
                Text("混合代理端口 (HTTP + SOCKS5)")
                    .font(.system(size: 13))
                Spacer()
                TextField("7890", value: Binding(
                    get: { appState.state.settings.mixedPort },
                    set: {
                        appState.state.settings.mixedPort = $0
                        appState.saveState()
                    }
                ), format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 90)
            }

            Toggle("允许局域网设备连接（开启后可供手机 / Apple TV 手动填写代理）", isOn: Binding(
                get: { appState.state.settings.allowLAN },
                set: {
                    appState.state.settings.allowLAN = $0
                    Task { await appState.restartIfRunning() }
                }
            ))

            Toggle("识别每个连接所属软件进程（推荐开启，BT 下载等超大并发时可关闭省 CPU）", isOn: Binding(
                get: { appState.state.settings.findProcess },
                set: {
                    appState.state.settings.findProcess = $0
                    Task { await appState.restartIfRunning() }
                }
            ))

            HStack {
                Text("规则集下载源")
                    .font(.system(size: 13))
                Spacer()
                Picker("", selection: Binding(
                    get: { appState.state.settings.ruleSetMirror },
                    set: {
                        appState.state.settings.ruleSetMirror = $0
                        Task { await appState.restartIfRunning() }
                    }
                )) {
                    ForEach(RuleSetMirror.allCases, id: \.self) { m in
                        Text(m.title).tag(m)
                    }
                }
                .labelsHidden()
                .frame(width: 220)
            }

            HStack {
                Text("本地直连 DNS")
                    .font(.system(size: 13))
                Spacer()
                TextField("223.5.5.5", text: Binding(
                    get: { appState.state.settings.localDNS },
                    set: {
                        appState.state.settings.localDNS = $0
                        appState.saveState()
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(width: 180)
            }

            HStack {
                Text("远程加密 DNS (DoH)")
                    .font(.system(size: 13))
                Spacer()
                TextField("1.1.1.1", text: Binding(
                    get: { appState.state.settings.remoteDNS },
                    set: {
                        appState.state.settings.remoteDNS = $0
                        appState.saveState()
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(width: 180)
            }

            if appState.isRunning {
                Button("应用端口/DNS更改并重启内核") {
                    Task { await appState.restartIfRunning() }
                }
                .buttonStyle(.bordered)
            }
        }
        .surgeCard()
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("诊断与文件", systemImage: "doc.text.magnifyingglass")
                .font(.system(size: 14, weight: .semibold))

            HStack(spacing: 12) {
                Button {
                    showConfigPreview = true
                } label: {
                    Label("查看生成的 sing-box config.json", systemImage: "curlybraces")
                }
                .buttonStyle(.bordered)

                Button {
                    NSWorkspace.shared.open(appState.coreManager.appSupportDir)
                } label: {
                    Label("在 Finder 中打开配置目录", systemImage: "folder")
                }
                .buttonStyle(.bordered)
            }
        }
        .surgeCard()
    }
}

private struct ConfigPreviewSheet: View {
    let jsonText: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("当前生成的 sing-box 配置 (config.json)")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Button("复制 JSON") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(jsonText, forType: .string)
                }
                .buttonStyle(.bordered)
                Button("关闭") { dismiss() }
                    .buttonStyle(.borderedProminent)
            }

            ScrollView {
                Text(jsonText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(Color.black.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(20)
        .frame(width: 680, height: 520)
    }
}
