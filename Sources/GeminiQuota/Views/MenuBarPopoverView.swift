import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var store: AccountStore
    let onOpenDashboard: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 7) {
                    ZStack {
                        Circle()
                            .fill(QuotaColor.geminiBlue.opacity(0.22))
                            .frame(width: 22, height: 22)
                        GeminiSparkleShape()
                            .fill(QuotaColor.geminiBlue)
                            .frame(width: 12, height: 12)
                    }
                    Text("GeminiQuota")
                        .font(.system(size: 13, weight: .semibold))
                }

                Spacer()

                Button {
                    Task { await store.refreshAllAccountsStaggered(manual: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.07), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(store.isSyncingAll || store.accounts.isEmpty)
                .help("立即错峰同步全部账号")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            if let active = store.activeAccount {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(QuotaColor.geminiBlue)
                                    .frame(width: 6, height: 6)
                                Text("当前主力账号")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(QuotaColor.geminiBlue)
                            }
                            Text(active.email)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(active.tag)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    }

                    HStack(spacing: 10) {
                        miniRingBox(
                            label: "5h",
                            pct: active.quota?.fiveHourRemainingPct,
                            countdown: CountdownFormatter.format(until: active.quota?.fiveHourResetsAt, isWeekly: false, now: store.now)
                        )
                        miniRingBox(
                            label: "周",
                            pct: active.quota?.weeklyRemainingPct,
                            countdown: CountdownFormatter.format(until: active.quota?.weeklyResetsAt, isWeekly: true, now: store.now)
                        )
                    }
                }
                .padding(12)
                .background(QuotaColor.geminiBlue.opacity(0.09))

                Divider()
            }

            if store.accounts.isEmpty {
                VStack(spacing: 10) {
                    Text("暂无已登录账号")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Button("打开全景面板添加账号", action: onOpenDashboard)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .padding(.vertical, 28)
            } else {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        HStack {
                            Text("全部账号 (\(store.accounts.count))")
                            Spacer()
                            Text("5h / 周")
                        }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.top, 6)
                        .padding(.bottom, 2)

                        ForEach(store.accounts) { acc in
                            let p5 = acc.quota?.fiveHourRemainingPct
                            let pw = acc.quota?.weeklyRemainingPct
                            Button {
                                store.setActiveAccount(id: acc.id)
                            } label: {
                                VStack(spacing: 5) {
                                    HStack(spacing: 8) {
                                        Image(systemName: acc.isCurrentActive ? "checkmark" : "circle.fill")
                                            .font(.system(size: acc.isCurrentActive ? 10 : 5, weight: .bold))
                                            .foregroundStyle(acc.isCurrentActive ? .white : .secondary.opacity(0.45))
                                            .frame(width: 12)

                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(acc.alias)
                                                .font(.system(size: 12, weight: acc.isCurrentActive ? .semibold : .medium))
                                                .lineLimit(1)
                                            Text(acc.email)
                                                .font(.system(size: 10))
                                                .foregroundStyle(acc.isCurrentActive ? .white.opacity(0.78) : .secondary)
                                                .lineLimit(1)
                                        }

                                        Spacer()

                                        HStack(spacing: 4) {
                                            Text(p5.map { "\($0)%" } ?? "--")
                                                .foregroundStyle(acc.isCurrentActive ? .white : QuotaColor.forPercentage(p5))
                                            Text("/")
                                                .foregroundStyle(acc.isCurrentActive ? .white.opacity(0.5) : .secondary.opacity(0.5))
                                            Text(pw.map { "\($0)%" } ?? "--")
                                                .foregroundStyle(acc.isCurrentActive ? .white.opacity(0.92) : QuotaColor.forPercentage(pw))
                                        }
                                        .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                                    }

                                    HStack(spacing: 6) {
                                        progressBar(pct: p5, activeRow: acc.isCurrentActive)
                                        progressBar(pct: pw, activeRow: acc.isCurrentActive)
                                    }
                                    .padding(.leading, 20)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    acc.isCurrentActive ? QuotaColor.geminiBlue : Color.primary.opacity(0.03),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                                .foregroundStyle(acc.isCurrentActive ? .white : .primary)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
                .frame(maxHeight: 310)
            }

            Divider()

            HStack(spacing: 12) {
                Button("打开全景面板", action: onOpenDashboard)
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(QuotaColor.geminiBlue)

                Spacer()

                Button("退出") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(width: 345)
    }

    private func progressBar(pct: Int?, activeRow: Bool) -> some View {
        let fraction = CGFloat(max(0, min(100, pct ?? 0))) / 100.0
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(activeRow ? Color.white.opacity(0.24) : Color.primary.opacity(0.10))
                Capsule()
                    .fill(activeRow ? Color.white : QuotaColor.forPercentage(pct))
                    .frame(width: max(2, geo.size.width * fraction))
            }
        }
        .frame(height: 3.5)
    }

    private func miniRingBox(label: String, pct: Int?, countdown: String) -> some View {
        HStack(spacing: 8) {
            QuotaRingView(
                percentage: pct,
                color: QuotaColor.forPercentage(pct),
                size: 40,
                lineWidth: 4.5
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(pct.map { "\($0)%" } ?? "--")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded).monospacedDigit())
                Text("\(label) · \(countdown)")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
