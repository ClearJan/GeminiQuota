import SwiftUI

private final class DashboardUIState: ObservableObject {
    @Published var searchText: String = ""
    @Published var selectedTag: String = "全部"
    @Published var sortOption: DashboardSortOption = .activeFirst
    @Published var onlyAvailable: Bool = false

    @Published var activeLoginSheet: LoginSheetMode?
    @Published var editingAccount: AccountRecord?
    @Published var pendingDeleteAccount: AccountRecord?
    @Published var showSettingsPopover: Bool = false
}

struct DashboardView: View {
    @ObservedObject var store: AccountStore

    @StateObject private var ui = DashboardUIState()

    private let gridColumns = [
        GridItem(.adaptive(minimum: 270, maximum: 360), spacing: 14)
    ]

    private var availableTags: [String] {
        var set = ["全部", "主力组", "备用组", "Ultra"]
        for acc in store.accounts where !set.contains(acc.tag) {
            set.append(acc.tag)
        }
        return set
    }

    private var filteredAccounts: [AccountRecord] {
        var list = store.accounts

        if ui.selectedTag != "全部" {
            list = list.filter { $0.tag == ui.selectedTag }
        }
        if !ui.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let q = ui.searchText.lowercased()
            list = list.filter {
                $0.email.lowercased().contains(q) ||
                $0.alias.lowercased().contains(q) ||
                $0.tag.lowercased().contains(q)
            }
        }
        if ui.onlyAvailable {
            list = list.filter { $0.quota?.isUsable == true }
        }

        return list.sorted { lhs, rhs in
            switch ui.sortOption {
            case .activeFirst:
                if lhs.isCurrentActive != rhs.isCurrentActive { return lhs.isCurrentActive }
                return (lhs.quota?.fiveHourRemainingPct ?? -1) > (rhs.quota?.fiveHourRemainingPct ?? -1)
            case .fiveHourDesc:
                return (lhs.quota?.fiveHourRemainingPct ?? -1) > (rhs.quota?.fiveHourRemainingPct ?? -1)
            case .weeklyDesc:
                return (lhs.quota?.weeklyRemainingPct ?? -1) > (rhs.quota?.weeklyRemainingPct ?? -1)
            case .soonestReset:
                let d1 = lhs.quota?.fiveHourResetsAt ?? .distantFuture
                let d2 = rhs.quota?.fiveHourResetsAt ?? .distantFuture
                return d1 < d2
            }
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(red: 0.08, green: 0.09, blue: 0.11)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar
                Divider().overlay(Color.white.opacity(0.08))

                if store.accounts.isEmpty {
                    emptyWelcomeView
                } else {
                    kpiSummaryStrip
                    filterToolbar
                    ScrollView {
                        LazyVGrid(columns: gridColumns, spacing: 14) {
                            ForEach(filteredAccounts) { account in
                                accountCard(account)
                            }
                        }
                        .padding(20)
                    }
                }
            }

