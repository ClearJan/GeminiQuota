import Foundation

enum AccountHealth: String, Codable {
    case active
    case needsAuth
    case rateLimited
    case error
}

enum DashboardSortOption: String, CaseIterable {
    case activeFirst = "当前使用优先"
    case fiveHourDesc = "5h 剩余（高→低）"
    case weeklyDesc = "周剩余（高→低）"
    case soonestReset = "最快恢复优先"
}

struct QuotaSnapshot: Codable, Equatable {
    var fiveHourRemainingPct: Int?
    var fiveHourResetsAt: Date?
    var weeklyRemainingPct: Int?
    var weeklyResetsAt: Date?
    var tierLabel: String?
    var updatedAt: Date

    var isUsable: Bool {
        (fiveHourRemainingPct ?? 0) >= 20
    }

    var recommendationScore: Double {
        let h = Double(fiveHourRemainingPct ?? 0)
        let w = Double(weeklyRemainingPct ?? 0)
        return h * 0.65 + w * 0.35
    }
}

struct AccountRecord: Identifiable, Codable, Equatable {
    var id: UUID
    var containerID: UUID
    var email: String
    var alias: String
    var tag: String
    var isCurrentActive: Bool
    var isPinnedToWidget: Bool
    var isMonitoringEnabled: Bool
    var status: AccountHealth
    var lastErrorMessage: String?
    var quota: QuotaSnapshot?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        containerID: UUID = UUID(),
        email: String,
        alias: String = "",
        tag: String = "主力组",
        isCurrentActive: Bool = false,
        isPinnedToWidget: Bool = true,
        isMonitoringEnabled: Bool = true,
        status: AccountHealth = .active,
        lastErrorMessage: String? = nil,
        quota: QuotaSnapshot? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.containerID = containerID
        self.email = email
        self.alias = alias.isEmpty ? Self.defaultAlias(from: email) : alias
        self.tag = tag
        self.isCurrentActive = isCurrentActive
        self.isPinnedToWidget = isPinnedToWidget
        self.isMonitoringEnabled = isMonitoringEnabled
        self.status = status
        self.lastErrorMessage = lastErrorMessage
        self.quota = quota
        self.createdAt = createdAt
    }

    static func defaultAlias(from email: String) -> String {
        let prefix = email.split(separator: "@").first.map(String.init) ?? email
        if prefix.count <= 14 { return prefix }
        return String(prefix.prefix(12)) + "…"
    }
}

struct AppSettings: Codable {
    var pollIntervalMinutes: Int = 5
}

enum CountdownFormatter {
    static func format(until targetDate: Date?, isWeekly: Bool, now: Date = Date()) -> String {
        SharedCountdownFormatter.format(until: targetDate, isWeekly: isWeekly, now: now)
    }

    static func relativeSyncTime(from date: Date?, now: Date = Date()) -> String {
        guard let date else { return "未同步" }
        let diff = Int(now.timeIntervalSince(date))
        if diff < 15 { return "刚刚" }
        if diff < 60 { return "\(diff)秒前" }
        if diff < 3600 { return "\(diff / 60)分钟前" }
        return "\(diff / 3600)小时前"
    }
}
