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

struct QuotaWindow: Equatable, Sendable, Codable {
    let percent: Double
    var reset: Date? = nil
    var inactive = false
    var approximate = false
}

struct QuotaMoney: Equatable, Sendable, Codable {
    let currency: String
    let total: Decimal
    var paid: Decimal? = nil
    var granted: Decimal? = nil
    var available: Bool? = nil
    var reset: Date? = nil
}

/// 套餐额度和补充余额分开呈现，不能将补充余额当作周期额度的一部分。
struct QuotaPlanAmounts: Equatable, Sendable, Codable {
    let currency: String
    let total: Decimal
    let used: Decimal
    var supplemental: Decimal? = nil
}

struct QuotaReading: Equatable, Sendable, Codable {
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

enum QuotaCategory: CaseIterable {
    case account, plan, balance, metered
}

extension QuotaSource {
    var needsKey: Bool { category != .account }

    var category: QuotaCategory {
        switch self {
        case .codex, .kimi, .claude, .antigravity, .antigravityClaude, .copilot,
             .arkCoding, .arkAgent, .tencent, .tencentHY, .traeX: return .account
        case .zhipu, .zai, .minimax, .minimaxGlobal, .mimoPlan: return .plan
        case .deepseek, .moonshot, .moonshotGlobal, .mimo, .vercel, .openrouterBudget: return .balance
        case .tavily, .elevenlabs, .openrouter, .huggingface: return .metered
        }
    }

    func displayName(_ zh: Bool) -> String {
        switch self {
        case .traeX: return "TraeX · Agent Plan"
        case .claude: return zh ? "Claude Code · 状态栏" : "Claude Code · Status line"
        case .zhipu: return zh ? "智谱 GLM · 中国站" : "GLM · China"
        case .zai: return zh ? "Z.ai GLM · 国际站" : "Z.ai GLM · Global"
        case .moonshot, .minimax: return title + (zh ? " · 中国站" : " · China")
        case .moonshotGlobal, .minimaxGlobal: return title + (zh ? " · 国际站" : " · Global")
        case .arkCoding, .arkAgent: return (zh ? "火山方舟" : "Volcengine Ark") + " · " + subtitle
        case .tencent: return zh ? "腾讯云 · 通用 Token Plan" : "Tencent · Token Plan"
        case .tencentHY: return zh ? "腾讯云 · 混元 Token Plan" : "Tencent · HY Token Plan"
        case .mimoPlan, .mimo: return (zh ? "小米 MiMo" : "Xiaomi MiMo") + " · " + subtitle
        case .openrouterBudget: return zh ? "OpenRouter · 密钥预算" : "OpenRouter · Key budget"
        default: return subtitle == "AI" ? title : title + " · " + subtitle
        }
    }
}

enum QuotaIssue: String, Codable, Error, Equatable, Sendable {
    case accountMismatch
    case noQuota, cliConfig, noBudget, unconfigured, missingKey, invalidKey, keychain, missingCLI, invalidCLI, signIn, network, unavailable
    case invalidResponse, timeout, unsupported, rateLimited, forbidden, loginFailed, waitingForClaude
}

enum QuotaDate {
    static func parse(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        let parser = ISO8601DateFormatter()
        if let date = parser.date(from: text) { return date }
        parser.formatOptions.insert(.withFractionalSeconds)
        return parser.date(from: text)
    }
}
