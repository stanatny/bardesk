import Foundation
import Testing
@testable import bardesk

@MainActor
@Suite("按屏配置 AI 额度")
struct QuotaPreferencesTests {
    private let external = DisplaySelectionIdentity(displayID: 10, uuid: "external")

    @Test("旧适配档与非法配置默认不开启任何来源，不影响其他选项", arguments: [
        #"{"scale":1.25,"enabledWidgets":["cpu"]}"#,
        #"{"scale":1.25,"enabledWidgets":["cpu"],"quota":"invalid"}"#
    ])
    func legacyProfile(_ json: String) throws {
        let profile = try JSONDecoder().decode(DisplayProfile.self, from: Data(json.utf8))
        #expect(profile.quota == QuotaPreferences())
        #expect(profile.quota.sources.isEmpty)
        #expect(profile.quota.connections.isEmpty)
        #expect(!profile.quota.stackedPeriods)
        #expect(profile.scale == 1.25)
        #expect(profile.orderedWidgets(layout: .compact) == [.cpu])
    }

    @Test("新建草稿不读取账户或更改适配档，两个模型组独立排序和选择周期")
    func editDraft() {
        let profile = DisplayProfile()
        let draft = QuotaDraft(identity: external, profile: profile)
        #expect(draft.span == 2)
        for source in [QuotaSource.antigravity, .kimi, .antigravityClaude, .kimi] {
            draft.select(source, enabled: true)
        }
        draft.move(.antigravity, by: -1)
        draft.move(.antigravityClaude, by: 1)
        draft.move(.kimi, by: -1)
        draft.preferences.periods = [.antigravity: .week, .antigravityClaude: .session]
        draft.select(.kimi, enabled: false)
        draft.select(.kimi, enabled: true)
        #expect(draft.preferences.sources == [.antigravity, .antigravityClaude, .kimi])
        #expect(draft.preferences.periods[.antigravity] == .week)
        #expect(draft.preferences.periods[.antigravityClaude] == .session)
        #expect(profile.quota.sources.isEmpty)
        #expect(!profile.effectiveWidgets(layout: .regular, hasBattery: true).contains(.aiQuota))
    }

    @Test("切换一格和两格后保留各来源顺序、周期和隐私选项，清空来源即停用")
    func roundTrip() throws {
        var profile = DisplayProfile()
        let draft = QuotaDraft(identity: external, profile: profile)
        draft.preferences.sources = [.kimi, .codex, .deepseek]
        draft.preferences.periods = [.kimi: .both, .codex: .week]
        draft.preferences.stackedPeriods = true
        draft.preferences.rotationSeconds = 30
        draft.preferences.refreshMinutes = 60
        draft.preferences.countdown = true
        draft.preferences.hideMoney = true
        for source in draft.preferences.sources { draft.connected(source, via: .direct) }
        profile.scale = 1.25
        draft.apply(to: &profile, layout: .compact)

        for span in [1, 2] {
            let resized = QuotaDraft(identity: external, profile: profile, proposedSpan: span)
            resized.apply(to: &profile, layout: .compact)
            let data = try JSONEncoder().encode(profile)
            profile = try JSONDecoder().decode(DisplayProfile.self, from: data)
            #expect(profile.quota == draft.preferences)
            let second = QuotaPage.make(preferences: profile.quota, index: 1, readings: [:])
            #expect(second.count == 3)
            #expect(second.source == .codex)
            #expect(profile.widgetSpans[.aiQuota] == span)
            #expect(profile.orderedWidgets(layout: .compact).filter { $0 == .aiQuota }.count == 1)
            #expect(profile.scale == 1.25)
        }

        for source in draft.preferences.sources { draft.select(source, enabled: false) }
        draft.apply(to: &profile, layout: .compact)
        #expect(profile.quota.sources.isEmpty)
        #expect(profile.quota.connections.isEmpty)
        #expect(!profile.orderedWidgets(layout: .compact).contains(.aiQuota))
        #expect(profile.orderedWidgets(layout: .compact) == DisplayProfile.defaultWidgets(for: .compact))
    }

    @Test("首次回退主屏不启用额度，主动启用后沿用查询清单并保留本屏布局")
    func newScreenIsPrivate() throws {
        let suite = "bardesk.tests.quota.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayProfileStore(defaults: defaults)
        store.remember(external)
        var profile = DisplayProfile()
        profile.skin = .matrix
        profile.enableWidget(.aiQuota, layout: .compact)
        profile.widgetSpans[.aiQuota] = 2
        profile.quota.sources = [.kimi, .deepseek]
        profile.quota.periods = [.kimi: .session]
        profile.quota.connections = [.kimi: .direct, .deepseek: .direct]
        store.save(profile, for: 10)

        let primary = DisplaySelectionIdentity(displayID: 10, uuid: "primary")
        store.remember(primary, inheritIfNew: true)
        var local = store.profile(for: 10)
        #expect(local.quota == QuotaPreferences())
        #expect(!local.enabledWidgets.contains(.aiQuota))
        #expect(local.widgetSpans[.aiQuota] == nil)
        #expect(local.skin == .matrix)
        local.quota.sources = [.codex]
        local.enableWidget(.aiQuota, layout: .compact)
        store.save(local, for: 10)

        let reopened = DisplayProfileStore(defaults: defaults)
        reopened.remember(.init(displayID: 20, uuid: external.uuid))
        #expect(reopened.profile(for: 20) == profile)
        reopened.remember(primary, inheritIfNew: true)
        local.quota = profile.quota
        #expect(reopened.profile(for: 10) == local)
        #expect(reopened.profile(for: 10).quota.access(.codex) == .unconfigured)
    }

    @Test("无归属的旧数字编号不能将账户授权带给首次关联该编号的设备")
    func legacyDisplayIDIsPrivate() throws {
        let suite = "bardesk.tests.quota.legacy.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayProfileStore(defaults: defaults)
        var profile = DisplayProfile()
        profile.enableWidget(.aiQuota, layout: .compact)
        profile.quota.sources = [.codex]
        profile.quota.connections = [.codex: .direct]
        store.save(profile, for: 10)
        store.remember(external)
        let migrated = store.profile(for: 10)
        #expect(migrated.quota == QuotaPreferences())
        #expect(!migrated.enabledWidgets.contains(.aiQuota))
        #expect(migrated.enabledWidgets.contains(.clock))
    }
}
