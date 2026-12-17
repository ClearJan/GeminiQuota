import Foundation
import Combine
import WebKit
import WidgetKit

@MainActor
final class AccountStore: ObservableObject {
    @Published var accounts: [AccountRecord] = []
    @Published var settings: AppSettings = AppSettings()
    @Published var now: Date = Date()
    @Published var macBattery: MacBatteryStatus = BatteryService.currentStatus()
    @Published var isSyncingAll: Bool = false
    @Published var syncingAccountIDs: Set<UUID> = []
    @Published var statusBannerMessage: String?

    private let fetcher = QuotaFetcher()
    private var tickTimer: AnyCancellable?
    private var batteryTimer: AnyCancellable?
    private var pollLoopTask: Task<Void, Never>?

    private var storageDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("GeminiQuota", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var accountsFileURL: URL { storageDirectory.appendingPathComponent("accounts.json") }
    private var settingsFileURL: URL { storageDirectory.appendingPathComponent("settings.json") }

    init() {
        loadPersistedState()
        syncWidgetSnapshot()
        startTimers()
        startBackgroundPollingLoop()
    }

    // MARK: - Computed Helpers

    var activeAccount: AccountRecord? {
        accounts.first(where: { $0.isCurrentActive }) ?? accounts.first
    }

    var bestBackupAccount: AccountRecord? {
        let activeID = activeAccount?.id
        let pool = accounts.filter { $0.id != activeID && $0.isPinnedToWidget && $0.status != .needsAuth }
        let candidates = pool.isEmpty ? accounts.filter { $0.id != activeID } : pool
        return candidates.max { lhs, rhs in
            (lhs.quota?.recommendationScore ?? -1) < (rhs.quota?.recommendationScore ?? -1)
        }
    }

    var menuBarSummaryText: String {
        guard let active = activeAccount else {
            return "GeminiQuota"
        }
        let p5 = active.quota?.fiveHourRemainingPct.map { "\($0)%" } ?? "--"
        let pw = active.quota?.weeklyRemainingPct.map { "\($0)%" } ?? "--"
        return "\(active.alias) · 5h \(p5) · 周 \(pw)"
    }

    // MARK: - CRUD Operations

    func addAccount(
        containerID: UUID,
        email: String,
        alias: String,
        tag: String,
        initialQuota: QuotaSnapshot?
    ) {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let isFirst = accounts.isEmpty
        let record = AccountRecord(
            containerID: containerID,
            email: cleanEmail.isEmpty ? "account-\(accounts.count + 1)@gmail.com" : cleanEmail,
            alias: alias.trimmingCharacters(in: .whitespacesAndNewlines),
            tag: tag.isEmpty ? "主力组" : tag,
            isCurrentActive: isFirst,
            isPinnedToWidget: true,
            isMonitoringEnabled: true,
            status: .active,
            quota: initialQuota
        )
        accounts.append(record)
        persistAndReloadWidget()
        showBanner("已添加账号 \(record.alias)")

        if initialQuota == nil {
            Task { await refreshAccount(id: record.id) }
        }
    }

    func replaceAccount(
        targetID: UUID,
        newContainerID: UUID,
        newEmail: String,
        newAlias: String,
        newTag: String,
        initialQuota: QuotaSnapshot?
    ) {
        guard let idx = accounts.firstIndex(where: { $0.id == targetID }) else { return }
        let oldContainer = accounts[idx].containerID
        let wasActive = accounts[idx].isCurrentActive

        accounts[idx].containerID = newContainerID
        accounts[idx].email = newEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        accounts[idx].alias = newAlias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AccountRecord.defaultAlias(from: newEmail)
            : newAlias.trimmingCharacters(in: .whitespacesAndNewlines)
        accounts[idx].tag = newTag.isEmpty ? accounts[idx].tag : newTag
        accounts[idx].isCurrentActive = wasActive
        accounts[idx].status = .active
        accounts[idx].lastErrorMessage = nil
        accounts[idx].quota = initialQuota
        persistAndReloadWidget()

        if oldContainer != newContainerID {
            Task {
                try? await WKWebsiteDataStore.remove(forIdentifier: oldContainer)
            }
        }
        showBanner("已替换账号为 \(accounts[idx].alias)")

        if initialQuota == nil {
            Task { await refreshAccount(id: targetID) }
        }
    }

    func finishReauth(accountID: UUID, detectedEmail: String?, initialQuota: QuotaSnapshot?) {
        guard let idx = accounts.firstIndex(where: { $0.id == accountID }) else { return }
        if let detectedEmail, !detectedEmail.isEmpty {
            accounts[idx].email = detectedEmail
        }
        accounts[idx].status = .active
        accounts[idx].lastErrorMessage = nil
        if let initialQuota {
            accounts[idx].quota = initialQuota
        }
        persistAndReloadWidget()
        showBanner("已完成 \(accounts[idx].alias) 重新验证")

        if initialQuota == nil {
            Task { await refreshAccount(id: accountID) }
        }
    }

    func deleteAccount(id: UUID) {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        let removed = accounts.remove(at: idx)
        if removed.isCurrentActive, !accounts.isEmpty {
            accounts[0].isCurrentActive = true
        }
        persistAndReloadWidget()

        Task {
            try? await WKWebsiteDataStore.remove(forIdentifier: removed.containerID)
        }
        showBanner("已删除账号 \(removed.alias)")
    }

    func updateAccountMeta(id: UUID, alias: String, tag: String, isPinned: Bool, isMonitoring: Bool) {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        accounts[idx].alias = trimmed.isEmpty ? AccountRecord.defaultAlias(from: accounts[idx].email) : trimmed
        accounts[idx].tag = tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "主力组" : tag.trimmingCharacters(in: .whitespacesAndNewlines)
        accounts[idx].isPinnedToWidget = isPinned
        accounts[idx].isMonitoringEnabled = isMonitoring
        persistAndReloadWidget()
    }

    func setActiveAccount(id: UUID) {
        guard accounts.contains(where: { $0.id == id }) else { return }
        for i in accounts.indices {
            accounts[i].isCurrentActive = (accounts[i].id == id)
        }
        persistAndReloadWidget()
        if let acc = activeAccount {
            showBanner("已切换当前主力号：\(acc.alias)")
        }
    }

    func saveSettings() {
        persistAndReloadWidget()
    }

    // MARK: - Refresh & Staggered Polling

    func refreshAccount(id: UUID) async {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        let acc = accounts[idx]

        syncingAccountIDs.insert(id)
        defer { syncingAccountIDs.remove(id) }

        do {
            let snapshot = try await fetcher.fetchQuota(for: acc.containerID)
            if let currentIdx = accounts.firstIndex(where: { $0.id == id }) {
                accounts[currentIdx].quota = snapshot
                accounts[currentIdx].status = .active
                accounts[currentIdx].lastErrorMessage = nil
                persistAndReloadWidget()
            }
        } catch let err as QuotaParseError {
            if let currentIdx = accounts.firstIndex(where: { $0.id == id }) {
                accounts[currentIdx].status = (err == .authRequired || err == .verificationChallenge) ? .needsAuth : .error
                accounts[currentIdx].lastErrorMessage = err.localizedDescription
                persistAndReloadWidget()
            }
        } catch {
            if let currentIdx = accounts.firstIndex(where: { $0.id == id }) {
                let nsErr = error as NSError
                accounts[currentIdx].status = nsErr.code == 429 ? .rateLimited : .error
                accounts[currentIdx].lastErrorMessage = error.localizedDescription
                persistAndReloadWidget()
            }
        }
    }

    func refreshAllAccountsStaggered(manual: Bool = true) async {
        guard !isSyncingAll else { return }
        let targets = accounts.filter { $0.isMonitoringEnabled }
        if targets.isEmpty {
            if manual {
                showBanner("请先添加 Gemini 账号")
            }
            return
        }

        isSyncingAll = true
        defer { isSyncingAll = false }

        let ordered = targets.sorted { lhs, rhs in
            if lhs.isCurrentActive != rhs.isCurrentActive { return lhs.isCurrentActive }
            return lhs.createdAt < rhs.createdAt
        }

        for (offset, acc) in ordered.enumerated() {
            await refreshAccount(id: acc.id)
            if offset < ordered.count - 1 {
                let jitterMs = UInt64.random(in: 3000...5500)
                try? await Task.sleep(nanoseconds: jitterMs * 1_000_000)
            }
        }

        if manual {
            showBanner("已完成 \(ordered.count) 个账号错峰同步")
        }
    }

    // MARK: - WidgetKit Snapshot Sync

    private func syncWidgetSnapshot() {
        let pinned = accounts.filter { $0.isPinnedToWidget }
        let source = pinned.isEmpty ? accounts : pinned
        let items = source.map { acc in
            WidgetAccountItem(
                id: acc.id,
                alias: acc.alias,
                email: acc.email,
                tag: acc.tag,
                tierLabel: acc.quota?.tierLabel,
                isCurrentActive: acc.isCurrentActive,
                fiveHourRemainingPct: acc.quota?.fiveHourRemainingPct,
                fiveHourResetsAt: acc.quota?.fiveHourResetsAt,
                weeklyRemainingPct: acc.quota?.weeklyRemainingPct,
                weeklyResetsAt: acc.quota?.weeklyResetsAt,
                updatedAt: acc.quota?.updatedAt
            )
        }

        let payload = WidgetSnapshotPayload(
            accounts: items,
            macBatteryPct: macBattery.percentage,
            macIsCharging: macBattery.isCharging,
            updatedAt: Date()
        )
        WidgetSnapshotStore.write(payload)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func persistAndReloadWidget() {
        persistState()
        syncWidgetSnapshot()
    }

    // MARK: - Timers & Persistence

    private func startTimers() {
        tickTimer = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] date in
                self?.now = date
            }

        batteryTimer = Timer.publish(every: 60, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                self.macBattery = BatteryService.currentStatus()
                self.syncWidgetSnapshot()
            }
    }

    private func startBackgroundPollingLoop() {
        pollLoopTask?.cancel()
        pollLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let interval = max(3, self.settings.pollIntervalMinutes)
                try? await Task.sleep(nanoseconds: UInt64(interval) * 60 * 1_000_000_000)
                if !Task.isCancelled {
                    await self.refreshAllAccountsStaggered(manual: false)
                }
            }
        }
    }

    private func showBanner(_ text: String) {
        statusBannerMessage = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self?.statusBannerMessage == text {
                self?.statusBannerMessage = nil
            }
        }
    }

    private func loadPersistedState() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = try? Data(contentsOf: accountsFileURL),
           let decoded = try? decoder.decode([AccountRecord].self, from: data) {
            self.accounts = decoded
        }
        if let data = try? Data(contentsOf: settingsFileURL),
           let decoded = try? decoder.decode(AppSettings.self, from: data) {
            self.settings = decoded
        }
    }

    private func persistState() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601

        if let data = try? encoder.encode(accounts) {
            try? data.write(to: accountsFileURL, options: .atomic)
        }
        if let data = try? encoder.encode(settings) {
            try? data.write(to: settingsFileURL, options: .atomic)
        }
    }
}
