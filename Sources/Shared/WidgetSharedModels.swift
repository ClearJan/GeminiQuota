import Foundation
import SwiftUI
import Darwin

// MARK: - Shared Snapshot Schema (Main App -> WidgetKit Extension)

struct WidgetAccountItem: Codable, Identifiable, Equatable {
    var id: UUID
    var alias: String
    var email: String
    var tag: String
    var tierLabel: String?
    var isCurrentActive: Bool
    var fiveHourRemainingPct: Int?
    var fiveHourResetsAt: Date?
    var weeklyRemainingPct: Int?
    var weeklyResetsAt: Date?
    var updatedAt: Date?

    var recommendationScore: Double {
        Double(fiveHourRemainingPct ?? 0) * 0.65 + Double(weeklyRemainingPct ?? 0) * 0.35
    }
}

struct WidgetSnapshotPayload: Codable, Equatable {
    var accounts: [WidgetAccountItem]
    var macBatteryPct: Int
    var macIsCharging: Bool
    var updatedAt: Date

    var activeAccount: WidgetAccountItem? {
        accounts.first(where: { $0.isCurrentActive }) ?? accounts.first
    }

    var bestBackupAccount: WidgetAccountItem? {
        let activeID = activeAccount?.id
        return accounts
            .filter { $0.id != activeID }
            .max { $0.recommendationScore < $1.recommendationScore }
    }
}

enum WidgetSnapshotStore {
    static let appSupportSubdir = "Library/Application Support/GeminiQuota"
    static let snapshotFileName = "widget_snapshot.json"

    /// Resolves the real user home directory even when called from inside a sandboxed WidgetKit extension.
    static func realUserHomeDirectory() -> URL {
        if let pw = getpwuid(getuid()), let dirPtr = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dirPtr), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static func snapshotFileURL() -> URL {
        realUserHomeDirectory()
            .appendingPathComponent(appSupportSubdir, isDirectory: true)
            .appendingPathComponent(snapshotFileName)
    }

    static func write(_ payload: WidgetSnapshotPayload) {
        let url = snapshotFileURL()
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(payload) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func read() -> WidgetSnapshotPayload? {
        let url = snapshotFileURL()
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WidgetSnapshotPayload.self, from: data)
    }
}

// MARK: - Shared Visual Components

struct GeminiSparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let cx = rect.midX
        let cy = rect.midY
        let inner = min(w, h) * 0.14

        var path = Path()
        path.move(to: CGPoint(x: cx, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: cy), control: CGPoint(x: cx + inner, y: cy - inner))
        path.addQuadCurve(to: CGPoint(x: cx, y: rect.maxY), control: CGPoint(x: cx + inner, y: cy + inner))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: cy), control: CGPoint(x: cx - inner, y: cy + inner))
        path.addQuadCurve(to: CGPoint(x: cx, y: rect.minY), control: CGPoint(x: cx - inner, y: cy - inner))
        path.closeSubpath()
        return path
    }
}

enum QuotaColor {
    static let geminiBlue = Color(red: 0.294, green: 0.545, blue: 0.961)   // #4B8BF5
    static let macGreen = Color(red: 0.133, green: 0.773, blue: 0.369)     // #22C55E
    static let warningAmber = Color(red: 0.961, green: 0.620, blue: 0.043) // #F59E0B
    static let criticalRed = Color(red: 0.937, green: 0.267, blue: 0.267)  // #EF4444

    static func forPercentage(_ pct: Int?) -> Color {
        guard let pct else { return Color.white.opacity(0.28) }
        if pct >= 40 { return geminiBlue }
        if pct >= 15 { return warningAmber }
        return criticalRed
    }
}

struct QuotaRingView: View {
    let percentage: Int?
    let color: Color
    var size: CGFloat = 64
    var lineWidth: CGFloat = 7
    var isMacIcon: Bool = false
    var isCharging: Bool = false

    private var progress: CGFloat {
        guard let percentage else { return 0 }
        return CGFloat(max(0, min(100, percentage))) / 100.0
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.14), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))

            if isMacIcon {
                Image(systemName: isCharging ? "laptopcomputer.and.arrow.down" : "laptopcomputer")
                    .font(.system(size: size * 0.30, weight: .medium))
                    .foregroundStyle(.white)
            } else {
                GeminiSparkleShape()
                    .fill(Color.white)
                    .frame(width: size * 0.32, height: size * 0.32)
            }
        }
        .frame(width: size, height: size)
    }
}

enum SharedCountdownFormatter {
    static func format(until targetDate: Date?, isWeekly: Bool, now: Date = Date()) -> String {
        guard let targetDate else { return "等待同步" }
        let remaining = Int(targetDate.timeIntervalSince(now))
        if remaining <= 0 { return "即将刷新" }

        let days = remaining / 86400
        let hours = (remaining % 86400) / 3600
        let minutes = (remaining % 3600) / 60
        let seconds = remaining % 60

        if isWeekly || days > 0 {
            return "\(days)天\(hours)时后"
        }
        if hours > 0 {
            return "\(hours)时\(minutes)分后"
        }
        return String(format: "%d分%02d秒后", minutes, seconds)
    }
}
