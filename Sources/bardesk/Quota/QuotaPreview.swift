import Foundation

/// 只在显式的隔离样例运行中注入。与真实窗口共用视图，不读取账号或发起查询。
enum QuotaPreview {
    // 与全来源设计预览保持同一顺序，页码不会随窗口种类变化。
    static let sources: [QuotaSource] = [
        .traeX, .codex, .claude, .kimi, .antigravity, .antigravityClaude, .copilot,
        .arkCoding, .arkAgent, .tencent, .tencentHY, .mimoPlan, .zhipu, .zai,
        .minimax, .minimaxGlobal, .deepseek, .moonshot, .moonshotGlobal, .mimo,
        .vercel, .openrouterBudget, .huggingface, .openrouter, .tavily, .elevenlabs
    ]

    static func context(environment env: [String: String] = ProcessInfo.processInfo.environment) -> QuotaContext? {
        guard env["BARDESK_PREVIEW_DATA"] == "1",
              let suite = env["BARDESK_DEFAULTS_SUITE"], !suite.isEmpty,
              let raw = env["BARDESK_QUOTA_PREVIEW"], let source = QuotaSource(rawValue: raw) else { return nil }
        let chosen = env["BARDESK_QUOTA_SOURCES"]?.split(separator: ",").compactMap { QuotaSource(rawValue: String($0)) }
        let sources = chosen ?? Self.sources
        guard Set(sources).count == sources.count, let index = sources.firstIndex(of: source) else { return nil }
        let now = Date()
        var prefs = QuotaPreferences(sources: sources)
        prefs.connections = Dictionary(uniqueKeysWithValues: sources.map { ($0, .direct) })
        prefs.stackedPeriods = env["BARDESK_QUOTA_STACKED"] == "1"
        let state = env["BARDESK_QUOTA_STATE"] ?? "ready"
        var value: QuotaReading? = sample(source, now: now)
        var issue: QuotaIssue?
        var retry: Date?
        var loading = false
        switch state {
        case "refresh": loading = true
        case "hide", "hidePlan": prefs.hideMoney = true
        case "countdown": prefs.countdown = true
        case "short", "session": prefs.periods[source] = .session
        case "week": prefs.periods[source] = .week
        case "monthly": prefs.periods[source] = .monthly
        case "estimatedHigh" where source == .zhipu || source == .zai:
            if var reading = value {
                changeWindows(&reading, percent: 99)
                value = reading
            }
        case "creditsWeek" where source == .codex:
            value = .init(source: source, fetchedAt: now.addingTimeInterval(-300),
                          week: .init(percent: 0, reset: now.addingTimeInterval(62 * 3600)),
                          codexCredits: 12345.67)
        case "zeroWeek" where source == .codex:
            value = .init(source: source, fetchedAt: now, week: .init(percent: 0, reset: now.addingTimeInterval(62 * 3600)))
        case "zero":
            if var reading = value {
                changeWindows(&reading, percent: 0)
                reading.remaining = reading.remaining.map { _ in 0 }
                if let money = reading.money {
                    reading.money = .init(currency: money.currency, total: 0,
                                          paid: money.paid.map { _ in 0 }, granted: money.granted.map { _ in 0 },
                                          available: money.available, reset: money.reset)
                }
                if let plan = reading.planAmounts {
                    reading.planAmounts = .init(currency: plan.currency, total: plan.total, used: plan.total,
                                                supplemental: plan.supplemental.map { _ in 0 })
                }
                value = reading
            }
        case "inactive":
            if var reading = value {
                changeWindows(&reading, percent: 100, inactive: true)
                reading.remaining = reading.limit
                value = reading
            }
        case "addon" where source == .traeX:
            value = .init(source: source, fetchedAt: now, money: .init(currency: "USD", total: 200))
        case "separate" where source == .kimi:
            value?.monthCode?.reset = now.addingTimeInterval(864_000)
        case "stale":
            if var reading = value {
                // 数据时间变旧，窗口本身仍未到期，用来核对旧值标记。
                reading = older(reading, fetchedAt: now.addingTimeInterval(-2_400))
                value = reading
            }
        case "loading": value = nil; loading = true
        case "retry": value = nil; issue = .network; retry = now.addingTimeInterval(15)
        case "timeout": value = nil; issue = .timeout; retry = now.addingTimeInterval(15)
        case "limit": value = nil; issue = .rateLimited; retry = now.addingTimeInterval(300)
        case "login": value = nil; issue = .signIn
        case "waiting": value = nil; issue = .waitingForClaude
        case "connect": value = nil; issue = .unconfigured; prefs.connections[source] = .unconfigured
        case "missing": value = .init(source: source, fetchedAt: now)
        case "unavailable": value = nil; issue = .noQuota
        case "empty": value = nil; prefs.sources = []; prefs.connections = [:]
        default: break
        }
        let page = QuotaPage.make(preferences: prefs, index: index,
                                  readings: value.map { [source: $0] } ?? [:],
                                  issues: issue.map { [source: $0] } ?? [:],
                                  loading: loading, retryAt: retry, now: now)
        return QuotaContext(preferences: prefs, preview: page)
    }

