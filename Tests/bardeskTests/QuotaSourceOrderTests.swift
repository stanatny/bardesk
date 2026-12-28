import Foundation
import Testing
@testable import bardesk

@MainActor
@Suite("AI 额度来源拖动排序")
struct QuotaSourceOrderTests {
    private let screen = DisplaySelectionIdentity(displayID: 10, uuid: "A")
    private let original = QuotaPreferences(
        sources: [.codex, .antigravity, .deepseek, .kimi, .antigravityClaude],
        periods: [.codex: .week, .kimi: .monthly, .antigravity: .session],
        connections: [.codex: .direct, .antigravity: .direct, .deepseek: .direct, .kimi: .direct, .antigravityClaude: .direct]
    )

    @Test("跨页移动按插入位置重排，双格重新配对，连接和周期跟随来源")
    func insertAcrossPages() {
        let draft = QuotaDraft(identity: screen, profile: DisplayProfile(), proposedSpan: 2)
        draft.preferences = original
        draft.connected(.antigravity, via: .direct)
        draft.move(fromOffsets: IndexSet(integer: 4), toOffset: 1)
        #expect(draft.preferences.sources == [.codex, .antigravityClaude, .antigravity, .deepseek, .kimi])
        let second = QuotaSpread.make(preferences: draft.preferences, index: 1, span: draft.span, readings: [:])
        #expect(second.sources == [.antigravity, .deepseek])

        draft.move(fromOffsets: IndexSet(integer: 0), toOffset: 5)
        var expected = original
        expected.sources = [.antigravityClaude, .antigravity, .deepseek, .kimi, .codex]
        #expect(draft.preferences == expected)
        #expect(draft.verified == [.antigravity])
        #expect(draft.pending.isEmpty)
    }

    @Test("取消保留原顺序，保存后其他屏幕重开也使用新顺序")
    func saveAcrossDisplays() throws {
        let suite = "bardesk.tests.quota.order.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayProfileStore(defaults: defaults)
        var profile = DisplayProfile()
        profile.quota = original
        store.remember(screen)
        store.save(profile, for: 10)
        let other = DisplaySelectionIdentity(displayID: 20, uuid: "B")
        store.remember(other)
        store.save(profile, for: 20)

        do {
            let cancelled = QuotaDraft(identity: other, profile: profile, store: store)
            cancelled.move(fromOffsets: IndexSet(integer: 4), toOffset: 0)
            #expect(cancelled.preferences.sources.first == .antigravityClaude)
        }
        let draft = QuotaDraft(identity: other, profile: store.profile(for: 20), store: store)
        #expect(draft.preferences == original)
        draft.move(fromOffsets: IndexSet(integer: 1), toOffset: 4)
        draft.saveSelection()
        draft.apply(to: &profile, layout: .regular)
        store.save(profile, for: 20)
        let reopened = DisplayProfileStore(defaults: defaults)
        reopened.remember(screen)
        var expected = original
        expected.sources = [.codex, .deepseek, .kimi, .antigravity, .antigravityClaude]
        #expect(reopened.profile(for: 10).quota == expected)
    }

    @Test("空选择、越界和放回原处均不改变草稿")
    func noOp() {
        let draft = QuotaDraft(identity: screen, profile: DisplayProfile())
        draft.preferences = original
        draft.move(fromOffsets: IndexSet(), toOffset: 0)
        draft.move(fromOffsets: IndexSet(integer: 5), toOffset: 0)
        for destination in [-1, 2, 3, 6] {
            draft.move(fromOffsets: IndexSet(integer: 2), toOffset: destination)
            #expect(draft.preferences == original)
        }
    }
}
