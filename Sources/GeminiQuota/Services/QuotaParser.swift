import Foundation

enum QuotaParseError: LocalizedError {
    case authRequired
    case verificationChallenge
    case noQuotaData
    case invalidJSON

    var errorDescription: String? {
        switch self {
        case .authRequired:
            return "登录态已失效，请重新登录"
        case .verificationChallenge:
            return "触发 Google 安全验证，请点重新登录完成验证"
        case .noQuotaData:
            return "未在返回数据中找到 5h/周额度字段"
        case .invalidJSON:
            return "无法解析接口返回内容"
        }
    }
}

enum QuotaParser {
    /// Parses Gemini web GraphQL `UsagePageQuery` response (including deferred / multi-chunk payloads).
    static func parseGraphQLResponse(rawText: String, now: Date = Date()) throws -> QuotaSnapshot {
        let cleaned = stripXSSIPrefix(rawText)
        let jsonObjects = extractJSONObjects(from: cleaned)
        guard !jsonObjects.isEmpty else {
            throw QuotaParseError.invalidJSON
        }

        // First search chunks for `getUsageInfo.pools`
        var bestPools: [[String: Any]]?
        var detectedTier: String?
        var sawAuthError = false

        for obj in jsonObjects {
            if let tier = findTierLabel(in: obj) {
                detectedTier = tier
            }
            if let pools = findUsagePools(in: obj) {
                bestPools = pools
                break
            }
            if containsAuthOrPermissionError(in: obj) {
                sawAuthError = true
            }
        }

        if let pools = bestPools {
            var fiveHourPct: Int?
            var fiveHourReset: Date?
            var weeklyPct: Int?
            var weeklyReset: Date?

            for pool in pools {
                let poolKind = detectPoolKind(pool)
                let remaining = extractRemainingPercentage(from: pool)
                let resetDate = extractResetDate(from: pool)

                switch poolKind {
                case .fiveHour:
                    if let remaining { fiveHourPct = remaining }
                    if let resetDate { fiveHourReset = resetDate }
                case .weekly:
                    if let remaining { weeklyPct = remaining }
                    if let resetDate { weeklyReset = resetDate }
                case .unknown:
                    break
                }
            }

            if fiveHourPct != nil || weeklyPct != nil {
                return QuotaSnapshot(
                    fiveHourRemainingPct: fiveHourPct,
                    fiveHourResetsAt: fiveHourReset,
                    weeklyRemainingPct: weeklyPct,
                    weeklyResetsAt: weeklyReset,
                    tierLabel: detectedTier,
                    updatedAt: now
                )
            }
        }

        if sawAuthError {
            throw QuotaParseError.authRequired
        }
        throw QuotaParseError.noQuotaData
    }

    /// Fallback parser for DOM text scraped from `https://gemini.google.com/usage`
    static func parseDOMFallback(pageText: String, now: Date = Date()) -> QuotaSnapshot? {
        let lines = pageText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else { return nil }
        let joined = lines.joined(separator: "\n")

        // Look for percentages like "82%" or "100% remaining" / "已使用 18%"
        let percentRegex = try? NSRegularExpression(pattern: #"(\d{1,3})\s*%"#)
        guard let percentRegex else { return nil }

        let nsText = joined as NSString
        let matches = percentRegex.matches(in: joined, range: NSRange(location: 0, length: nsText.length))
        let numbers: [Int] = matches.compactMap { m in
            guard m.numberOfRanges > 1 else { return nil }
            let val = Int(nsText.substring(with: m.range(at: 1)))
            if let val, val >= 0, val <= 100 { return val }
            return nil
        }

        guard !numbers.isEmpty else { return nil }

        // Detect whether page reports "used" vs "remaining"
        let lower = joined.lowercased()
        let isUsedWorded = lower.contains("used") || joined.contains("已使用") || joined.contains("已用")
        let convert: (Int) -> Int = { val in
            isUsedWorded ? max(0, min(100, 100 - val)) : val
        }

        let fiveH = convert(numbers[0])
        let weekly = numbers.count > 1 ? convert(numbers[1]) : nil

        var tier: String?
        if lower.contains("ultra") { tier = "AI Ultra" }
        else if lower.contains("pro") { tier = "AI Pro" }
        else if lower.contains("plus") { tier = "AI Plus" }

        return QuotaSnapshot(
            fiveHourRemainingPct: fiveH,
            fiveHourResetsAt: nil,
            weeklyRemainingPct: weekly,
            weeklyResetsAt: nil,
            tierLabel: tier,
            updatedAt: now
        )
    }

    // MARK: - Private JSON Helpers

    private enum PoolKind {
        case fiveHour
        case weekly
        case unknown
    }

    private static func stripXSSIPrefix(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix(")]}'") {
            s = String(s.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    private static func extractJSONObjects(from text: String) -> [[String: Any]] {
        var results: [[String: Any]] = []

        if let data = text.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) {
            if let dict = root as? [String: Any] {
                results.append(dict)
                return results
            } else if let arr = root as? [[String: Any]] {
                results.append(contentsOf: arr)
                return results
            }
        }

        // Line-by-line / chunked JSON (Relay deferred delivery)
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("{") || trimmed.hasPrefix("[") else { continue }
            if let data = trimmed.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) {
                if let dict = obj as? [String: Any] {
                    results.append(dict)
                } else if let arr = obj as? [[String: Any]] {
                    results.append(contentsOf: arr)
                }
            }
        }
        return results
    }

    private static func findUsagePools(in root: [String: Any]) -> [[String: Any]]? {
        // Preferred path: data.viewer.if_can_see_usage_limits.rpcs.getUsageInfo.pools
        if let data = root["data"] as? [String: Any],
           let viewer = data["viewer"] as? [String: Any] {
            if let canSee = viewer["if_can_see_usage_limits"] as? [String: Any],
               let rpcs = canSee["rpcs"] as? [String: Any],
               let usageInfo = rpcs["getUsageInfo"] as? [String: Any],
               let pools = usageInfo["pools"] as? [[String: Any]] {
                return pools
            }
            if let rpcs = viewer["rpcs"] as? [String: Any],
               let usageInfo = rpcs["getUsageInfo"] as? [String: Any],
               let pools = usageInfo["pools"] as? [[String: Any]] {
                return pools
            }
        }
        // Recursive fallback skipping `if_extra_usage_enabled`
        return recursiveFindPools(in: root)
    }

    private static func recursiveFindPools(in dict: [String: Any]) -> [[String: Any]]? {
        for (key, value) in dict {
            if key == "if_extra_usage_enabled" { continue }
            if key == "getUsageInfo",
               let info = value as? [String: Any],
               let pools = info["pools"] as? [[String: Any]] {
                return pools
            }
            if let subDict = value as? [String: Any],
               let found = recursiveFindPools(in: subDict) {
                return found
            }
            if let subArr = value as? [[String: Any]] {
                for item in subArr {
                    if let found = recursiveFindPools(in: item) {
                        return found
                    }
                }
            }
        }
        return nil
    }

    private static func containsAuthOrPermissionError(in root: [String: Any]) -> Bool {
        if let errors = root["errors"] as? [[String: Any]] {
            for err in errors {
                if let extensions = err["extensions"] as? [String: Any],
                   let code = extensions["code"] as? Int,
                   (code == 7 || code == 16) {
                    return true
                }
                if let msg = err["message"] as? String {
                    let lower = msg.lowercased()
                    if lower.contains("unauthenticated") || lower.contains("permission") {
                        return true
                    }
                }
            }
        }
        return false
    }

    private static func findTierLabel(in root: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: root),
              let str = String(data: data, encoding: .utf8) else { return nil }
        if str.localizedCaseInsensitiveContains("AI Ultra") || str.localizedCaseInsensitiveContains("ULTRA") {
            return "AI Ultra"
        }
        if str.localizedCaseInsensitiveContains("AI Pro") || str.localizedCaseInsensitiveContains("PRO") {
            return "AI Pro"
        }
        if str.localizedCaseInsensitiveContains("AI Plus") {
            return "AI Plus"
        }
        return nil
    }

