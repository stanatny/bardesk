import Foundation

/// 仅把本机聚合快照中可展示的字段投影到表盘。忽略账户、凭据来源及原始错误文本。
enum QuotaSnapshot {
    private typealias Object = [String: Any]
    private enum Failure: Error { case invalidSnapshot }

    static func decode(_ data: Data) throws -> [QuotaSource: QuotaReading] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? Object,
              number(root["schema_version"]) == 1,
              let accounts = root["accounts"] as? Object else { throw Failure.invalidSnapshot }

        var result: [QuotaSource: QuotaReading] = [:]
        for source in QuotaSource.allCases {
            // Kimi 某个窗口缺值时，采集器会同时返回 ok=false 和 partial=true。
            guard let account = accounts[source.provider] as? Object,
                  bool(account["ok"]) == true || (source == .kimi && bool(account["partial"]) == true),
                  let time = date(account["fetched_at"] ?? root["fetched_at"]) else { continue }
            var reading = QuotaReading(source: source, fetchedAt: time)
            switch source {
            case .codex:
                let buckets = rows(account["buckets"])
                // 多桶时不可混入其他模型的额度。旧版单桶可能没有标识。
                let bucket = buckets.first { $0["limit_id"] as? String == "codex" }
                    ?? (buckets.count == 1 && buckets.first?["limit_id"] as? String == nil ? buckets.first : nil)
                guard let bucket else { continue }
                addWindows(["primary", "secondary"].compactMap { bucket[$0] as? Object }, to: &reading)
            case .kimi:
                addWindows(rows(account["windows"]), to: &reading)
            case .antigravity, .antigravityClaude:
                let group = source == .antigravity ? "gemini models" : "claude and gpt models"
                let matching = rows(account["quota_buckets"]).filter {
                    ($0["group"] as? String)?.lowercased() == group
                }
                addWindows(matching, to: &reading)
            case .zhipu:
                let limits = rows(account["quota_limits"]).filter {
                    let kind = $0["type"] as? String
                    return kind == "TOKENS_LIMIT" || kind == "CREDIT_LIMIT"
                }
                addWindows(limits, to: &reading)
            case .deepseek:
                // 钱包只展示来源顺序中的第一种有效货币，不相加或折算。
                for balance in rows(account["balances"]) {
                    guard let currency = balance["currency"] as? String, currency == "CNY" || currency == "USD",
                          let total = amount(balance["total_balance"]) else { continue }
                    reading.money = QuotaMoney(
                        currency: currency, total: total,
                        paid: amount(balance["topped_up_balance"]), granted: amount(balance["granted_balance"]),
                        available: bool(account["is_available"])
                    )
                    break
                }
            case .openrouter, .huggingface:
                let gpu = source == .huggingface
                guard let counter = account[gpu ? "zero_gpu" : "free_model_daily_requests"] as? Object,
                      let limit = number(counter[gpu ? "base_seconds" : "limit"]), limit >= 1,
                      let remaining = number(counter[gpu ? "remaining_seconds" : "remaining"]),
                      (0...limit).contains(remaining),
                      let maxCount = Int(exactly: gpu ? limit.rounded(.down) : limit),
                      let left = Int(exactly: gpu ? remaining.rounded(.down) : remaining) else { continue }
                // GPU 服务可能按小数秒计费。百分比使用原始精度，整数读数不向上取整。
                reading.daily = QuotaWindow(
                    percent: (remaining / limit) * 100, reset: date(counter["resets_at_local"]),
                    inactive: gpu && remaining == limit && counter["resets_at_local"] is NSNull
                )
                reading.remaining = left
                reading.limit = maxCount
            }
            if reading.session != nil || reading.week != nil || reading.money != nil || reading.daily != nil {
                result[source] = reading
            }
        }
        return result
    }

    private static func addWindows(_ windows: [Object], to reading: inout QuotaReading) {
        for row in windows {
            guard let percent = number(row["remaining_percent"]), (0...100).contains(percent) else { continue }
            let isGLM = reading.source == .zhipu
            let inactive = reading.source.provider == "antigravity" && row["reset_state"] as? String == "untriggered"
            let value = QuotaWindow(
                percent: percent, reset: inactive ? nil : date(row["resets_at_local"]),
                inactive: inactive, approximate: isGLM
            )
            // Codex 的 primary 和 secondary 都可能是周额度，按实际分钟数识别。
            let minutes: Double?
            if isGLM {
                switch row["window"] as? String {
                case "five_hours": minutes = 300
                case "weekly": minutes = 10080
                default: continue
                }
            } else {
                minutes = number(row["window_minutes"])
            }
            switch minutes {
            case 300 where reading.session == nil: reading.session = value
            case 10080 where reading.week == nil: reading.week = value
            default: continue
            }
        }
    }

    private static func rows(_ value: Any?) -> [Object] {
        (value as? [Any] ?? []).compactMap { $0 as? Object }
    }

    private static func bool(_ value: Any?) -> Bool? {
        guard let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
        return n.boolValue
    }

    private static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else {
            return nil
        }
        return n.doubleValue
    }

    private static func amount(_ value: Any?) -> Decimal? {
        // Decimal(string:) 可接受尾随文本，先校验整个字符串。
        guard let raw = value as? String, raw.utf8.count <= 64,
              raw.range(of: #"\A-?[0-9]+(?:\.[0-9]+)?(?:[Ee][+-]?[0-9]+)?\z"#, options: .regularExpression) != nil,
              let amount = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")),
              amount.isFinite else { return nil }
        return amount
    }

    private static func date(_ value: Any?) -> Date? {
        guard let raw = value as? String,
              let parsed = try? Date(raw, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: raw.contains("."))),
              parsed.timeIntervalSince1970 > 0 else { return nil }
        return parsed
    }
}
