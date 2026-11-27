import AppKit
import SingerCore
import SwiftUI

enum SurgeTheme {
    static let accentBlue = Color(red: 0.14, green: 0.52, blue: 0.98)
    static let accentCyan = Color(red: 0.16, green: 0.78, blue: 0.88)
    static let activeGreen = Color(red: 0.18, green: 0.80, blue: 0.44)
    static let warnAmber = Color(red: 0.96, green: 0.65, blue: 0.14)
    static let dangerRed = Color(red: 0.94, green: 0.27, blue: 0.27)
    static let aiPurple = Color(red: 0.58, green: 0.36, blue: 0.96)

    static let cardCornerRadius: CGFloat = 14
    static let subtleBorder = Color.primary.opacity(0.08)
}

struct SurgeCardModifier: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: SurgeTheme.cardCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: SurgeTheme.cardCornerRadius, style: .continuous)
                    .strokeBorder(SurgeTheme.subtleBorder, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 10, x: 0, y: 4)
    }
}

extension View {
    func surgeCard(padding: CGFloat = 16) -> some View {
        modifier(SurgeCardModifier(padding: padding))
    }
}

struct ProtocolBadge: View {
    let protocolType: ProxyProtocol

    var color: Color {
        switch protocolType {
        case .vless: return SurgeTheme.accentBlue
        case .hysteria2: return SurgeTheme.aiPurple
        case .trojan: return SurgeTheme.warnAmber
        case .vmess: return SurgeTheme.accentCyan
        case .shadowsocks: return Color.teal
        case .tuic: return Color.indigo
        case .socks, .http: return Color.secondary
        }
    }

    var body: some View {
        Text(protocolType.displayName)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }
}

struct LatencyBadge: View {
    let latencyMs: Int?
    let isTesting: Bool

    var body: some View {
        if isTesting {
            ProgressView()
                .controlSize(.small)
                .frame(width: 46, height: 20)
        } else if let ms = latencyMs {
            if ms < 0 {
                Text("超时")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SurgeTheme.dangerRed)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(SurgeTheme.dangerRed.opacity(0.14), in: Capsule())
            } else {
                let color: Color = ms < 150 ? SurgeTheme.activeGreen : (ms < 320 ? SurgeTheme.warnAmber : SurgeTheme.dangerRed)
                Text("\(ms) ms")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(color.opacity(0.14), in: Capsule())
            }
        } else {
            Text("未测速")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.10), in: Capsule())
        }
    }
}

enum Formatters {
    static func speed(_ bytesPerSec: Int64) -> String {
        let val = Double(max(0, bytesPerSec))
        if val < 1024 {
            return String(format: "%.0f B/s", val)
        } else if val < 1024 * 1024 {
            return String(format: "%.1f KB/s", val / 1024)
        } else if val < 1024 * 1024 * 1024 {
            return String(format: "%.2f MB/s", val / (1024 * 1024))
        } else {
            return String(format: "%.2f GB/s", val / (1024 * 1024 * 1024))
        }
    }

    static func compactSpeed(_ bytesPerSec: Int64) -> String {
        let val = Double(max(0, bytesPerSec))
        if val < 1024 {
            return "0K"
        } else if val < 1024 * 1024 {
            return String(format: "%.0fK", val / 1024)
        } else {
            return String(format: "%.1fM", val / (1024 * 1024))
        }
    }

    static func bytes(_ totalBytes: Int64) -> String {
        let val = Double(max(0, totalBytes))
        if val < 1024 {
            return "\(Int(val)) B"
        } else if val < 1024 * 1024 {
            return String(format: "%.1f KB", val / 1024)
        } else if val < 1024 * 1024 * 1024 {
            return String(format: "%.1f MB", val / (1024 * 1024))
        } else {
            return String(format: "%.2f GB", val / (1024 * 1024 * 1024))
        }
    }

    static func uptime(since date: Date?, now: Date) -> String {
        guard let date else { return "00:00:00" }
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    static func shortTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        return fmt.string(from: date)
    }

    static func shortDate(_ timestamp: TimeInterval) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: Date(timeIntervalSince1970: timestamp))
    }

    static func duration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, sec)
        }
        return String(format: "%d:%02d", m, sec)
    }

    static func fullDateTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return fmt.string(from: date)
    }
}
