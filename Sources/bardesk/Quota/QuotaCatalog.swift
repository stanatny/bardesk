import Foundation

/// 按连接方式分组。只负责列出可连接来源，不读任何客户端或钥匙串。
enum QuotaCategory: CaseIterable {
    case account, plan, balance, metered

    func label(_ zh: Bool) -> String {
        switch self {
        case .account: return zh ? "账号与本机工具" : "Accounts and local tools"
        case .plan: return zh ? "订阅密钥" : "Plan keys"
        case .balance: return zh ? "API 余额与预算" : "Balances and budgets"
        case .metered: return zh ? "次数、积分与字符" : "Requests, credits and characters"
        }
    }
}

extension QuotaSource {
    var isTencent: Bool { self == .tencent || self == .tencentHY }
    var isArk: Bool { self == .arkCoding || self == .arkAgent }
    var isTrae: Bool { self == .traeX }

    var category: QuotaCategory {
        switch self {
        case .codex, .kimi, .claude, .antigravity, .antigravityClaude, .copilot,
             .arkCoding, .arkAgent, .tencent, .tencentHY, .traeX: return .account
        case .zhipu, .zai, .minimax, .minimaxGlobal, .mimoPlan: return .plan
        case .deepseek, .moonshot, .moonshotGlobal, .mimo, .vercel, .openrouterBudget: return .balance
        case .tavily, .elevenlabs, .openrouter, .huggingface: return .metered
        }
    }

    func countUnit(_ zh: Bool) -> String {
        switch self {
        case .huggingface: return zh ? "秒" : "Seconds"
        case .openrouter: return zh ? "请求次数" : "Requests"
        case .elevenlabs: return zh ? "字符" : "Characters"
        default: return zh ? "积分" : "Credits"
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

    func metric(_ zh: Bool) -> String? {
        switch self {
        case .traeX: return zh ? "基础额度" : "Base allowance"
        case .copilot: return zh ? "月额度" : "Monthly"
        case .tencent, .tencentHY: return zh ? "套餐总额度" : "Plan total"
        case .mimoPlan, .tavily: return zh ? "本期积分" : "Plan credits"
        case .elevenlabs: return zh ? "本期字符" : "Characters"
        case .openrouter: return zh ? "每日请求" : "Daily requests"
        case .openrouterBudget: return zh ? "剩余预算" : "Budget left"
        case .huggingface: return zh ? "剩余秒数" : "Seconds left"
        case .vercel: return zh ? "团队余额" : "Team balance"
        case .deepseek, .moonshot, .moonshotGlobal, .mimo: return zh ? "余额" : "Balance"
        default: return nil
        }
    }

    private var aliases: String {
        switch self {
        case .traeX: return "TRAE traecli 字节 员工 Agent Plan"
        case .codex: return "OpenAI ChatGPT"
        case .claude: return "Anthropic"
        case .kimi, .moonshot, .moonshotGlobal: return "Kimi Moonshot 月之暗面"
        case .antigravity, .antigravityClaude: return "Google"
        case .arkAgent, .arkCoding: return "豆包 Doubao 字节跳动"
        case .tencent, .tencentHY: return "TokenHub"
        case .zai, .zhipu: return "Zhipu 智谱"
        case .deepseek: return "深度求索"
        default: return ""
        }
    }

    func matches(_ term: String) -> Bool {
        let fields = [displayName(true), displayName(false), aliases, category.label(true), category.label(false), command, metric(true), metric(false)]
        let text = fields.compactMap { $0 }.joined(separator: " ")
        return term.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedCaseInsensitiveContains(String($0)) }
    }
}

/// 官网入口没有 QuotaSource 标识，不能添加为表盘，也不会参与联网刷新或凭据存取。
struct QuotaWebsite: Identifiable {
    let name: String
    let url: URL
    let keywords: String
    var id: String { url.absoluteString }

    init(_ name: String, _ url: String, _ keywords: String = "") {
        self.name = name
        self.url = URL(string: url)!
        self.keywords = keywords
    }

    func matches(_ term: String) -> Bool {
        term.split(whereSeparator: \.isWhitespace).allSatisfy { (name + " " + keywords).localizedCaseInsensitiveContains(String($0)) }
    }

    static let all = [
        Self("OpenAI API", "https://platform.openai.com/usage", "GPT"),
        Self("Anthropic API", "https://platform.claude.com/usage", "Claude"),
        Self("Google Gemini API", "https://aistudio.google.com/usage", "AI Studio"),
        Self("Cursor", "https://cursor.com/dashboard?tab=usage"),
        Self("Qwen · Token Plan", "https://bailian.console.aliyun.com/cn-beijing/subscription/token-plan/personal/usage-detail", "阿里云 百炼 千问 通义 Alibaba"),
        Self("SiliconFlow", "https://cloud.siliconflow.cn/expensebill", "硅基流动"),
        Self("xAI · Grok", "https://console.x.ai/"),
        Self("Mistral", "https://console.mistral.ai/"),
        Self("Groq", "https://console.groq.com/dashboard/usage"),
        Self("Perplexity", "https://console.perplexity.ai/"),
        Self("Together AI", "https://api.together.ai/"),
        Self("Fireworks AI", "https://app.fireworks.ai/account/billing")
    ]
}
