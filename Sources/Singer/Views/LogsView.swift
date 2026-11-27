import AppKit
import SingerCore
import SwiftUI

struct LogsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var levelFilter = "all"
    @State private var searchText = ""

    private var filteredLogs: [CoreLogEntry] {
        appState.logs.filter { entry in
            let levelMatch = (levelFilter == "all") || (entry.level == levelFilter)
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let textMatch = q.isEmpty || entry.message.lowercased().contains(q)
            return levelMatch && textMatch
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("内核运行日志")
                    .font(.system(size: 20, weight: .bold))
                Spacer()

                Picker("", selection: $levelFilter) {
                    Text("全部").tag("all")
                    Text("Info").tag("info")
                    Text("Warning").tag("warning")
                    Text("Error").tag("error")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)

                TextField("筛选关键词", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)

                Button {
                    let all = filteredLogs.map { "[\(Formatters.shortTime($0.timestamp))] [\($0.level.uppercased())] \($0.message)" }.joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(all, forType: .string)
                    appState.showToast("已复制日志到剪贴板")
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)

                Button("清空") {
                    appState.logs.removeAll()
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(filteredLogs) { entry in
                            HStack(alignment: .top, spacing: 8) {
                                Text(Formatters.shortTime(entry.timestamp))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(entry.level.uppercased())
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(colorForLevel(entry.level))
                                    .frame(width: 54, alignment: .leading)
                                Text(entry.message)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                            .id(entry.id)
                        }
                    }
                    .padding(14)
                }
                .background(Color.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(SurgeTheme.subtleBorder, lineWidth: 1)
                )
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .onChange(of: appState.logs.count) {
                    if let last = filteredLogs.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
    }

    private func colorForLevel(_ level: String) -> Color {
        switch level {
        case "error", "fatal": return SurgeTheme.dangerRed
        case "warning", "warn": return SurgeTheme.warnAmber
        default: return SurgeTheme.accentBlue
        }
    }
}