    /// 只改变指定样例的状态，另一侧用正常读数，走与真实窗口相同的配对逻辑。
    static func spread(context: QuotaContext, span: Int) -> QuotaSpread? {
        guard let page = context.preview else { return nil }
        guard let source = page.source, span > 1 else { return QuotaSpread(first: page, second: nil) }
        let prefs = page.preferences
        let index = page.index / QuotaSpread.sourcesPerPage(span: span)
        var readings: [QuotaSource: QuotaReading] = [:]
        readings[source] = page.reading
        let neighbor = page.index.isMultiple(of: 2) ? page.index + 1 : page.index - 1
        if prefs.sources.indices.contains(neighbor) {
            let other = prefs.sources[neighbor]
            readings[other] = sample(other, now: page.now)
        }
        return .make(preferences: prefs, index: index, span: span, readings: readings,
                     issues: page.issue.map { [source: $0] } ?? [:], loadingSources: page.loading ? [source] : [],
                     retryDates: page.retryAt.map { [source: $0] } ?? [:], now: page.now)
    }

    private static func sample(_ source: QuotaSource, now: Date) -> QuotaReading {
        func window(_ percent: Double, after seconds: TimeInterval? = nil, approximate: Bool = false) -> QuotaWindow {
            .init(percent: percent, reset: seconds.map { now.addingTimeInterval($0) }, approximate: approximate)
        }
        var value = QuotaReading(source: source, fetchedAt: now)
        let week: TimeInterval = 345_600
        let month: TimeInterval = 691_200
        switch source {
        case .traeX:
            value.cycle = window(83, after: month)
            value.planAmounts = .init(currency: "USD", total: 800, used: 136, supplemental: 200)
        case .codex: value.session = window(86, after: 9_900); value.week = window(62, after: week)
        case .claude: value.session = window(72, after: 7_200); value.week = window(46, after: week + 86_400)
        case .kimi:
            value.session = window(100, after: 15_420)
            value.monthTotal = window(67, after: month)
            value.monthCode = window(75, after: month)
        case .antigravity: value.session = window(66, after: 7_920); value.week = window(53, after: week)
        case .antigravityClaude: value.session = window(18, after: 12_600); value.week = window(39, after: week)
        case .copilot: value.monthTotal = window(71, after: month)
        case .arkCoding:
            value.session = window(76, after: 7_200); value.week = window(54, after: week)
            value.monthTotal = window(82, after: month)
        case .arkAgent:
            value.session = window(90, after: 12_600); value.week = window(68, after: week)
            value.monthTotal = window(48, after: month)
        case .tencent: value.cycle = window(68)
        case .tencentHY: value.cycle = window(15)
        case .mimoPlan: value.cycle = window(72, after: 3_283_200); value.remaining = 7_200; value.limit = 10_000
        case .zhipu:
            value.session = window(64, after: 12_900, approximate: true)
            value.week = window(76, after: week, approximate: true)
        case .zai:
            value.session = window(89, after: 7_200, approximate: true)
            value.week = window(57, after: week, approximate: true)
        case .minimax: value.session = window(61, after: 3_480); value.week = window(35, after: 518_400)
        case .minimaxGlobal: value.session = window(95, after: 12_360); value.week = window(87, after: 604_800)
        case .deepseek: value.money = .init(currency: "CNY", total: 256.80, paid: 200, granted: 56.80, available: true)
        case .moonshot: value.money = .init(currency: "CNY", total: 120.50, paid: 100, granted: 20.50, available: true)
        case .moonshotGlobal: value.money = .init(currency: "USD", total: 38.60, paid: 30, granted: 8.60, available: true)
        case .mimo: value.money = .init(currency: "CNY", total: 81.40, available: true)
        case .vercel: value.money = .init(currency: "USD", total: 52.75)
        case .openrouterBudget: value.money = .init(currency: "USD", total: 24.50, reset: now.addingTimeInterval(month))
        case .huggingface: value.daily = window(80, after: 61_200); value.remaining = 2_880; value.limit = 3_600
        case .openrouter:
            let reset = (floor(now.timeIntervalSince1970 / 86_400) + 1) * 86_400
            value.daily = .init(percent: 64, reset: Date(timeIntervalSince1970: reset))
            value.remaining = 32; value.limit = 50
        case .tavily: value.cycle = window(52); value.remaining = 520; value.limit = 1_000
        case .elevenlabs: value.cycle = window(38, after: 864_000); value.remaining = 38_000; value.limit = 100_000
        }
        return value
    }

    private static func changeWindows(_ reading: inout QuotaReading, percent: Double, inactive: Bool = false) {
        let keys: [WritableKeyPath<QuotaReading, QuotaWindow?>] = [\.session, \.week, \.monthTotal, \.monthCode, \.cycle, \.daily]
        for key in keys {
            guard let value = reading[keyPath: key] else { continue }
            reading[keyPath: key] = .init(percent: percent, reset: inactive ? nil : value.reset,
                                         inactive: inactive, approximate: value.approximate)
        }
    }

    private static func older(_ value: QuotaReading, fetchedAt: Date) -> QuotaReading {
        .init(source: value.source, fetchedAt: fetchedAt, session: value.session, week: value.week,
              monthTotal: value.monthTotal, monthCode: value.monthCode, cycle: value.cycle, money: value.money,
              daily: value.daily, remaining: value.remaining, limit: value.limit, planAmounts: value.planAmounts)
    }
}
