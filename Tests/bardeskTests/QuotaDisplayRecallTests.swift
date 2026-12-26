import Foundation
import Testing
@testable import bardesk

@MainActor
@Suite("跨屏复用已连接来源")
struct QuotaDisplayRecallTests {
    private let a = DisplaySelectionIdentity(displayID: 10, uuid: "A")
    private let b = DisplaySelectionIdentity(displayID: 20, uuid: "B")
    private let original = QuotaPreferences(sources: [.codex, .kimi, .deepseek], periods: [.kimi: .monthly],
                                            stackedPeriods: true, rotationSeconds: 30, refreshMinutes: 5,
                                            hideMoney: true, connections: [.codex: .direct, .kimi: .direct, .deepseek: .direct])

    @Test("旧版屏幕已保存的连接可在新屏草稿中复用，取消不启用，保存后同步来源并保留本屏布局")
    func recall() throws {
        let suite = "bardesk.tests.recall.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var first = DisplayProfile()
        first.quota = original
        first.enableWidget(.aiQuota, layout: .regular)
        first.widgetSpans[.aiQuota] = 1
        defaults.set(try JSONEncoder().encode(first), forKey: "display.profile.A")
        let store = DisplayProfileStore(defaults: defaults)
        store.remember(a)
        store.remember(b, inheritIfNew: true)
        var second = store.profile(for: 20)
        let draft = QuotaDraft(identity: b, profile: second, store: store)
        #expect(draft.preferences.sources == original.sources)
        #expect(draft.preferences.periods == original.periods)
        #expect(draft.preferences.hideMoney && draft.preferences.refreshMinutes == 5)
        #expect(!draft.preferences.stackedPeriods && draft.span == 2)
        #expect(draft.pending.isEmpty && draft.verified.isEmpty)
        #expect(store.profile(for: 20).quota.sources.isEmpty)
        #expect(!store.profile(for: 20).enabledWidgets.contains(.aiQuota))
        draft.select(.kimi, enabled: false)
        draft.preferences.hideMoney = false
        draft.move(.deepseek, by: -1)
        draft.preferences.refreshMinutes = 30
        draft.preferences.rotationSeconds = 60
        draft.preferences.periods[.codex] = .week
        draft.preferences.countdown = true
        #expect(store.profile(for: 10).quota == original)
        draft.saveSelection()
        draft.apply(to: &second, layout: .regular)
        store.save(second, for: 20)
        let reopened = DisplayProfileStore(defaults: defaults)
        reopened.remember(.init(displayID: 11, uuid: "A"))
        let restored = reopened.profile(for: 11)
        #expect(restored.quota.sources == [.deepseek, .codex])
        #expect(restored.quota.hideMoney && restored.quota.stackedPeriods)
        #expect(restored.widgetSpans[.aiQuota] == 1)
        #expect(restored.quota.refreshMinutes == 30 && restored.quota.rotationSeconds == 60)
        #expect(restored.quota.periods[.codex] == .week && restored.quota.countdown)
        #expect(restored.quota.access(.kimi) == .unconfigured)
        reopened.remember(b)
        let edit = QuotaDraft(identity: b, profile: reopened.profile(for: 20), store: reopened)
        #expect(edit.preferences.sources == [.deepseek, .codex])
        #expect(!edit.preferences.hideMoney)
        edit.select(.kimi, enabled: true)
        #expect(edit.preferences.access(.kimi) == .direct)
        #expect(edit.preferences.periods[.kimi] == .monthly)
        edit.select(.zhipu, enabled: true)
        #expect(edit.pending == [.zhipu])
    }

    @Test("已配置屏幕共用原来的查询清单，未授权来源不会自动接入")
    func partialSelection() throws {
        let suite = "bardesk.tests.pending.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayProfileStore(defaults: defaults)
        store.remember(a)
        var profile = DisplayProfile()
        profile.quota = original
        store.save(profile, for: 10)
        store.remember(b)
        var local = DisplayProfile()
        local.quota = QuotaPreferences(sources: [.kimi, .zhipu], periods: [.kimi: .session])
        store.save(local, for: 20)
        let draft = QuotaDraft(identity: b, profile: local, store: store)
        #expect(draft.preferences.sources == original.sources)
        #expect(draft.pending.isEmpty)
        #expect(draft.preferences.periods[.kimi] == .monthly)
        #expect(store.profile(for: 20).quota.access(.kimi) == .direct)
        #expect(!draft.isConnected(.zhipu))
    }

