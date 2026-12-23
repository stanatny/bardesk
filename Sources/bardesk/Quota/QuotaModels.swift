import Foundation

enum QuotaSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case codex, kimi, antigravity, antigravityClaude, zhipu, deepseek, openrouter, huggingface
    var id: String { rawValue }
    var provider: String { self == .antigravityClaude ? "antigravity" : rawValue }
    var title: String {
        switch self {
        case .codex: return "Codex"
        case .kimi: return "Kimi Code"
        case .antigravity, .antigravityClaude: return "Antigravity"
        case .zhipu: return "GLM"
        case .deepseek: return "DeepSeek"
        case .openrouter: return "OpenRouter"
        case .huggingface: return "Hugging Face"
        }
    }
    var subtitle: String {
        switch self {
        case .antigravity: return "Gemini"
        case .antigravityClaude: return "Claude/GPT"
        case .deepseek: return "API"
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
}

struct QuotaReading: Equatable, Sendable {
    let source: QuotaSource
    let fetchedAt: Date
    var session: QuotaWindow? = nil
    var week: QuotaWindow? = nil
    var money: QuotaMoney? = nil
    var daily: QuotaWindow? = nil
    var remaining: Int? = nil // OpenRouter 请求次数或 ZeroGPU 剩余秒数
    var limit: Int? = nil
}

enum QuotaPeriod: String, Codable, CaseIterable { case both, session, week }
struct QuotaPreferences: Hashable, Codable {
    var sources: [QuotaSource] = []
    var periods: [QuotaSource: QuotaPeriod] = [:]
    var stackedPeriods = false
    static let rotationOptions = [15, 30, 60]
    static let defaultRotationSeconds = 15
    var rotationSeconds = Self.defaultRotationSeconds
    var refreshMinutes = 15
    var countdown = false
    var hideMoney = false
    var useLocalHelper = false
    var connections: [QuotaSource: QuotaAccess] = [:]

    // Alpha 1 的显式授权保持原样，新增来源由草稿明确标成待连接。
    func access(_ source: QuotaSource) -> QuotaAccess {
        connections[source] ?? (useLocalHelper ? .helper : .snapshot)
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
            if let source = QuotaSource(rawValue: name) { periods[source] = QuotaPeriod(rawValue: key) }
        }
        stackedPeriods = try values.decodeIfPresent(Bool.self, forKey: .stackedPeriods) ?? false
        let rotation = try values.decodeIfPresent(Int.self, forKey: .rotationSeconds) ?? Self.defaultRotationSeconds
        rotationSeconds = Self.rotationOptions.contains(rotation) ? rotation : 0
        let refresh = try values.decodeIfPresent(Int.self, forKey: .refreshMinutes) ?? 15
        refreshMinutes = [5, 15, 30, 60].contains(refresh) ? refresh : 15
        countdown = try values.decodeIfPresent(Bool.self, forKey: .countdown) ?? false
        hideMoney = try values.decodeIfPresent(Bool.self, forKey: .hideMoney) ?? false
        useLocalHelper = try values.decodeIfPresent(Bool.self, forKey: .useLocalHelper) ?? false
        if values.contains(.connections) {
            let modes = try values.decode([String: String].self, forKey: .connections)
            for (name, mode) in modes {
                if let source = QuotaSource(rawValue: name) {
                    connections[source] = QuotaAccess(rawValue: mode) ?? .unconfigured
                }
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case sources, periods, stackedPeriods, rotationSeconds, refreshMinutes, countdown, hideMoney, useLocalHelper, connections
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
        try values.encode(useLocalHelper, forKey: .useLocalHelper)
        try values.encode(Dictionary(uniqueKeysWithValues: connections.map { ($0.key.rawValue, $0.value.rawValue) }),
                          forKey: .connections)
    }
}

/// 每页只持有一个来源，组件宽度只影响同一来源的周期排布。
struct QuotaPage: Equatable {
    let source: QuotaSource?
    let index: Int
    let count: Int
    let preferences: QuotaPreferences
    let reading: QuotaReading?
    let failed: Bool
    let issue: QuotaIssue?
    let loading: Bool
    let now: Date

    static func make(preferences: QuotaPreferences, index: Int, readings: [QuotaSource: QuotaReading],
                     errors: Set<QuotaSource> = [], issues: [QuotaSource: QuotaIssue] = [:],
                     loading: Bool = false, now: Date = Date()) -> Self {
        let count = max(1, preferences.sources.count)
        let current = ((index % count) + count) % count
        let source = preferences.sources.isEmpty ? nil : preferences.sources[current]
        var value = source.flatMap { key in readings[key]?.source == key ? readings[key] : nil }
        let issue = source.flatMap { issues[$0] }
        var failed = issue != nil || (source.map { errors.contains($0) } ?? false)
        if let source, var item = value {
            switch preferences.periods[source] ?? .both {
            case .session: item.week = nil
            case .week: item.session = nil
            case .both: break
            }
            let resets = [item.session, item.week, item.daily].compactMap { $0?.reset }
            if now.timeIntervalSince(item.fetchedAt) > Double(preferences.refreshMinutes) * 120
                || resets.contains(where: { $0 <= now }) {
                failed = true
            }
            value = item
        }
        return Self(source: source, index: current, count: count, preferences: preferences, reading: value,
                    failed: failed, issue: issue, loading: loading, now: now)
    }
}

extension QuotaReading {
    /// 同源的两个时间窗口各自保留日期、估算标志及剩余值，切换布局不重查。
    var separatePeriods: (session: Self, week: Self)? {
        guard session != nil && week != nil else { return nil }
        var short = self
        short.week = nil
        var long = self
        long.session = nil
        return (short, long)
    }
}
