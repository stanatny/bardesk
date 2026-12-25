import Foundation

enum QuotaSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case codex, kimi, claude, antigravity, antigravityClaude
    case traeX
    case copilot, arkCoding, arkAgent, tencent, tencentHY
    case zhipu, zai, minimax, minimaxGlobal, mimoPlan
    case deepseek, moonshot, moonshotGlobal, mimo, vercel
    case openrouter, openrouterBudget, huggingface, tavily, elevenlabs
    var id: String { rawValue }
    var provider: String {
        if self == .antigravityClaude { return "antigravity" }
        return rawValue
    }
    var title: String {
        switch self {
        case .codex: return "Codex"
        case .kimi: return "Kimi Code"
        case .claude: return "Claude Code"
        case .traeX: return "TraeX"
        case .minimax, .minimaxGlobal: return "MiniMax"
        case .antigravity, .antigravityClaude: return "Antigravity"
        case .copilot: return "GitHub Copilot"
        case .arkCoding, .arkAgent: return "Ark"
        case .tencent, .tencentHY: return "TokenHub"
        case .zhipu: return "GLM"
        case .zai: return "Z.ai"
        case .moonshot, .moonshotGlobal: return "Moonshot"
        case .mimoPlan, .mimo: return "MiMo"
        case .vercel: return "Vercel"
        case .tavily: return "Tavily"
        case .elevenlabs: return "ElevenLabs"
        case .deepseek: return "DeepSeek"
        case .openrouter, .openrouterBudget: return "OpenRouter"
        case .huggingface: return "Hugging Face"
        }
    }
    var subtitle: String {
        switch self {
        case .traeX: return "Agent Plan"
        case .minimax: return "CN"
        case .minimaxGlobal: return "Global"
        case .antigravity: return "Gemini"
        case .antigravityClaude: return "Claude/GPT"
        case .copilot: return "Premium"
        case .arkCoding: return "Coding Plan"
        case .arkAgent: return "Agent Plan"
        case .tencent: return "Token Plan"
        case .tencentHY: return "HY Plan"
        case .zai: return "GLM"
        case .moonshot: return "CN"
        case .moonshotGlobal: return "Global"
        case .mimoPlan: return "Token Plan"
        case .mimo, .deepseek: return "API"
        case .vercel: return "AI Gateway"
        case .openrouterBudget: return "Key"
        case .openrouter: return "Free"
        case .huggingface: return "ZeroGPU"
        default: return "AI"
        }
    }
}

struct QuotaWindow: Equatable, Sendable {
    let percent: Double
    var reset: Date? = nil
    var inactive = false
    var approximate = false
}

struct QuotaMoney: Equatable, Sendable {
    let currency: String
    let total: Decimal
    var paid: Decimal? = nil
    var granted: Decimal? = nil
    var available: Bool? = nil
    var reset: Date? = nil
}

/// 套餐额度和补充余额分开呈现，不能将补充余额当作周期额度的一部分。
struct QuotaPlanAmounts: Equatable, Sendable {
    let currency: String
    let total: Decimal
    let used: Decimal
    var supplemental: Decimal? = nil
}

struct QuotaReading: Equatable, Sendable {
    let source: QuotaSource
    let fetchedAt: Date
    var session: QuotaWindow? = nil
    var week: QuotaWindow? = nil
    var monthTotal: QuotaWindow? = nil
    var monthCode: QuotaWindow? = nil
    // 服务商计费周期不一定是自然月。例如 MiMo 可以返回年度套餐。
    var cycle: QuotaWindow? = nil
    var money: QuotaMoney? = nil
    var daily: QuotaWindow? = nil
    var remaining: Int? = nil // 剩余请求、积分或秒数
    var limit: Int? = nil
    var planAmounts: QuotaPlanAmounts? = nil
    // Codex 补充积分独立于订阅窗口，没有货币单位，也不随周额度重置。
    var codexCredits: Decimal? = nil
}