            if let msg = store.statusBannerMessage {
                Text(msg)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.85), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.15), lineWidth: 1))
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .preferredColorScheme(.dark)
        .sheet(item: $ui.activeLoginSheet) { mode in
            AccountLoginSheet(mode: mode, store: store)
        }
        .sheet(item: $ui.editingAccount) { acc in
            EditAccountMetaSheet(account: acc, store: store)
        }
        .confirmationDialog(
            "确定要删除账号 \(ui.pendingDeleteAccount?.alias ?? "") 吗？",
            isPresented: Binding(
                get: { ui.pendingDeleteAccount != nil },
                set: { if !$0 { ui.pendingDeleteAccount = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除账号并清理本地会话", role: .destructive) {
                if let target = ui.pendingDeleteAccount {
                    store.deleteAccount(id: target.id)
                }
                ui.pendingDeleteAccount = nil
            }
            Button("取消", role: .cancel) {
                ui.pendingDeleteAccount = nil
            }
        } message: {
            Text("该操作会移除账号卡片并清除它对应的独立登录缓存。")
        }
    }

    private var headerBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(QuotaColor.geminiBlue.opacity(0.2))
                        .frame(width: 34, height: 34)
                    GeminiSparkleShape()
                        .fill(QuotaColor.geminiBlue)
                        .frame(width: 18, height: 18)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Gemini 多账号额度全景")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(summarySubtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }

            Spacer()

            if let best = store.bestBackupAccount {
                HStack(spacing: 10) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("智能切号推荐")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(red: 0.56, green: 0.76, blue: 1.0))
                        Text("\(best.alias) · 5h \(best.quota?.fiveHourRemainingPct.map { "\($0)%" } ?? "--") / 周 \(best.quota?.weeklyRemainingPct.map { "\($0)%" } ?? "--")")
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    Button("切到此号") {
                        store.setActiveAccount(id: best.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(QuotaColor.geminiBlue.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(QuotaColor.geminiBlue.opacity(0.32), lineWidth: 1))
            }

            HStack(spacing: 8) {
                Button {
                    Task { await store.refreshAllAccountsStaggered(manual: true) }
                } label: {
                    Label(store.isSyncingAll ? "同步中…" : "刷新全部", systemImage: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                }
                .disabled(store.isSyncingAll || store.accounts.isEmpty)

                Button {
                    ui.showSettingsPopover.toggle()
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13))
                }
                .popover(isPresented: $ui.showSettingsPopover, arrowEdge: .bottom) {
                    settingsPopoverView
                }

                Button {
                    ui.activeLoginSheet = .add
                } label: {
                    Label("添加账号", systemImage: "plus")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Color.white.opacity(0.03))
    }

    private var summarySubtitle: String {
        let total = store.accounts.count
        if total == 0 { return "支持无限扩展账号 · 独立会话隔离 · 原生 macOS 桌面小组件" }
        let usable = store.accounts.filter { $0.quota?.isUsable == true }.count
        return "共 \(total) 个账号 · \(usable) 个 5h 额度充裕 · 每 \(store.settings.pollIntervalMinutes) 分钟错峰同步"
    }

    private var kpiSummaryStrip: some View {
        let total = store.accounts.count
        let usable = store.accounts.filter { $0.quota?.isUsable == true }.count
        let valid5h = store.accounts.compactMap { $0.quota?.fiveHourRemainingPct }
        let avg5h = valid5h.isEmpty ? 0 : Int(round(Double(valid5h.reduce(0, +)) / Double(valid5h.count)))
        let validW = store.accounts.compactMap { $0.quota?.weeklyRemainingPct }
        let avgW = validW.isEmpty ? 0 : Int(round(Double(validW.reduce(0, +)) / Double(validW.count)))

        return HStack(spacing: 12) {
            kpiBox(title: "已接入账号", value: "\(total)", subtitle: "\(usable) 个 5h 充裕", accent: QuotaColor.geminiBlue)
            kpiBox(title: "全池 5h 均余", value: "\(avg5h)%", subtitle: "滚动 5 小时窗口", accent: QuotaColor.forPercentage(avg5h))
            kpiBox(title: "全池周均余", value: "\(avgW)%", subtitle: "7 天总配额池", accent: QuotaColor.forPercentage(avgW))
            kpiBox(
                title: "当前主力号",
                value: store.activeAccount?.alias ?? "--",
                subtitle: "5h \(store.activeAccount?.quota?.fiveHourRemainingPct.map { "\($0)%" } ?? "--") · 周 \(store.activeAccount?.quota?.weeklyRemainingPct.map { "\($0)%" } ?? "--")",
                accent: QuotaColor.macGreen
            )
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private func kpiBox(title: String, value: String, subtitle: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(accent).frame(width: 6, height: 6)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(subtitle)
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(.white.opacity(0.42))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private var filterToolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.45))
                TextField("搜索邮箱、别名或分组...", text: $ui.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: 230)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(availableTags, id: \.self) { tag in
                        Button(tag) {
                            ui.selectedTag = tag
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            ui.selectedTag == tag ? QuotaColor.geminiBlue.opacity(0.28) : Color.white.opacity(0.06),
                            in: Capsule()
                        )
                        .foregroundStyle(ui.selectedTag == tag ? .white : .white.opacity(0.7))
                    }
                }
            }

            Spacer()

            Picker("排序", selection: $ui.sortOption) {
                ForEach(DashboardSortOption.allCases, id: \.self) { opt in
                    Text(opt.rawValue).tag(opt)
                }
            }
            .labelsHidden()
            .frame(width: 155)

            Toggle("仅看可用", isOn: $ui.onlyAvailable)
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.015))
    }

    private func accountCard(_ account: AccountRecord) -> some View {
        let isSyncing = store.syncingAccountIDs.contains(account.id)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(account.alias)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Text(account.tag)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.1), in: Capsule())
                            .foregroundStyle(.white.opacity(0.75))

                        if let tier = account.quota?.tierLabel {
                            Text(tier)
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(QuotaColor.geminiBlue.opacity(0.2), in: Capsule())
                                .foregroundStyle(Color(red: 0.62, green: 0.80, blue: 1.0))
                        }
                    }

                    Text(account.email)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.48))
                        .lineLimit(1)
                }

                Spacer()

                if account.isCurrentActive {
                    Text("使用中")
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(QuotaColor.geminiBlue, in: Capsule())
                        .foregroundStyle(.white)
                } else {
                    Button("设为使用") {
                        store.setActiveAccount(id: account.id)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.11), in: Capsule())
                    .foregroundStyle(.white.opacity(0.88))
                }
            }

            HStack(spacing: 10) {
                quotaMiniTile(
                    title: "5h 额度",
                    pct: account.quota?.fiveHourRemainingPct,
                    resetDate: account.quota?.fiveHourResetsAt,
                    isWeekly: false
                )
                quotaMiniTile(
                    title: "周额度",
                    pct: account.quota?.weeklyRemainingPct,
                    resetDate: account.quota?.weeklyResetsAt,
                    isWeekly: true
                )
            }

            if let errMsg = account.lastErrorMessage, account.status != .active {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(QuotaColor.warningAmber)
                    Text(errMsg)
                        .font(.system(size: 10.5))
                        .foregroundStyle(QuotaColor.warningAmber)
                        .lineLimit(2)
                    Spacer()
                    Button("去验证") {
                        ui.activeLoginSheet = .reauth(account)
                    }
                    .controlSize(.mini)
                }
                .padding(8)
                .background(QuotaColor.warningAmber.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack(spacing: 8) {
                Text(isSyncing ? "同步中…" : "更新于 \(CountdownFormatter.relativeSyncTime(from: account.quota?.updatedAt, now: store.now))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.42))

                Spacer()

                Button {
                    Task { await store.refreshAccount(id: account.id) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.65))
                .help("刷新该账号")

                Menu {
                    Button("编辑别名与分组…") {
                        ui.editingAccount = account
                    }
                    Button("重新登录 / 过验证…") {
                        ui.activeLoginSheet = .reauth(account)
                    }
                    Button("替换为此槽位的新账号…") {
                        ui.activeLoginSheet = .replace(account)
                    }
                    Divider()
                    Button(account.isPinnedToWidget ? "移出桌面小组件展示" : "加入桌面小组件展示") {
                        store.updateAccountMeta(
                            id: account.id,
                            alias: account.alias,
                            tag: account.tag,
                            isPinned: !account.isPinnedToWidget,
                            isMonitoring: account.isMonitoringEnabled
                        )
                    }
                    Button(account.isMonitoringEnabled ? "暂停后台轮询" : "恢复后台轮询") {
                        store.updateAccountMeta(
                            id: account.id,
                            alias: account.alias,
                            tag: account.tag,
                            isPinned: account.isPinnedToWidget,
                            isMonitoring: !account.isMonitoringEnabled
                        )
                    }
                    Divider()
                    Button("删除账号", role: .destructive) {
                        ui.pendingDeleteAccount = account
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 22)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(account.isCurrentActive ? QuotaColor.geminiBlue.opacity(0.11) : Color.white.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            account.isCurrentActive ? QuotaColor.geminiBlue.opacity(0.55) : Color.white.opacity(0.09),
                            lineWidth: 1
                        )
                )
        )
    }

    private func quotaMiniTile(title: String, pct: Int?, resetDate: Date?, isWeekly: Bool) -> some View {
        HStack(spacing: 10) {
            QuotaRingView(
                percentage: pct,
                color: QuotaColor.forPercentage(pct),
                size: 46,
                lineWidth: 5
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(pct.map { "\($0)%" } ?? "--")
                    .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                Text(title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.6))
                Text(CountdownFormatter.format(until: resetDate, isWeekly: isWeekly, now: store.now))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.42))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var emptyWelcomeView: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle()
                    .fill(QuotaColor.geminiBlue.opacity(0.16))
                    .frame(width: 72, height: 72)
                GeminiSparkleShape()
                    .fill(QuotaColor.geminiBlue)
                    .frame(width: 34, height: 34)
            }

            Text("添加你的 Gemini 账号")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)

            Text("每个账号拥有独立隔离会话容器，登录一次即可实时追踪 5 小时与周额度。")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.62))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            Button {
                ui.activeLoginSheet = .add
            } label: {
                Label("登录第一个 Gemini 账号", systemImage: "person.badge.plus")
                    .font(.system(size: 13.5, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            // Subtle native macOS WidgetKit tip
            HStack(spacing: 8) {
                Image(systemName: "rectangle.3.group")
                    .font(.system(size: 12))
                    .foregroundStyle(QuotaColor.geminiBlue)
                Text("桌面小组件添加方式：右键 Mac 桌面 →「编辑小组件」→ 搜索「GeminiQuota」，支持小 / 中 / 大三种尺寸")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            .padding(.top, 10)

            Spacer()
        }
        .padding(32)
    }

    private var settingsPopoverView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("同步与小组件设置")
                .font(.system(size: 13.5, weight: .semibold))

            VStack(alignment: .leading, spacing: 6) {
                Text("后台错峰轮询间隔")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Picker("", selection: $store.settings.pollIntervalMinutes) {
                    Text("每 3 分钟").tag(3)
                    Text("每 5 分钟（推荐）").tag(5)
                    Text("每 10 分钟").tag(10)
                    Text("每 15 分钟").tag(15)
                }
                .labelsHidden()
                .onChange(of: store.settings.pollIntervalMinutes) { _, _ in
                    store.saveSettings()
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("原生桌面小组件")
                    .font(.system(size: 11.5, weight: .medium))
                Text("右键点击 Mac 桌面空白处 →「编辑小组件」→ 搜索 GeminiQuota，可自由添加小（主力号）、中（主力+备用 4 环）、大（多号全景）三种尺寸。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: 280)
    }
}

private final class EditMetaFormState: ObservableObject {
    @Published var alias: String
    @Published var tag: String
    @Published var isPinned: Bool
    @Published var isMonitoring: Bool

    init(account: AccountRecord) {
        self.alias = account.alias
        self.tag = account.tag
        self.isPinned = account.isPinnedToWidget
        self.isMonitoring = account.isMonitoringEnabled
    }
}

private struct EditAccountMetaSheet: View {
    let account: AccountRecord
    @ObservedObject var store: AccountStore
    @Environment(\.dismiss) private var dismiss

    @StateObject private var form: EditMetaFormState

    init(account: AccountRecord, store: AccountStore) {
        self.account = account
        self.store = store
        _form = StateObject(wrappedValue: EditMetaFormState(account: account))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("编辑账号设置")
                .font(.system(size: 15, weight: .semibold))
            Text(account.email)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 4) {
                Text("显示别名").font(.system(size: 11.5)).foregroundStyle(.secondary)
                TextField("别名", text: $form.alias).textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("分组标签").font(.system(size: 11.5)).foregroundStyle(.secondary)
                TextField("例如：主力组 / 备用组 / Ultra", text: $form.tag).textFieldStyle(.roundedBorder)
            }

            Toggle("在桌面小组件中展示此账号", isOn: $form.isPinned)
                .font(.system(size: 12.5))

            Toggle("启用后台自动轮询", isOn: $form.isMonitoring)
                .font(.system(size: 12.5))

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    store.updateAccountMeta(
                        id: account.id,
                        alias: form.alias,
                        tag: form.tag,
                        isPinned: form.isPinned,
                        isMonitoring: form.isMonitoring
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.top, 6)
        }
        .padding(20)
        .frame(width: 340)
    }
}
