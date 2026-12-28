import Foundation
import Testing
@testable import bardesk

@MainActor
@Suite("多屏同时显示的额度查询")
struct AllDisplaysQuotaTests {
    private let anchor = DisplaySelectionIdentity(displayID: 1, uuid: "A")

    private func context(_ display: UInt32, hideMoney: Bool) -> QuotaContext {
        let prefs = QuotaPreferences(sources: [.deepseek, .kimi], hideMoney: hideMoney,
                                     connections: [.deepseek: .direct])
        return QuotaContext(display: display, displayUUID: display == 1 ? "A" : "B",
                            preferences: prefs, sharedRefreshIdentity: anchor)
    }

    @Test("两屏同时显示只查一次，金额遮挡与翻页仍按本屏处理")
    func sharedRead() async throws {
        let cache = QuotaRefreshCache()
        let a = context(1, hideMoney: false)
        let b = context(2, hideMoney: true)
        let reading = QuotaReading(source: .deepseek, fetchedAt: Date(), money: .init(currency: "CNY", total: 7))
        await confirmation("Only one provider request") { called in
            let read: QuotaRouter.Read = { sources in
                called()
                #expect(sources == [.deepseek])
                return [.deepseek: reading]
            }
            let first = Task { await cache.fetch(a, at: reading.fetchedAt, force: false, read: read) }
            let second = Task { await cache.fetch(b, at: reading.fetchedAt, force: false, read: read) }
            await first.value
            await second.value
        }
        #expect(cache.loadingSources(b, at: reading.fetchedAt, force: false).isEmpty)
        #expect(cache.snapshot(a).next == cache.snapshot(b).next)
        #expect(b.identity == DisplaySelectionIdentity(displayID: 2, uuid: "B"))
        for context in [a, b] {
            let store = QuotaStore(cache: cache, canRead: { false })
            let request = QuotaStore.Request(context: context, active: true)
            store.configure(request)
            defer { store.pause() }
            let page = store.page(for: request)
            #expect(page.reading == reading)
            let title = QuotaPresentation(page: page, zh: false).title(reading)
            #expect(title == (context.display == 1 ? "Balance" : "Amount hidden"))
            let scope = try #require(QuotaTransitionScope(request, reduceMotion: false, lowPower: false))
            #expect(scope.identity == context.identity)
        }
    }

    @Test("共享查询排队时切回单屏，立即恢复本屏读数并保留页码")
    func returnToSingleDisplay() {
        let cache = QuotaRefreshCache()
        let shared = context(2, hideMoney: true)
        var single = shared
        single.sharedRefreshIdentity = nil
        let reading = QuotaReading(source: .deepseek, fetchedAt: Date(), money: .init(currency: "CNY", total: 7))
        cache.invalidate(.deepseek, verified: [.deepseek: reading], display: single.identity, preferences: single.preferences)
        let store = QuotaStore(cache: cache, reader: { _ in [:] })
        defer { store.pause() }
        let before = QuotaStore.Request(context: shared, active: true)
        let after = QuotaStore.Request(context: single, active: true)
        store.configure(before)
        #expect(store.page(for: before).loading)
        store.turn(1)
        store.configure(after)
        store.didPresent(store.turnID)
        #expect(store.page(for: after).source == .kimi)
        store.turn(-1)
        #expect(store.page(for: after).reading == reading)
        #expect(!store.page(for: after).loading)
    }

    @Test("共享退避时间，单屏、未授权与撤销后不复用全选读数")
    func keepsAccessBoundaries() async {
        let cache = QuotaRefreshCache()
        let a = context(1, hideMoney: false)
        let b = context(2, hideMoney: true)
        let reading = QuotaReading(source: .deepseek, fetchedAt: Date(), money: .init(currency: "CNY", total: 7))
        cache.invalidate(.deepseek, verified: [.deepseek: reading], display: a.identity, preferences: a.preferences)
        await cache.fetch(a, at: Date(), force: true) { _ in throw QuotaIssue.network }
        #expect(cache.snapshot(b).batch.readings[.deepseek] == reading)
        #expect(cache.retryAt(.deepseek, in: b) == cache.snapshot(a).next)
        var single = b
        single.sharedRefreshIdentity = nil
        #expect(cache.snapshot(single).batch.readings.isEmpty)
        var disabled = b
        disabled.preferences.connections[.deepseek] = .unconfigured
        #expect(cache.snapshot(disabled).batch.readings.isEmpty)
        #expect(cache.loadingSources(disabled, at: Date(), force: true).isEmpty)
        cache.invalidate(.deepseek)
        #expect(cache.snapshot(b).batch.readings.isEmpty)
    }
}
