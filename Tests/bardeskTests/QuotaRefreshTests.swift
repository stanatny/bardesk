import Foundation
import Testing
@testable import bardesk

@MainActor
@Suite("额度查询间隔和复用")
struct QuotaRefreshTests {
    private actor Probe {
        private(set) var calls: [[QuotaSource]] = []
        var shouldHold = false
        func hold(_ value: Bool) { shouldHold = value }
        func read(_ sources: [QuotaSource]) async throws -> [QuotaSource: QuotaReading] {
            calls.append(sources)
            while shouldHold { try await Task.sleep(for: .milliseconds(2)) }
            return Dictionary(uniqueKeysWithValues: sources.map {
                ($0, QuotaReading(source: $0, fetchedAt: Date(), week: .init(percent: 82)))
            })
        }
    }

    private func context(_ sources: [QuotaSource], minutes: Int = 5) -> QuotaContext {
        let connections = Dictionary(uniqueKeysWithValues: sources.map { ($0, QuotaAccess.direct) })
        return QuotaContext(display: 1, displayUUID: "A",
                            preferences: .init(sources: sources, refreshMinutes: minutes, connections: connections))
    }

    private func waitUntil(_ done: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await done() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Timed out waiting for mock quota query")
    }

    @Test("查询间隔可保存，缺省值仍为 15 分钟", arguments: [1, 5, 15, 30, 60])
    func preference(minutes: Int) throws {
        #expect(QuotaPreferences().refreshMinutes == 15)
        #expect(QuotaPreferences.refreshOptions.contains(minutes))
        let encoded = try JSONEncoder().encode(QuotaPreferences(refreshMinutes: minutes))
        #expect(try JSONDecoder().decode(QuotaPreferences.self, from: encoded).refreshMinutes == minutes)
    }

    @Test("切换一百次、隐藏再显示、改顺序、改间隔和重建视图均不提前查询")
    func switching() async throws {
        let cache = QuotaRefreshCache()
        let probe = Probe()
        let read: QuotaRouter.Read = { try await probe.read($0) }
        let store = QuotaStore(cache: cache, reader: read)
        let input = QuotaStore.Request(context: context([.codex, .kimi]), active: true)
        store.configure(input)
        try await waitUntil { !store.page(for: input).loading }
        let deadline = cache.snapshot(input.context).next
        for _ in 0..<100 { store.turn(1) }
        store.pause()
        store.configure(input)
        let other = QuotaStore.Request(context: context([.kimi, .codex], minutes: 1), active: true)
        store.configure(other)
        store.pause()
        let rebuilt = QuotaStore(cache: cache, reader: read)
        defer { rebuilt.pause() }
        rebuilt.configure(other)
        #expect(rebuilt.page(for: other).reading?.week?.percent == 82)
        let earlier = cache.snapshot(other.context).next
        #expect(earlier == deadline.addingTimeInterval(-240))
        rebuilt.tick(at: earlier.addingTimeInterval(-0.01))
        #expect(!rebuilt.page(for: other).loading)
        #expect(await probe.calls.count == 2)
        rebuilt.tick(at: earlier)
        try await waitUntil { !rebuilt.page(for: other).loading }
        #expect(await probe.calls.count == 4)
    }

    @Test("在途重建合并查询，新增来源只补查自己，手动刷新可提前查询")
    func joinAndExtend() async throws {
        let cache = QuotaRefreshCache()
        let probe = Probe()
        await probe.hold(true)
        let read: QuotaRouter.Read = { try await probe.read($0) }
        let first = context([.kimi])
        let more = context([.kimi, .codex])
        let a = Task { await cache.fetch(first, at: Date(), force: false, read: read) }
        try await waitUntil { await probe.calls.count == 1 }
        let b = Task { await cache.fetch(more, at: Date(), force: false, read: read) }
        try await waitUntil { await probe.calls.count >= 2 }
        await probe.hold(false)
        await a.value
        await b.value
        #expect(await probe.calls == [[.kimi], [.codex]])
        #expect(cache.snapshot(more).batch.readings.count == 2)
        await cache.fetch(first, at: Date(), force: true, read: read)
        #expect(await probe.calls == [[.kimi], [.codex], [.kimi]])
    }

