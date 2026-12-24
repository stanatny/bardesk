import Foundation

/// 各服务只解码表盘所需的字段，忽略团队、用户和账单明细。
enum QuotaGlobal {
    static func decode(_ data: Data, source: QuotaSource, now: Date) throws -> QuotaReading {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        func parse<T: Decodable>(_ type: T.Type) throws -> T {
            guard let value = try? decoder.decode(type, from: data) else { throw QuotaIssue.invalidResponse }
            return value
        }

        var reading = QuotaReading(source: source, fetchedAt: now)
        switch source {
        case .vercel:
            // 团队的 AI Gateway 可用余额已扣除支出，Token Pass 是另一套额度。
            let balance = try QuotaAPI.amount(parse(Gateway.self).balance)
            reading.money = QuotaMoney(currency: "USD", total: balance)
        case .tavily:
            // 只看账户套餐。单把密钥的使用上限和按量计费都不属于该额度池。
            let account = try parse(Tavily.self).account
            guard let limit = account.planLimit else { throw QuotaIssue.unavailable }
            try setCycle(&reading, used: account.planUsage, limit: limit)
        case .elevenlabs:
            // 年付并不意味着每年重置。只取字符额度自身的重置时间，单位是秒。
            let subscription = try parse(ElevenLabs.self)
            var reset: Date?
            if let seconds = subscription.nextCharacterCountResetUnix {
                guard (1...253_402_300_799).contains(seconds) else { throw QuotaIssue.invalidResponse }
                reset = Date(timeIntervalSince1970: TimeInterval(seconds))
            }
            try setCycle(&reading, used: Double(subscription.characterCount),
                         limit: Double(subscription.characterLimit), reset: reset)
        default: throw QuotaIssue.unsupported
        }
        return reading
    }

    private static func setCycle(_ reading: inout QuotaReading, used: Double, limit: Double,
                                 reset: Date? = nil) throws {
        guard used.isFinite, used >= 0, limit.isFinite, limit >= 0 else { throw QuotaIssue.invalidResponse }
        guard limit > 0 else { throw QuotaIssue.unavailable }
        // 订阅允许超额按量付费。套餐用完后，剩余比例为 0。
        let remaining = max(0, limit - used)
        reading.cycle = QuotaWindow(percent: remaining / limit * 100, reset: reset)
        if let count = Int(exactly: remaining), let total = Int(exactly: limit) {
            reading.remaining = count
            reading.limit = total
        }
    }

    private struct Gateway: Decodable {
        let balance: String
    }

    private struct Tavily: Decodable {
        struct Account: Decodable {
            let planUsage: Double
            let planLimit: Double?
        }
        let account: Account
    }

    private struct ElevenLabs: Decodable {
        let characterCount, characterLimit: Int
        let nextCharacterCountResetUnix: Int64?
    }
}
