import Foundation
import Testing
@testable import bardesk

@MainActor
@Suite("AI 额度来源接入")
struct QuotaSetupTests {
    private func makeDraft() -> QuotaDraft {
        QuotaDraft(identity: .init(displayID: 12, uuid: "draft"), profile: DisplayProfile())
    }

    @Test("升级保留离线模式和既有辅助工具授权，未知连接不联网")
    func migration() throws {
        let old = try JSONDecoder().decode(QuotaPreferences.self, from: Data(#"{"sources":["kimi","codex"]}"#.utf8))
        #expect(old.access(.kimi) == .snapshot)
        let mixed = try JSONDecoder().decode(QuotaPreferences.self, from: Data(
            #"{"sources":["kimi","codex","zhipu"],"useLocalHelper":true,"connections":{"codex":"direct","zhipu":"future"}}"#.utf8))
        #expect(mixed.access(.kimi) == .helper)
        #expect(mixed.access(.codex) == .direct)
        #expect(mixed.access(.zhipu) == .unconfigured)
        #expect(try JSONDecoder().decode(QuotaPreferences.self, from: JSONEncoder().encode(mixed)) == mixed)
    }

    @Test("新勾选的来源不会沿用旧授权或发出查询，移除后添加也要确认")
    func noImplicitRead() async {
        let draft = makeDraft()
        draft.preferences.useLocalHelper = true
        draft.select(.kimi, enabled: true)
        draft.connected(.kimi, via: .direct)
        draft.select(.kimi, enabled: false)
        draft.select(.kimi, enabled: true)
        #expect(draft.pending == [.kimi])
        #expect(draft.verified.isEmpty)
        let batch = await QuotaRouter.fetch(draft.preferences) { _,_ in Issue.record("Unexpected query"); return [:] }
        #expect(batch.issues[.kimi] == .unconfigured)
    }

    @Test("单个来源失败不影响其他通道，模型组共用一次请求，丢弃未选中读数")
    func queryGroups() async {
        let prefs = QuotaPreferences(sources:[.codex,.antigravityClaude,.antigravity,.deepseek,.kimi],
                                     connections:[.codex:.helper,.antigravityClaude:.direct,.antigravity:.direct,.kimi:.direct])
        let result = await QuotaRouter.fetch(prefs) { mode, sources in
            switch mode {
            case .helper:
                #expect(sources == [.codex])
                return [.codex:.init(source:.codex, fetchedAt:Date()),.zhipu:.init(source:.zhipu,fetchedAt:Date())]
            case .direct:
                if sources == [.kimi] { throw QuotaIssue.signIn }
                #expect(sources == [.antigravityClaude,.antigravity])
                return [.antigravityClaude:.init(source:.antigravityClaude,fetchedAt:Date()),
                        .antigravity:.init(source:.antigravity,fetchedAt:Date())]
            case .snapshot:
                #expect(sources == [.deepseek])
                return [:]
            default: Issue.record("Unexpected access"); return [:]
            }
        }
        #expect(result.issues == [.kimi:.signIn, .deepseek:.snapshotMissing])
        #expect(Set(result.readings.keys) == [.codex,.antigravity,.antigravityClaude])
        #expect(!QuotaIssue.signIn.keepLastReading && !QuotaIssue.invalidKey.keepLastReading)
        #expect(QuotaIssue.timeout.keepLastReading)
    }

    @Test("只有服务端确认的密钥可以存入钥匙串，取消或选择来源不会写入")
    func verifyAndErase() async throws {
        let draft = makeDraft()
        draft.select(.deepseek, enabled: true)
        let model = QuotaSetup(source: .deepseek, mode: .unconfigured)
        model.key = " dummy-key "
        await model.verify(draft, query: { _,_,_,_ in throw QuotaIssue.invalidKey },
                           save: { _,_ in Issue.record("Saved unverified key") })
        #expect(model.issue == .invalidKey && !model.verified && !model.saved)
        #expect(draft.pending == [.deepseek])
        await model.verify(draft, query: { _,_,_,_ in [:] }, save: { _,_ in Issue.record("Saved missing reading") })
        #expect(!model.verified)
        await model.verify(draft, query: { mode,sources,key,explicit in
            #expect(mode == .direct && sources == [.deepseek] && key == "dummy-key" && explicit)
            return [.deepseek: .init(source:.deepseek, fetchedAt:Date(),money:.init(currency:"CNY",total:0))]
        }, save: { key,source in
            #expect(key == "dummy-key" && source == .deepseek)
        })
        #expect(draft.pending.isEmpty && model.key.isEmpty && model.saved && model.verified)
        #expect(draft.preferences.access(.deepseek) == .direct)
        let data = try JSONEncoder().encode(draft.preferences)
        #expect(!String(decoding:data,as:UTF8.self).contains("dummy-key"))
        await model.remove(draft, erase:{ source in #expect(source == .deepseek) })
        #expect(!model.saved && !model.verified && draft.pending == [.deepseek])
    }

    @Test("账户登录只使用固定参数，不允许 API 服务启动终端")
    func login() throws {
        let url = URL(fileURLWithPath: "/tmp/who's/cli")
        let script = try QuotaLogin.script(url,source:.kimi)
        #expect(script.contains("exec '/tmp/who'\\''s/cli' login"))
        #expect(throws: QuotaIssue.unsupported) { try QuotaLogin.script(url,source:.deepseek) }
    }
}