    private static func detectPoolKind(_ pool: [String: Any]) -> PoolKind {
        let blob = String(describing: pool).uppercased()
        if blob.contains("GXU_FIVE_HOURLY") || blob.contains("FIVE_HOURLY") || blob.contains("5_HOUR") {
            return .fiveHour
        }
        if blob.contains("GXU_WEEKLY") || blob.contains("WEEKLY") {
            return .weekly
        }
        return .unknown
    }

    private static func extractRemainingPercentage(from pool: [String: Any]) -> Int? {
        if let used = findNumeric(keys: ["percentageUsed", "percentUsed", "usedFraction"], in: pool) {
            let fraction = used > 1.0 ? used / 100.0 : used
            return max(0, min(100, Int(round((1.0 - fraction) * 100.0))))
        }
        if let rem = findNumeric(keys: ["remainingFraction", "percentageRemaining", "percentRemaining"], in: pool) {
            let fraction = rem > 1.0 ? rem / 100.0 : rem
            return max(0, min(100, Int(round(fraction * 100.0))))
        }
        return nil
    }

    private static func extractResetDate(from pool: [String: Any]) -> Date? {
        if let gxu = pool["gxu"] as? [String: Any],
           let raw = gxu["windowRefreshesAt"] {
            if let date = parseFlexibleDate(raw) { return date }
        }
        for key in ["windowRefreshesAt", "refreshesAt", "nextRefillTime", "resetTime", "refillAt"] {
            if let raw = findValue(forKey: key, in: pool),
               let date = parseFlexibleDate(raw) {
                return date
            }
        }
        return nil
    }

    private static func parseFlexibleDate(_ raw: Any) -> Date? {
        if let str = raw as? String {
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = isoFrac.date(from: str) { return d }

            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            if let d = iso.date(from: str) { return d }

            if let num = Double(str) {
                return num > 1_000_000_000_000 ? Date(timeIntervalSince1970: num / 1000.0) : Date(timeIntervalSince1970: num)
            }
        }
        if let num = raw as? Double {
            return num > 1_000_000_000_000 ? Date(timeIntervalSince1970: num / 1000.0) : Date(timeIntervalSince1970: num)
        }
        if let num = raw as? Int {
            let d = Double(num)
            return d > 1_000_000_000_000 ? Date(timeIntervalSince1970: d / 1000.0) : Date(timeIntervalSince1970: d)
        }
        if let dict = raw as? [String: Any], let seconds = dict["seconds"] as? Double {
            return Date(timeIntervalSince1970: seconds)
        }
        return nil
    }

    private static func findNumeric(keys: [String], in dict: [String: Any]) -> Double? {
        for key in keys {
            if let val = findValue(forKey: key, in: dict) {
                if let d = val as? Double { return d }
                if let i = val as? Int { return Double(i) }
                if let s = val as? String, let d = Double(s) { return d }
            }
        }
        return nil
    }

    private static func findValue(forKey target: String, in dict: [String: Any]) -> Any? {
        if let direct = dict[target] { return direct }
        for (_, v) in dict {
            if let sub = v as? [String: Any], let found = findValue(forKey: target, in: sub) {
                return found
            }
        }
        return nil
    }
}