    @Test("删除密钥失败不变，成功后旧屏快照不能恢复连接，重新验证后可再次选用")
    func revocation() async throws {
        let suite = "bardesk.tests.revoke.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayProfileStore(defaults: defaults)
        store.remember(a)
        var profile = DisplayProfile()
        profile.quota = original
        store.save(profile, for: 10)
        store.remember(b)
        let draft = QuotaDraft(identity: b, profile: DisplayProfile(), store: store)
        let setup = QuotaSetup(source: .deepseek)
        await setup.inspect { _ in true }
        await setup.remove(draft) { _ in throw QuotaIssue.keychain }
        #expect(draft.isConnected(.deepseek))
        await setup.remove(draft) { _ in }
        #expect(!draft.isConnected(.deepseek))
        store.remember(a)
        #expect(store.profile(for: 10).quota.access(.deepseek) == .unconfigured)
        profile.scale = 1.1
        store.save(profile, for: 10)
        let reopened = DisplayProfileStore(defaults: defaults)
        let edit = QuotaDraft(identity: a, profile: reopened.profile(for: 10), store: reopened)
        #expect(edit.pending == [.deepseek])
        #expect(!edit.isConnected(.deepseek))
        edit.connected(.deepseek, via: .direct)
        let other = QuotaDraft(identity: b, profile: DisplayProfile(), store: reopened)
        #expect(other.isConnected(.deepseek))
        #expect(other.preferences.refreshMinutes == 5)
        #expect(other.preferences.periods[.kimi] == .monthly)
    }

    @Test("重置屏幕布局不删除已存连接，无归属数字档和旧脚本不提供授权")
    func resetAndMigration() throws {
        let suite = "bardesk.tests.migration.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var profile = DisplayProfile()
        profile.quota = original
        defaults.set(try JSONEncoder().encode(profile), forKey: "display.20")
        defaults.set(Data(#"{"quota":{"sources":["kimi","codex","deepseek"],"connections":{"kimi":"helper","codex":"direct"}}}"#.utf8),
                     forKey: "display.profile.A")
        let store = DisplayProfileStore(defaults: defaults)
        store.remember(a)
        store.save(DisplayProfile(), for: 10)
        store.remember(b)
        let reopened = DisplayProfileStore(defaults: defaults)
        let draft = QuotaDraft(identity: b, profile: reopened.profile(for: 20), store: reopened)
        #expect(draft.preferences.sources == [.codex])
        #expect(draft.pending.isEmpty)
        #expect(!draft.isConnected(.kimi) && !draft.isConnected(.deepseek))
        #expect(reopened.profile(for: 20).quota.sources.isEmpty)
    }

    @Test("合并旧屏时以当前屏顺序为先，切屏、重置或取消操作都不能覆盖共用清单")
    func mergeAndRetain() throws {
        let suite = "bardesk.tests.shared.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var first = DisplayProfile()
        first.quota = original
        first.enableWidget(.aiQuota, layout: .regular)
        var other = DisplayProfile()
        other.quota = QuotaPreferences(sources: [.zhipu, .kimi, .claude], periods: [.kimi: .week],
                                       connections: [.zhipu: .direct, .kimi: .direct])
        other.enableWidget(.aiQuota, layout: .regular)
        defaults.set(try JSONEncoder().encode(first), forKey: "display.profile.A")
        defaults.set(try JSONEncoder().encode(other), forKey: "display.profile.B")
        let store = DisplayProfileStore(defaults: defaults)
        store.remember(b)
        let prefs = store.profile(for: 20).quota
        #expect(prefs.sources == [.zhipu, .kimi, .codex, .deepseek])
        #expect(prefs.periods[.kimi] == .week)
        #expect(prefs.access(.claude) == .unconfigured)
        store.remember(a)
        var current = store.profile(for: 10)
        let draft = QuotaDraft(identity: a, profile: current, store: store)
        #expect(draft.pending.isEmpty)
        draft.select(.codex, enabled: false)
        draft.select(.claude, enabled: true)
        draft.allowStatusLine(true)
        #expect(store.profile(for: 20).quota.sources == prefs.sources)
        draft.saveSelection()
        draft.apply(to: &current, layout: .regular)
        store.save(current, for: 10)
        store.remember(b)
        other.scale = 1.25
        store.save(other, for: 20)
        #expect(store.profile(for: 20).quota.sources == [.zhipu, .kimi, .deepseek, .claude])
        #expect(store.profile(for: 20).quota.access(.claude) == .direct)
        store.save(DisplayProfile(), for: 20)
        let reopened = DisplayProfileStore(defaults: defaults)
        let again = QuotaDraft(identity: b, profile: reopened.profile(for: 20), store: reopened)
        #expect(again.preferences.sources == draft.preferences.sources)
        #expect(again.pending.isEmpty)
        #expect(!reopened.profile(for: 20).enabledWidgets.contains(.aiQuota))
        again.select(.codex, enabled: true)
        #expect(again.preferences.access(.codex) == .direct)
    }
}
