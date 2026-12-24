import Foundation

enum QuotaAccess: String, Codable, Sendable {
    case direct, unconfigured

    init(from decoder: Decoder) throws {
        let raw = try? decoder.singleValueContainer().decode(String.self)
        self = raw == Self.direct.rawValue ? .direct : .unconfigured
    }
}

extension QuotaSource {
    var needsKey: Bool { category != .account }

    var setupURL: URL {
        switch self {
        case .traeX: return URL(string: "https://www.trae.cn/")!
        case .codex: return URL(string: "https://developers.openai.com/codex/cli/")!
        case .kimi: return URL(string: "https://www.kimi.com/code/docs/en/kimi-code-cli/guides/getting-started.html")!
        case .antigravity, .antigravityClaude: return URL(string: "https://antigravity.google/download/")!
        case .claude: return URL(string: "https://code.claude.com/docs/en/statusline")!
        case .minimax: return URL(string: "https://platform.minimax.cn/console/plan")!
        case .minimaxGlobal: return URL(string: "https://platform.minimax.io/console/plan")!
        case .zhipu: return URL(string: "https://open.bigmodel.cn/usercenter/proj-mgmt/apikeys")!
        case .deepseek: return URL(string: "https://platform.deepseek.com/api_keys")!
        case .tencent, .tencentHY: return URL(string: "https://cloud.tencent.com/document/product/440/34012")!
        case .arkCoding, .arkAgent: return URL(string: "https://github.com/volcengine/ark-cli")!
        case .copilot: return URL(string: "https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/install-copilot-cli")!
        case .zai: return URL(string: "https://z.ai/manage-apikey/apikey-list")!
        case .moonshot: return URL(string: "https://platform.kimi.com/console/api-keys")!
        case .moonshotGlobal: return URL(string: "https://platform.kimi.ai/console/api-keys")!
        case .mimoPlan: return URL(string: "https://mimo.mi.com/platform/console/plan-manage")!
        case .mimo: return URL(string: "https://mimo.mi.com/platform/console/api-keys")!
        case .vercel: return URL(string: "https://vercel.com/d?title=AI+Gateway+API+Keys&to=%2F%5Bteam%5D%2F~%2Fai-gateway%2Fapi-keys%3FshowCreateKeyModal%3Dtrue")!
        case .tavily: return URL(string: "https://app.tavily.com/")!
        case .elevenlabs: return URL(string: "https://elevenlabs.io/app/developers/api-keys")!
        case .openrouter, .openrouterBudget: return URL(string: "https://openrouter.ai/settings/keys")!
        case .huggingface: return URL(string: "https://huggingface.co/settings/tokens")!
        }
    }
}

enum QuotaIssue: Error, Equatable, Sendable {
    case accountMismatch
    case noQuota, cliConfig, noBudget, unconfigured, missingKey, invalidKey, keychain, missingCLI, invalidCLI, signIn, network, unavailable
    case invalidResponse, timeout, unsupported, rateLimited, forbidden, loginFailed, waitingForClaude

    func message(_ zh: Bool) -> String {
        switch self {
        case .accountMismatch: return zh ? "请使用 TraeX 员工账号登录" : "Sign in with a TraeX employee account"
        case .noQuota: return zh ? "该账号没有可显示的额度" : "No applicable quota"
        case .cliConfig: return zh ? "请检查命令行工具配置" : "Check your CLI configuration"
        case .noBudget: return zh ? "此密钥未设置预算上限" : "No spending limit on this key"
        case .waitingForClaude: return zh ? "等待 Claude Code 更新" : "Waiting for Claude Code"
        case .unconfigured: return zh ? "请在设置中连接来源" : "Connect in Settings"
        case .missingKey: return zh ? "请在设置中填写密钥" : "Add a key in Settings"
        case .invalidKey: return zh ? "请检查密钥是否有效" : "Check your key"
        case .keychain: return zh ? "请重新授权钥匙串" : "Allow Keychain access"
        case .missingCLI: return zh ? "请在设置中选择命令行工具" : "Locate the CLI in Settings"
        case .invalidCLI: return zh ? "位置无效，请选择可信的可执行文件或所在文件夹" : "Select a trusted executable or its folder"
        case .signIn: return zh ? "请重新登录账号" : "Sign in again"
        case .network: return zh ? "请检查网络连接" : "Check your connection"
        case .unavailable: return zh ? "未获取到额度，请检查连接" : "Check source connection"
        case .invalidResponse: return zh ? "未识别额度数据" : "Unexpected quota data"
        case .timeout: return zh ? "查询超时，请稍后重试" : "Timed out. Retry later"
        case .unsupported: return zh ? "该来源不支持直连" : "Direct access unsupported"
        case .rateLimited: return zh ? "查询过于频繁，请稍后重试" : "Rate limited. Retry later"
        case .forbidden: return zh ? "请检查账号查询权限" : "Check account permissions"
        case .loginFailed: return zh ? "无法打开终端，请手动登录" : "Open Terminal to sign in"
        }
    }

    var keepLastReading: Bool {
        switch self {
        case .network, .timeout, .rateLimited, .unavailable, .invalidResponse: return true
        default: return false
        }
    }
}

struct QuotaBatch: Sendable {
    var readings: [QuotaSource: QuotaReading] = [:]
    var issues: [QuotaSource: QuotaIssue] = [:]
}

/// 先过滤未授权的来源再按服务合并，避免共享账号的模型组互相继承授权。
enum QuotaRouter {
    typealias Read = @Sendable ([QuotaSource]) async throws -> [QuotaSource: QuotaReading]

    static func fetch(_ prefs: QuotaPreferences, read: Read? = nil) async -> QuotaBatch {
        var result = QuotaBatch()
        let connected = prefs.sources.filter { prefs.access($0) == .direct }
        for source in prefs.sources where prefs.access(source) == .unconfigured {
            result.issues[source] = .unconfigured
        }
        let groups = Dictionary(grouping: connected, by: \.provider)
        await withTaskGroup(of: QuotaBatch.self) { group in
            for sources in groups.values {
                guard let first = sources.first else { continue }
                group.addTask {
                    var batch = QuotaBatch()
                    do {
                        let values: [QuotaSource: QuotaReading]
                        if let read { values = try await read(sources) }
                        else { values = try await query(first) }
                        for source in sources {
                            if let value = values[source], value.source == source { batch.readings[source] = value }
                            else { batch.issues[source] = .unavailable }
                        }
                    } catch {
                        for source in sources { batch.issues[source] = error as? QuotaIssue ?? .unavailable }
                    }
                    return batch
                }
            }
            for await part in group {
                result.readings.merge(part.readings) { _, new in new }
                result.issues.merge(part.issues) { _, new in new }
            }
        }
        return result
    }

    static func query(_ source: QuotaSource, candidate: String? = nil,
                      verifying: Bool = false, cli: URL? = nil) async throws -> [QuotaSource: QuotaReading] {
        if source == .claude { return [.claude: try QuotaClaude().read()] }
        guard source.needsKey else { return try QuotaCLI.read(source, using: cli) }
        let key = try candidate ?? (verifying ? QuotaKeychain.readForVerification(source) : QuotaKeychain.read(source))
        guard let key else { throw QuotaIssue.missingKey }
        return [source: try await QuotaAPI.read(source, key: key)]
    }
}