enum QuotaPeriod: String, Codable, CaseIterable { case both, session, week, monthly }
struct QuotaPreferences: Hashable, Codable {
    var sources: [QuotaSource] = []
    var periods: [QuotaSource: QuotaPeriod] = [:]
    var stackedPeriods = false
    static let rotationOptions = [15, 30, 60]
    static let defaultRotationSeconds = 15
    var rotationSeconds = Self.defaultRotationSeconds
    static let refreshOptions = [1, 5, 15, 30, 60]
    static let defaultRefreshMinutes = 15
    var refreshMinutes = Self.defaultRefreshMinutes
    var countdown = false
    var hideMoney = false
    var connections: [QuotaSource: QuotaAccess] = [:]

    // 只有明确启用直连的来源可查询。其他旧配置保留显示偏好，等待用户连接。
    func access(_ source: QuotaSource) -> QuotaAccess {
        connections[source] ?? .unconfigured
    }
}

extension QuotaPreferences {
    // 不认识的来源与周期只跳过对应条目，旧档缺少授权时始终关闭。
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        var seen = Set<QuotaSource>()
        sources = (try values.decodeIfPresent([String].self, forKey: .sources) ?? [])
            .compactMap(QuotaSource.init(rawValue:)).filter { seen.insert($0).inserted }
        let raw = (try? values.decode([String: String].self, forKey: .periods)) ?? [:]
        for (name, key) in raw {
            if let source = QuotaSource(rawValue: name), let period = QuotaPeriod(rawValue: key),
               period != .monthly || source == .kimi || source.isArk {
                periods[source] = period
            }
        }
        stackedPeriods = try values.decodeIfPresent(Bool.self, forKey: .stackedPeriods) ?? false
        let rotation = try values.decodeIfPresent(Int.self, forKey: .rotationSeconds) ?? Self.defaultRotationSeconds
        rotationSeconds = Self.rotationOptions.contains(rotation) ? rotation : 0
        let refresh = try values.decodeIfPresent(Int.self, forKey: .refreshMinutes) ?? Self.defaultRefreshMinutes
        refreshMinutes = Self.refreshOptions.contains(refresh) ? refresh : Self.defaultRefreshMinutes
        countdown = try values.decodeIfPresent(Bool.self, forKey: .countdown) ?? false
        hideMoney = try values.decodeIfPresent(Bool.self, forKey: .hideMoney) ?? false
        if let modes = try? values.decode([String: QuotaAccess].self, forKey: .connections) {
            for (name, mode) in modes {
                if let source = QuotaSource(rawValue: name) {
                    connections[source] = mode
                }
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case sources, periods, stackedPeriods, rotationSeconds, refreshMinutes, countdown, hideMoney, connections
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(sources, forKey: .sources)
        try values.encode(Dictionary(uniqueKeysWithValues: periods.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: .periods)
        try values.encode(stackedPeriods, forKey: .stackedPeriods)
        try values.encode(rotationSeconds, forKey: .rotationSeconds)
        try values.encode(refreshMinutes, forKey: .refreshMinutes)
        try values.encode(countdown, forKey: .countdown)
        try values.encode(hideMoney, forKey: .hideMoney)
        try values.encode(Dictionary(uniqueKeysWithValues: connections.map { ($0.key.rawValue, $0.value.rawValue) }),
                          forKey: .connections)
    }
}

/// 单个来源的内容投影。组合为双格整页时，两个来源共享整页页码。
struct QuotaPage: Equatable {
    let source: QuotaSource?
    let index: Int
    let count: Int
    let preferences: QuotaPreferences
    let reading: QuotaReading?
    let failed: Bool
    let issue: QuotaIssue?
    let loading: Bool
    let retryAt: Date?
    let now: Date

    static func make(preferences: QuotaPreferences, index: Int, readings: [QuotaSource: QuotaReading],
                     errors: Set<QuotaSource> = [], issues: [QuotaSource: QuotaIssue] = [:],
                     loading: Bool = false, retryAt: Date? = nil, now: Date = Date()) -> Self {
        let count = max(1, preferences.sources.count)
        let current = ((index % count) + count) % count
        let source = preferences.sources.isEmpty ? nil : preferences.sources[current]
        var value = source.flatMap { key in readings[key]?.source == key ? readings[key] : nil }
        let issue = source.flatMap { issues[$0] }
        var failed = issue != nil || (source.map { errors.contains($0) } ?? false)
        if let source, var item = value {
            switch preferences.periods[source] ?? .both {
            case .session:
                item.week = nil
                item.monthTotal = nil
                item.monthCode = nil
            case .week:
                // 旧版只看周额度的 Kimi 用户，在服务停发周窗后自动看到当前可用读数。
                if source != .kimi || item.week != nil {
                    item.session = nil
                    item.monthTotal = nil
                    item.monthCode = nil
                }
            case .monthly:
                item.session = nil
                item.week = nil
            case .both: break
            }
            var resets = [item.session, item.week, item.monthTotal, item.monthCode, item.cycle, item.daily].compactMap { $0?.reset }
            if let reset = item.money?.reset { resets.append(reset) }
            if now.timeIntervalSince(item.fetchedAt) > Double(preferences.refreshMinutes) * 120
                || resets.contains(where: { $0 <= now }) {
                failed = true
            }
            value = item
        }
        return Self(source: source, index: current, count: count, preferences: preferences, reading: value,
                    failed: failed, issue: issue, loading: loading, retryAt: retryAt, now: now)
    }
}

/// 单格每页一个来源，双格按设置顺序固定配对；奇数末页保留单个来源。
struct QuotaSpread: Equatable {
    let first: QuotaPage
    let second: QuotaPage?

    var sources: [QuotaSource] { [first.source, second?.source].compactMap { $0 } }

    static func sourcesPerPage(span: Int) -> Int { span >= 2 ? 2 : 1 }

    static func pageCount(sourceCount: Int, span: Int) -> Int {
        let size = sourcesPerPage(span: span)
        return max(1, (max(0, sourceCount) + size - 1) / size)
    }

    static func make(preferences: QuotaPreferences, index: Int, span: Int,
                     readings: [QuotaSource: QuotaReading], errors: Set<QuotaSource> = [],
                     issues: [QuotaSource: QuotaIssue] = [:], loadingSources: Set<QuotaSource> = [],
                     retryDates: [QuotaSource: Date] = [:], now: Date = Date()) -> Self {
        let size = sourcesPerPage(span: span)
        let count = pageCount(sourceCount: preferences.sources.count, span: span)
        let current = ((index % count) + count) % count
        let offset = current * size

        func page(at sourceIndex: Int) -> QuotaPage {
            let source = sourceIndex < preferences.sources.count ? preferences.sources[sourceIndex] : nil
            let value = QuotaPage.make(preferences: preferences, index: sourceIndex, readings: readings,
                                       errors: errors, issues: issues,
                                       loading: source.map { loadingSources.contains($0) } ?? false,
                                       retryAt: source.flatMap { retryDates[$0] }, now: now)
            return QuotaPage(source: value.source, index: current, count: count, preferences: value.preferences,
                             reading: value.reading, failed: value.failed, issue: value.issue,
                             loading: value.loading, retryAt: value.retryAt, now: value.now)
        }

        return Self(first: page(at: offset),
                    second: size == 2 && offset + 1 < preferences.sources.count ? page(at: offset + 1) : nil)
    }
}

extension QuotaReading {
    var hasMonthly: Bool { monthTotal != nil || monthCode != nil }
    var hasLongTerm: Bool { hasMonthly || week != nil }
    var primaryWindow: QuotaWindow? { monthTotal ?? monthCode ?? cycle ?? week ?? daily ?? session }

    /// 仅合并服务端明确返回的同一重置时刻。缺失时不能拿另一个月窗的时间代填。
    var sharedMonthlyReset: Bool {
        guard let reset = monthTotal?.reset else { return false }
        return monthCode?.reset == reset
    }

    /// 同一来源的月总额和代码分项始终在同一侧，切换布局不重查。
    var separatePeriods: (session: Self, longTerm: Self)? {
        guard let session, hasLongTerm else { return nil }
        let short = Self(source: source, fetchedAt: fetchedAt, session: session)
        var long = self
        long.session = nil
        return (short, long)
    }
}
