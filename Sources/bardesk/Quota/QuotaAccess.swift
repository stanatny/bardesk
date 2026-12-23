import Foundation

enum QuotaAccess: String, Codable, Sendable {
    case direct, helper, snapshot, unconfigured
}

extension QuotaSource {
    var needsKey: Bool {
        switch self {
        case .codex, .kimi, .antigravity, .antigravityClaude: return false
        case .zhipu, .deepseek, .openrouter, .huggingface: return true
        }
    }

    var setupURL: URL {
        switch self {
        case .codex: return URL(string: "https://developers.openai.com/codex/cli/")!
        case .kimi: return URL(string: "https://www.kimi.com/code/docs/en/kimi-code-cli/guides/getting-started.html")!
        case .antigravity, .antigravityClaude: return URL(string: "https://antigravity.google/download/")!
        case .zhipu: return URL(string: "https://open.bigmodel.cn/usercenter/proj-mgmt/apikeys")!
        case .deepseek: return URL(string: "https://platform.deepseek.com/api_keys")!
        case .openrouter: return URL(string: "https://openrouter.ai/settings/keys")!
        case .huggingface: return URL(string: "https://huggingface.co/settings/tokens")!
        }
    }
}

enum QuotaIssue: Error, Equatable, Sendable {
    case unconfigured, missingKey, invalidKey, keychain, missingCLI, signIn, network, unavailable
    case invalidResponse, timeout, unsupported, rateLimited, forbidden, helperMissing, snapshotMissing, loginFailed

    func message(_ zh: Bool) -> String {
        switch self {
        case .unconfigured: return zh ? "请在设置中连接来源" : "Connect in Settings"
        case .missingKey: return zh ? "请在设置中填写密钥" : "Add a key in Settings"
        case .invalidKey: return zh ? "请检查密钥是否有效" : "Check your key"
        case .keychain: return zh ? "请重新授权钥匙串" : "Allow Keychain access"
        case .missingCLI: return zh ? "请安装官方命令行工具" : "Install the official CLI"
        case .signIn: return zh ? "请重新登录账号" : "Sign in again"
        case .network: return zh ? "请检查网络连接" : "Check your connection"
        case .unavailable: return zh ? "未获取到额度，请检查连接" : "Check source connection"
        case .invalidResponse: return zh ? "未识别额度数据" : "Unexpected quota data"
        case .timeout: return zh ? "查询超时，请稍后重试" : "Timed out. Retry later"
        case .unsupported: return zh ? "该来源不支持直连" : "Direct access unsupported"
        case .rateLimited: return zh ? "查询过于频繁，请稍后重试" : "Rate limited. Retry later"
        case .forbidden: return zh ? "请检查账号查询权限" : "Check account permissions"
        case .helperMissing: return zh ? "未找到辅助工具，请改用直连" : "Helper missing. Try direct"
        case .snapshotMissing: return zh ? "请检查本地快照" : "Check local snapshot"
        case .loginFailed: return zh ? "无法打开终端，请手动登录" : "Open Terminal to sign in"
        }
    }

    var keepLastReading: Bool {
        switch self {
        case .network, .timeout, .rateLimited, .unavailable, .invalidResponse, .snapshotMissing: return true
        default: return false
        }
    }
}

struct QuotaBatch: Sendable {
    var readings: [QuotaSource: QuotaReading] = [:]
    var issues: [QuotaSource: QuotaIssue] = [:]
}

/// 每个来源只走所选通道。两个 Antigravity 模型组共用一次查询，不向其他通道重试。
enum QuotaRouter {
    typealias Read = @Sendable (QuotaAccess, [QuotaSource]) async throws -> [QuotaSource: QuotaReading]
    private enum Group: Hashable { case local(QuotaAccess), provider(String) }

    static func fetch(_ prefs: QuotaPreferences, read: Read? = nil) async -> QuotaBatch {
        let groups = Dictionary(grouping: prefs.sources) { source -> Group in
            let mode = prefs.access(source)
            return mode == .direct ? .provider(source.provider) : .local(mode)
        }
        return await withTaskGroup(of: QuotaBatch.self) { group in
            for sources in groups.values {
                guard let first = sources.first else { continue }
                let mode = prefs.access(first)
                group.addTask {
                    var batch = QuotaBatch()
                    do {
                        guard mode != .unconfigured else { throw QuotaIssue.unconfigured }
                        let values: [QuotaSource: QuotaReading]
                        if let read { values = try await read(mode, sources) }
                        else { values = try await query(mode, sources) }
                        for source in sources {
                            if let value = values[source], value.source == source { batch.readings[source] = value }
                            else { batch.issues[source] = mode == .snapshot ? .snapshotMissing : .unavailable }
                        }
                    } catch {
                        for source in sources { batch.issues[source] = error as? QuotaIssue ?? .unavailable }
                    }
                    return batch
                }
            }
            var batch = QuotaBatch()
            for await part in group {
                batch.readings.merge(part.readings) { _, new in new }
                batch.issues.merge(part.issues) { _, new in new }
            }
            return batch
        }
    }

    static func query(_ mode: QuotaAccess, _ sources: [QuotaSource], candidate: String? = nil,
                      verifying: Bool = false) async throws -> [QuotaSource: QuotaReading] {
        guard let source = sources.first else { return [:] }
        switch mode {
        case .unconfigured: throw QuotaIssue.unconfigured
        case .helper, .snapshot:
            if mode == .helper && !QuotaConnection.helperInstalled { throw QuotaIssue.helperMissing }
            do { return try QuotaConnection.read(sources: sources, useLocalHelper: mode == .helper) }
            catch { throw mode == .snapshot ? QuotaIssue.snapshotMissing : QuotaIssue.unavailable }
        case .direct:
            guard source.needsKey else { return try QuotaCLI.read(source) }
            let key = try candidate ?? (verifying ? QuotaKeychain.readForVerification(source) : QuotaKeychain.read(source))
            guard let key else { throw QuotaIssue.missingKey }
            return [source: try await QuotaAPI.read(source, key: key)]
        }
    }
}
