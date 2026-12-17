import WidgetKit
import SwiftUI

struct GeminiQuotaEntry: TimelineEntry {
    let date: Date
    let payload: WidgetSnapshotPayload?
}

struct GeminiQuotaProvider: TimelineProvider {
    func placeholder(in context: Context) -> GeminiQuotaEntry {
        GeminiQuotaEntry(date: Date(), payload: Self.samplePlaceholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (GeminiQuotaEntry) -> Void) {
        let data = WidgetSnapshotStore.read() ?? (context.isPreview ? Self.samplePlaceholder : nil)
        completion(GeminiQuotaEntry(date: Date(), payload: data))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GeminiQuotaEntry>) -> Void) {
        let now = Date()
        let payload = WidgetSnapshotStore.read()
        // Provide entries every 5 minutes for the next 30 minutes so countdown labels stay fresh
        var entries: [GeminiQuotaEntry] = []
        for step in 0..<6 {
            let entryDate = now.addingTimeInterval(Double(step) * 300)
            entries.append(GeminiQuotaEntry(date: entryDate, payload: payload))
        }
        let nextRefresh = now.addingTimeInterval(15 * 60)
        completion(Timeline(entries: entries, policy: .after(nextRefresh)))
    }

    private static var samplePlaceholder: WidgetSnapshotPayload {
        let now = Date()
        return WidgetSnapshotPayload(
            accounts: [
                WidgetAccountItem(
                    id: UUID(),
                    alias: "主力号",
                    email: "primary@example.com",
                    tag: "主力组",
                    tierLabel: "AI Pro",
                    isCurrentActive: true,
                    fiveHourRemainingPct: 100,
                    fiveHourResetsAt: now.addingTimeInterval(4 * 3600 + 53 * 60),
                    weeklyRemainingPct: 72,
                    weeklyResetsAt: now.addingTimeInterval(2 * 86400 + 21 * 3600),
                    updatedAt: now
                ),
                WidgetAccountItem(
                    id: UUID(),
                    alias: "备用号",
                    email: "backup@example.com",
                    tag: "备用组",
                    tierLabel: "AI Pro",
                    isCurrentActive: false,
                    fiveHourRemainingPct: 96,
                    fiveHourResetsAt: now.addingTimeInterval(4 * 3600 + 18 * 60),
                    weeklyRemainingPct: 88,
                    weeklyResetsAt: now.addingTimeInterval(5 * 86400 + 10 * 3600),
                    updatedAt: now
                )
            ],
            macBatteryPct: 82,
            macIsCharging: false,
            updatedAt: now
        )
    }
}

// MARK: - Responsive Widget Views (Small / Medium / Large)

