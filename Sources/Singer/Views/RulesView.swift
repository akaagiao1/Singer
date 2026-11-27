import SingerCore
import SwiftUI

struct RulesView: View {
    @EnvironmentObject private var appState: AppState
    @State private var newRuleType: CustomRuleType = .domainSuffix
    @State private var newRuleValue = ""
    @State private var newRuleAction: CustomRuleAction = .proxy

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("智能分流规则")
                        .font(.system(size: 20, weight: .bold))
                    Text("导入节点后已为你自动生成开箱即用的分流方案，修改开关后会自动热重启生效")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 14)], spacing: 14) {
                    ruleToggleCard(
                        title: "国内直连 + 国外自动代理",
                        description: "使用官方 geosite-cn / geoip-cn 规则库，访问微信、淘宝、B站等国内服务不走代理，海外流量自动走代理。",
                        icon: "globe.asia.australia.fill",
                        color: SurgeTheme.accentBlue,
                        isOn: Binding(
                            get: { appState.state.settings.routingToggles.cnDirect },
                            set: { val in
                                appState.state.settings.routingToggles.cnDirect = val
                                Task { await appState.restartIfRunning() }
                            }
                        )
                    )

                    ruleToggleCard(
                        title: "AI 工具专属分组",
                        description: "自动识别 ChatGPT (OpenAI)、Claude、Gemini、Perplexity、Grok、Cursor、Copilot 等域名并路由至专属 AI 策略组。",
                        icon: "sparkles",
                        color: SurgeTheme.aiPurple,
                        isOn: Binding(
                            get: { appState.state.settings.routingToggles.aiGroup },
                            set: { val in
                                appState.state.settings.routingToggles.aiGroup = val
                                Task { await appState.restartIfRunning() }
                            }
                        )
                    )

                    ruleToggleCard(
                        title: "苹果服务 & 局域网强制直连",
                        description: "自动放行内网 IP、.local、AirDrop 隔空投送、iCloud、App Store 与局域网打印机，防止苹果生态抽风。",
                        icon: "apple.logo",
                        color: SurgeTheme.activeGreen,
                        isOn: Binding(
                            get: { appState.state.settings.routingToggles.appleAndLanDirect },
                            set: { val in
                                appState.state.settings.routingToggles.appleAndLanDirect = val
                                Task { await appState.restartIfRunning() }
                            }
                        )
                    )

                    ruleToggleCard(
                        title: "基础广告与隐私追踪拦截",
                        description: "启用 sing-box 官方广告规则集，在网络层直接拦截常见广告与隐私追踪域名。",
                        icon: "hand.raised.fill",
                        color: SurgeTheme.warnAmber,
                        isOn: Binding(
                            get: { appState.state.settings.routingToggles.adBlock },
                            set: { val in
                                appState.state.settings.routingToggles.adBlock = val
                                Task { await appState.restartIfRunning() }
                            }
                        )
                    )
                }

                customRulesSection
            }
            .padding(24)
        }
    }

    private func ruleToggleCard(
        title: String,
        description: String,
        icon: String,
        color: Color,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(color.opacity(0.15))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(color)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Toggle("", isOn: isOn)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                Text(description)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .surgeCard(padding: 16)
    }

    private var customRulesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("自定义补充规则（优先于内置规则执行）")
                .font(.system(size: 15, weight: .bold))

            HStack(spacing: 10) {
                Picker("", selection: $newRuleType) {
                    ForEach(CustomRuleType.allCases, id: \.self) { t in
                        Text(t.title).tag(t)
                    }
                }
                .labelsHidden()
                .frame(width: 140)

                TextField("例如：example.com 或 192.168.50.0/24", text: $newRuleValue)
                    .textFieldStyle(.roundedBorder)

                Picker("", selection: $newRuleAction) {
                    ForEach(CustomRuleAction.allCases, id: \.self) { a in
                        Text(a.title).tag(a)
                    }
                }
                .labelsHidden()
                .frame(width: 150)

                Button("添加规则") {
                    let value = newRuleValue
                    newRuleValue = ""
                    Task {
                        await appState.addCustomRule(type: newRuleType, value: value, action: newRuleAction)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(newRuleValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .surgeCard(padding: 12)

            if appState.state.customRules.isEmpty {
                Text("暂无自定义规则，普通用户保持上面的默认 4 项开关即可满足 99% 的日常使用。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 8) {
                    ForEach(appState.state.customRules) { rule in
                        HStack {
                            Text(rule.type.title)
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.primary.opacity(0.08), in: Capsule())

                            Text(rule.value)
                                .font(.system(size: 13, design: .monospaced))

                            Spacer()

                            Text(rule.action.title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(SurgeTheme.accentBlue)

                            Button(role: .destructive) {
                                Task { await appState.deleteCustomRule(rule) }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .surgeCard(padding: 10)
                    }
                }
            }
        }
    }
}
