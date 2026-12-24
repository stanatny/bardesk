import Foundation
import Testing
@testable import bardesk

@MainActor
@Suite("AI 额度来源接入")
struct QuotaSetupTests {
    private func makeDraft() -> QuotaDraft {
        QuotaDraft(identity: .init(displayID: 12, uuid: "draft"), profile: DisplayProfile())
    }

    @Test("缺少单项授权的旧档应提示重新连接，不发送任何查询", arguments: [
        #"{"sources":["kimi","codex"]}"#,
        #"{"sources":["kimi","codex"],"useLocalHelper":true}"#,
        #"{"sources":["kimi","codex"],"useLocalHelper":false}"#,
        #"{"sources":["kimi","codex"],"connections":{"kimi":"helper","codex":"snapshot"}}"#,
        #"{"sources":["kimi","codex"],"connections":{"kimi":true,"codex":null}}"#,
        #"{"sources":["kimi","codex"],"connections":[]}"#
    ])
    func pendingMigration(_ json: String) async throws {
        let prefs = try JSONDecoder().decode(QuotaPreferences.self, from: Data(json.utf8))
        let draft = makeDraft()
        draft.preferences = prefs
        #expect(draft.pending == [.kimi, .codex])
        let batch = await QuotaRouter.fetch(prefs) { _ in
            Issue.record("Unexpected query")
            return [:]
        }
        #expect(batch.readings.isEmpty)
        #expect(batch.issues == [.kimi: .unconfigured, .codex: .unconfigured])
    }

    @Test("混合旧档只访问原有直连来源，保留展示偏好，重存后清除旧授权")
    func mixedMigration() async throws {
        let json = """
            {"sources":["kimi","antigravityClaude","antigravity","codex","deepseek","zhipu"],
             "useLocalHelper":true,"periods":{"kimi":"week","codex":"session"},"rotationSeconds":30,
             "countdown":true,"hideMoney":true,"refreshMinutes":60,"stackedPeriods":true,
             "connections":{"kimi":"helper","antigravityClaude":"snapshot","antigravity":"direct",
                            "deepseek":"direct","zhipu":"future"}}
            """
        let prefs = try JSONDecoder().decode(QuotaPreferences.self, from: Data(json.utf8))
        #expect(prefs.sources == [.kimi, .antigravityClaude, .antigravity, .codex, .deepseek, .zhipu])
        #expect(prefs.periods == [.kimi: .week, .codex: .session])
        #expect(prefs.rotationSeconds == 30 && prefs.refreshMinutes == 60)
        #expect(prefs.countdown && prefs.hideMoney && prefs.stackedPeriods)
        let encoded = try JSONEncoder().encode(prefs)
        let text = String(decoding: encoded, as: UTF8.self)
        for removed in ["useLocalHelper", "helper", "snapshot", "future"] {
            #expect(!text.contains(removed))
        }
        let restored = try JSONDecoder().decode(QuotaPreferences.self, from: encoded)
        #expect(restored == prefs)
        let batch = await QuotaRouter.fetch(restored) { sources in
            if sources == [.deepseek] { return [.deepseek: .init(source: .deepseek, fetchedAt: Date())] }
            #expect(sources == [.antigravity])
            // 共享服务即使返回第二组数据，也必须丢弃未获直连授权的读数。
            return [.antigravity: .init(source: .antigravity, fetchedAt: Date()),
                    .antigravityClaude: .init(source: .antigravityClaude, fetchedAt: Date())]
        }
        #expect(Set(batch.readings.keys) == [.antigravity, .deepseek])
        #expect(batch.issues == [.kimi: .unconfigured, .antigravityClaude: .unconfigured,
                                 .codex: .unconfigured, .zhipu: .unconfigured])
    }

    @Test("新勾选的来源不会沿用旧授权或发出查询，移除后添加也要确认")
    func noImplicitRead() async {
        let draft = makeDraft()
        draft.select(.kimi, enabled: true)
        draft.connected(.kimi, via: .direct)
        draft.select(.kimi, enabled: false)
        draft.select(.kimi, enabled: true)
        #expect(draft.pending == [.kimi])
        #expect(draft.verified.isEmpty)
        let batch = await QuotaRouter.fetch(draft.preferences) { _ in Issue.record("Unexpected query"); return [:] }
        #expect(batch.issues[.kimi] == .unconfigured)
    }

    @Test("单个来源失败不影响其他直连来源，模型组共用一次请求，丢弃未选中读数")
    func queryGroups() async {
        let prefs = QuotaPreferences(sources: [.codex, .antigravityClaude, .antigravity, .deepseek, .kimi],
                                     connections: [.codex: .direct, .antigravityClaude: .direct,
                                                   .antigravity: .direct, .deepseek: .direct, .kimi: .direct])
        let result = await QuotaRouter.fetch(prefs) { sources in
            if sources == [.kimi] { throw QuotaIssue.signIn }
            if sources == [.deepseek] { return [:] }
            if sources == [.codex] {
                return [.codex: .init(source: .codex, fetchedAt: Date()), .zhipu: .init(source: .zhipu, fetchedAt: Date())]
            }
            #expect(sources == [.antigravityClaude, .antigravity])
            return [.antigravityClaude: .init(source: .antigravityClaude, fetchedAt: Date()),
                    .antigravity: .init(source: .antigravity, fetchedAt: Date())]
        }
        #expect(result.issues == [.kimi: .signIn, .deepseek: .unavailable])
        #expect(Set(result.readings.keys) == [.codex, .antigravity, .antigravityClaude])
        #expect(!QuotaIssue.signIn.keepLastReading && !QuotaIssue.invalidKey.keepLastReading)
        #expect(QuotaIssue.timeout.keepLastReading)
    }

    @Test("只有服务端确认的密钥可以存入钥匙串，取消或选择来源不会写入")
    func verifyAndErase() async throws {
        let draft = makeDraft()
        draft.select(.deepseek, enabled: true)
        let model = QuotaSetup(source: .deepseek)
        model.key = " dummy-key "
        await model.verify(draft, query: { _, _, _ in throw QuotaIssue.invalidKey },
                           save: { _,_ in Issue.record("Saved unverified key") })
        #expect(model.issue == .invalidKey && !model.verified && !model.saved)
        #expect(draft.pending == [.deepseek])
        await model.verify(draft, query: { _, _, _ in [:] }, save: { _,_ in Issue.record("Saved missing reading") })
        #expect(!model.verified)
        await model.verify(draft, query: { source, key, cli in
            #expect(source == .deepseek && key == "dummy-key" && cli == nil)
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