struct GeminiQuotaWidgetEntryView: View {
    let entry: GeminiQuotaEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let payload = entry.payload, !payload.accounts.isEmpty {
                switch family {
                case .systemSmall:
                    smallLayout(payload: payload)
                case .systemMedium:
                    mediumLayout(payload: payload)
                case .systemLarge:
                    largeLayout(payload: payload)
                default:
                    mediumLayout(payload: payload)
                }
            } else {
                emptyLayout
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.12, green: 0.13, blue: 0.16),
                        Color(red: 0.08, green: 0.09, blue: 0.11)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [QuotaColor.geminiBlue.opacity(0.12), Color.clear],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: 220
                )
            }
        }
        .widgetURL(URL(string: "geminiquota://dashboard"))
    }

    // MARK: - Empty State

    private var emptyLayout: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(QuotaColor.geminiBlue.opacity(0.18))
                    .frame(width: 40, height: 40)
                GeminiSparkleShape()
                    .fill(QuotaColor.geminiBlue)
                    .frame(width: 20, height: 20)
            }
            Text("GeminiQuota")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            Text("打开主软件添加账号后自动同步")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.58))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - SMALL (2x2): Active Account Focus (Dual Rings)

    private func smallLayout(payload: WidgetSnapshotPayload) -> some View {
        let active = payload.activeAccount ?? payload.accounts[0]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                Circle()
                    .fill(QuotaColor.geminiBlue)
                    .frame(width: 6, height: 6)
                Text(active.alias)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                Text("\(payload.accounts.count)号")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }

            Spacer(minLength: 0)

            HStack(spacing: 12) {
                compactRingColumn(
                    pct: active.fiveHourRemainingPct,
                    label: "5h",
                    countdown: SharedCountdownFormatter.format(until: active.fiveHourResetsAt, isWeekly: false, now: entry.date),
                    ringSize: 54,
                    lineWidth: 6
                )
                compactRingColumn(
                    pct: active.weeklyRemainingPct,
                    label: "周",
                    countdown: SharedCountdownFormatter.format(until: active.weeklyResetsAt, isWeekly: true, now: entry.date),
                    ringSize: 54,
                    lineWidth: 6
                )
            }
            .frame(maxWidth: .infinity)

            Spacer(minLength: 0)
        }
        .padding(2)
    }

    // MARK: - MEDIUM (4x2): Apple Batteries Style Horizontal 4 Rings

    private func mediumLayout(payload: WidgetSnapshotPayload) -> some View {
        let active = payload.activeAccount ?? payload.accounts[0]
        let backup = payload.bestBackupAccount

        return VStack(spacing: 8) {
            HStack {
                HStack(spacing: 5) {
                    Circle().fill(QuotaColor.macGreen).frame(width: 5.5, height: 5.5)
                    Text("GeminiQuota · \(payload.accounts.count) 个账号")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.58))
                }
                Spacer()
                if let backup {
                    Text("备用推荐：\(backup.alias)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color(red: 0.60, green: 0.79, blue: 1.0))
                        .lineLimit(1)
                }
            }

            HStack(alignment: .top, spacing: 10) {
                if let backup {
                    // Active Account (2 rings)
                    mediumRingColumn(
                        pct: active.fiveHourRemainingPct,
                        title: "\(active.alias) 5h",
                        countdown: SharedCountdownFormatter.format(until: active.fiveHourResetsAt, isWeekly: false, now: entry.date)
                    )
                    mediumRingColumn(
                        pct: active.weeklyRemainingPct,
                        title: "\(active.alias) 周",
                        countdown: SharedCountdownFormatter.format(until: active.weeklyResetsAt, isWeekly: true, now: entry.date)
                    )

                    Rectangle()
                        .fill(Color.white.opacity(0.11))
                        .frame(width: 1, height: 92)
                        .padding(.top, 4)

                    // Best Backup Account (2 rings)
                    mediumRingColumn(
                        pct: backup.fiveHourRemainingPct,
                        title: "\(backup.alias) 5h",
                        countdown: SharedCountdownFormatter.format(until: backup.fiveHourResetsAt, isWeekly: false, now: entry.date)
                    )
                    mediumRingColumn(
                        pct: backup.weeklyRemainingPct,
                        title: "\(backup.alias) 周",
                        countdown: SharedCountdownFormatter.format(until: backup.weeklyResetsAt, isWeekly: true, now: entry.date)
                    )
                } else {
                    // Single account: Mac Battery + Active Account (3 rings)
                    VStack(spacing: 4) {
                        QuotaRingView(
                            percentage: payload.macBatteryPct,
                            color: QuotaColor.macGreen,
                            size: 56,
                            lineWidth: 6.5,
                            isMacIcon: true,
                            isCharging: payload.macIsCharging
                        )
                        Text("\(payload.macBatteryPct)%")
                            .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                        Text("Mac")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                        Text(payload.macIsCharging ? "充电中" : "电池")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.42))
                    }
                    .frame(maxWidth: .infinity)

                    Rectangle()
                        .fill(Color.white.opacity(0.11))
                        .frame(width: 1, height: 92)
                        .padding(.top, 4)

                    mediumRingColumn(
                        pct: active.fiveHourRemainingPct,
                        title: "\(active.alias) 5h",
                        countdown: SharedCountdownFormatter.format(until: active.fiveHourResetsAt, isWeekly: false, now: entry.date)
                    )
                    mediumRingColumn(
                        pct: active.weeklyRemainingPct,
                        title: "\(active.alias) 周",
                        countdown: SharedCountdownFormatter.format(until: active.weeklyResetsAt, isWeekly: true, now: entry.date)
                    )
                }
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - LARGE (4x4): Top Hero Rings + Multi-Account List

    private func largeLayout(payload: WidgetSnapshotPayload) -> some View {
        let active = payload.activeAccount ?? payload.accounts[0]
        let backup = payload.bestBackupAccount
        let highlightedIDs = Set([active.id, backup?.id].compactMap { $0 })
        let remainingAccounts = payload.accounts.filter { !highlightedIDs.contains($0.id) }

        return VStack(alignment: .leading, spacing: 12) {
            // Top Hero Section (same clean 4-ring header)
            mediumLayout(payload: payload)

            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: 1)

            // Bottom Multi-Account Overview List
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("其他账号池")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    Text("5h / 周")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                }

                if remainingAccounts.isEmpty {
                    Text("已展示全部账号，可在主窗口继续添加更多账号")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    ForEach(remainingAccounts.prefix(6)) { acc in
                        largeAccountRow(acc)
                    }
                    if remainingAccounts.count > 6 {
                        Text("还有 \(remainingAccounts.count - 6) 个账号，点击打开全景面板查看")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.42))
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 2)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Helper Subviews

    private func compactRingColumn(pct: Int?, label: String, countdown: String, ringSize: CGFloat, lineWidth: CGFloat) -> some View {
        VStack(spacing: 4) {
            QuotaRingView(
                percentage: pct,
                color: QuotaColor.forPercentage(pct),
                size: ringSize,
                lineWidth: lineWidth
            )
            Text(pct.map { "\($0)%" } ?? "--")
                .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
            Text(countdown)
                .font(.system(size: 9).monospacedDigit())
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func mediumRingColumn(pct: Int?, title: String, countdown: String) -> some View {
        VStack(spacing: 4) {
            QuotaRingView(
                percentage: pct,
                color: QuotaColor.forPercentage(pct),
                size: 56,
                lineWidth: 6.5
            )
            Text(pct.map { "\($0)%" } ?? "--")
                .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.82))
                .lineLimit(1)
            Text(countdown)
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundStyle(.white.opacity(0.46))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func largeAccountRow(_ acc: WidgetAccountItem) -> some View {
        let p5 = acc.fiveHourRemainingPct
        let pw = acc.weeklyRemainingPct

        return HStack(spacing: 8) {
            Text(acc.alias)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(1)
                .frame(width: 82, alignment: .leading)

            // 5h bar
            miniBar(pct: p5)
            // weekly bar
            miniBar(pct: pw)

            HStack(spacing: 3) {
                Text(p5.map { "\($0)%" } ?? "--")
                    .foregroundStyle(QuotaColor.forPercentage(p5))
                Text("/")
                    .foregroundStyle(.white.opacity(0.3))
                Text(pw.map { "\($0)%" } ?? "--")
                    .foregroundStyle(QuotaColor.forPercentage(pw))
            }
            .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
            .frame(width: 66, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }

    private func miniBar(pct: Int?) -> some View {
        let fraction = CGFloat(max(0, min(100, pct ?? 0))) / 100.0
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.10))
                Capsule()
                    .fill(QuotaColor.forPercentage(pct))
                    .frame(width: max(3, geo.size.width * fraction))
            }
        }
        .frame(height: 5)
    }
}

struct GeminiQuotaDesktopWidget: Widget {
    let kind: String = "GeminiQuotaDesktopWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: GeminiQuotaProvider()) { entry in
            GeminiQuotaWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Gemini 多账号额度")
        .description("实时查看 Gemini 账号的 5 小时滚动额度与周额度，支持小、中、大三种尺寸布局。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct GeminiQuotaWidgetBundle: WidgetBundle {
    var body: some Widget {
        GeminiQuotaDesktopWidget()
    }
}