    @Test("失败也限频，网络错误保留旧值，授权错误清空旧值")
    func failedRead() async {
        let cache = QuotaRefreshCache()
        let ctx = context([.kimi])
        let probe = Probe()
        await cache.fetch(ctx, at: Date(), force: false) { try await probe.read($0) }
        await cache.fetch(ctx, at: cache.snapshot(ctx).next, force: false) { _ in throw QuotaIssue.network }
        #expect(cache.snapshot(ctx).batch.issues[.kimi] == .network)
        #expect(cache.snapshot(ctx).batch.readings[.kimi] != nil)
        await cache.fetch(ctx, at: cache.snapshot(ctx).next.addingTimeInterval(-1), force: false) { _ in
            Issue.record("Retried too early")
            return [:]
        }
        await cache.fetch(ctx, at: cache.snapshot(ctx).next, force: false) { _ in throw QuotaIssue.signIn }
        #expect(cache.snapshot(ctx).batch.readings.isEmpty)
        #expect(cache.snapshot(ctx).batch.issues[.kimi] == .signIn)
    }

    @Test("验证回填仅限本屏已授权的模型组，新增共享组后按同一节奏合并查询")
    func sharedProvider() async {
        let cache = QuotaRefreshCache()
        let probe = Probe()
        let first = context([.antigravity])
        let both = context([.antigravity, .antigravityClaude])
        let verified = Dictionary(uniqueKeysWithValues: both.preferences.sources.map {
            ($0, QuotaReading(source: $0, fetchedAt: Date()))
        })
        cache.invalidate(.antigravity, verified: verified, display: first.identity, preferences: first.preferences)
        #expect(cache.snapshot(both).batch.readings.count == 1)
        await cache.fetch(both, at: Date(), force: false) { try await probe.read($0) }
        #expect(await probe.calls == [[.antigravity, .antigravityClaude]])
        let deadline = cache.snapshot(both).next
        #expect(deadline == cache.snapshot(context([.antigravityClaude])).next)
        cache.invalidate(.antigravityClaude, verified: verified, display: both.identity, preferences: both.preferences)
        await cache.fetch(both, at: Date(), force: false) { try await probe.read($0) }
        #expect(await probe.calls.count == 1)
        cache.removeDisconnected(on: first.identity, preferences: first.preferences)
        #expect(Set(cache.snapshot(both).batch.readings.keys) == [.antigravity])
    }

    @Test("更换密钥时作废迟到的旧查询，同编号的另一块屏幕不得读到结果")
    func revokeWhileLoading() async throws {
        let cache = QuotaRefreshCache()
        let probe = Probe()
        let first = context([.deepseek])
        await probe.hold(true)
        let job = Task { await cache.fetch(first, at: Date(), force: false) { try await probe.read($0) } }
        try await waitUntil { await probe.calls.count == 1 }
        let fresh = QuotaReading(source: .deepseek, fetchedAt: Date(), money: .init(currency: "CNY", total: 7))
        cache.invalidate(.deepseek, verified: [.deepseek: fresh], display: first.identity, preferences: first.preferences)
        await probe.hold(false)
        await job.value
        #expect(cache.snapshot(first).batch.readings[.deepseek] == fresh)
        var other = first
        other.displayUUID = "B"
        #expect(cache.snapshot(other).batch.readings.isEmpty)
        var disabled = first
        disabled.preferences.connections[.deepseek] = .unconfigured
        #expect(cache.snapshot(disabled).batch.readings.isEmpty)
        #expect(cache.snapshot(disabled).next == .distantFuture)
        cache.invalidate(.deepseek)
        #expect(cache.snapshot(first).batch.readings.isEmpty)
    }

    @Test("请求排队后立即隐藏，不启动查询，恢复时补查一次")
    func hideBeforeStart() async throws {
        let probe = Probe()
        let store = QuotaStore(reader: { try await probe.read($0) })
        let input = QuotaStore.Request(context: context([.codex]), active: true)
        store.configure(input)
        store.pause()
        try await waitUntil { !store.page(for: input).loading }
        #expect(await probe.calls.isEmpty)
        store.configure(input)
        defer { store.pause() }
        try await waitUntil { !store.page(for: input).loading }
        #expect(await probe.calls == [[.codex]])
    }
}
