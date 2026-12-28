import Foundation
import Testing
@testable import bardesk

@MainActor
@Suite("额度查询间隔和复用")
struct QuotaRefreshTests {
    private actor Probe {
        private(set) var calls: [[QuotaSource]] = []
        var shouldHold = false
        private var problems: [QuotaSource: QuotaIssue] = [:]
        func hold(_ value: Bool) { shouldHold = value }
        func fail(_ source: QuotaSource, with issue: QuotaIssue?) { problems[source] = issue }
        func read(_ sources: [QuotaSource]) async throws -> [QuotaSource: QuotaReading] {
            calls.append(sources)
            while shouldHold { try await Task.sleep(for: .milliseconds(2)) }
            if let issue = sources.compactMap({ problems[$0] }).first { throw issue }
            return Dictionary(uniqueKeysWithValues: sources.map {
                ($0, QuotaReading(source: $0, fetchedAt: Date(), week: .init(percent: 82)))
            })
        }
    }

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Date(timeIntervalSince1970: 1_800_000_000)
        func now() -> Date {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        func advance(to date: Date) {
            lock.lock()
            defer { lock.unlock() }
            value = date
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

    @Test("登录后手动重拉当前服务，两屏共用一次请求，不影响其他账号或当前页")
    func retryAfterSignIn() async throws {
        let probe = Probe()
        let cache = QuotaRefreshCache()
        let read: QuotaRouter.Read = { try await probe.read($0) }
        var a = context([.codex, .antigravity, .antigravityClaude, .kimi], minutes: 60)
        a.preferences.connections[.kimi] = .unconfigured
        a.sharedRefreshIdentity = a.identity
        var b = a
        b.display = 2
        b.displayUUID = "B"
        await probe.fail(.antigravity, with: .signIn)
        await cache.fetch(a, at: Date(), force: false, read: read)
        let one = QuotaStore(cache: cache, reader: read)
        let two = QuotaStore(cache: cache, reader: read)
        let first = QuotaStore.Request(context: a, active: true)
        let second = QuotaStore.Request(context: b, active: true, span: 2)
        one.configure(first)
        two.configure(second)
        defer { one.pause(); two.pause() }
        one.refresh(afterSignIn: .codex)
        one.refresh(afterSignIn: .kimi)
        #expect(!one.page(for: first).loading)
        one.turn(1)
        #expect(one.page(for: first).issue == .signIn)
        #expect(two.spread(for: second).second?.issue == .signIn)
        #expect(cache.snapshot(a).next > Date().addingTimeInterval(3500))
        await probe.hold(true)
        await probe.fail(.antigravity, with: nil)
        one.refresh(afterSignIn: .antigravity)
        two.refresh(afterSignIn: .antigravity)
        one.refresh(afterSignIn: .antigravityClaude)
        #expect(one.page(for: first).loading)
        #expect(two.spread(for: second).second?.loading == true)
        #expect(!two.spread(for: second).first.loading)
        try await waitUntil { await probe.calls.count >= 3 }
        await probe.hold(false)
        try await waitUntil { !one.page(for: first).loading && two.spread(for: second).second?.reading != nil }
        #expect(one.page(for: first).reading?.source == .antigravity)
        #expect(one.page(for: first).issue == nil)
        #expect(cache.snapshot(a).batch.readings[.antigravityClaude] != nil)
        #expect(cache.snapshot(a).batch.issues[.kimi] == .unconfigured)
        #expect(await probe.calls.last == [.antigravity, .antigravityClaude])
        #expect(await probe.calls.count == 3)
    }

    @Test("单页登录仍失效时可再次拉取，未授权的同服务组不查询")
    func repeatedSignInFailure() async throws {
        let probe = Probe()
        var context = context([.antigravity, .antigravityClaude])
        context.preferences.connections[.antigravityClaude] = .unconfigured
        let input = QuotaStore.Request(context: context, active: true, span: 2)
        let store = QuotaStore(reader: { try await probe.read($0) })
        await probe.fail(.antigravity, with: .signIn)
        store.configure(input)
        defer { store.pause() }
        try await waitUntil { store.page(for: input).issue == .signIn }
        #expect(!input.canAdvance)
        store.refresh(afterSignIn: .antigravity)
        try await waitUntil { !store.page(for: input).loading }
        #expect(store.page(for: input).issue == .signIn)
        await probe.fail(.antigravity, with: nil)
        store.refresh(afterSignIn: .antigravity)
        try await waitUntil { store.page(for: input).reading != nil }
        #expect(await probe.calls == [[.antigravity], [.antigravity], [.antigravity]])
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
        let clock = Clock()
        clock.advance(to: Date())
        let cache = QuotaRefreshCache(completedAt: { clock.now() })
        let probe = Probe()
        let read: QuotaRouter.Read = { try await probe.read($0) }
        let store = QuotaStore(cache: cache, reader: read)
        let input = QuotaStore.Request(context: context([.codex, .kimi]), active: true)
        store.configure(input)
        try await waitUntil { cache.snapshot(input.context).batch.readings.count == 2 }
        let deadline = cache.snapshot(input.context).next
        for _ in 0..<100 {
            store.turn(1)
            #expect(store.turnID != nil)
            store.didPresent(store.turnID)
        }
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
        clock.advance(to: earlier)
        rebuilt.tick(at: earlier)
        try await waitUntil {
            !rebuilt.page(for: other).loading && cache.snapshot(other.context).next == earlier.addingTimeInterval(60)
        }
        #expect(await probe.calls.count == 4)
    }

    @Test("密钥来源等待授权时，周额度用尽的 Codex 仍独立显示积分、按时更新并接受手动刷新")
    func codexRefreshWhileKeyPending() async throws {
        let clock = Clock()
        let start = Date()
        clock.advance(to: start)
        let cache = QuotaRefreshCache(completedAt: { clock.now() })
        let key = Probe()
        let codex = Probe()
        await key.hold(true)
        let store = QuotaStore(cache: cache, reader: { sources in
            if sources == [.deepseek] { return try await key.read(sources) }
            #expect(sources == [.codex])
            _ = try await codex.read(sources)
            let credits = Decimal(100 - (await codex.calls.count))
            return [.codex: .init(source: .codex, fetchedAt: clock.now(), week: .init(percent: 0), codexCredits: credits)]
        })
        let input = QuotaStore.Request(context: context([.codex, .deepseek], minutes: 15), active: true, span: 2)
        store.configure(input)
        defer { store.pause() }
        try await waitUntil { await key.calls.count == 1 }
        try await waitUntil { store.page(for: input).reading?.codexCredits == 99 }
        #expect(store.page(for: input).reading?.week?.percent == 0)
        #expect(store.spread(for: input).second?.loading == true)

        clock.advance(to: start.addingTimeInterval(899))
        store.tick(at: clock.now())
        #expect(!store.page(for: input).loading)
        #expect(await codex.calls.count == 1)
        clock.advance(to: start.addingTimeInterval(900))
        store.tick(at: clock.now())
        try await waitUntil { store.page(for: input).reading?.codexCredits == 98 }
        #expect(store.page(for: input).reading?.fetchedAt == clock.now())

        store.refresh(at: clock.now())
        store.refresh(at: clock.now())
        try await waitUntil { store.page(for: input).reading?.codexCredits == 97 }
        #expect(await codex.calls.count == 3)
        #expect(await key.calls.count == 1)
        await key.hold(false)
        try await waitUntil { store.spread(for: input).second?.reading != nil }
        #expect(store.page(for: input).reading?.codexCredits == 97)
    }

    @Test("换密钥时保留新验证的读数，继续接收其他服务正在进行的手动刷新")
    func credentialChangeDuringManualRefresh() async throws {
        let cache = QuotaRefreshCache()
        let ctx = context([.codex, .deepseek])
        let old = QuotaReading(source: .codex, fetchedAt: Date(), week: .init(percent: 0))
        let fresh = QuotaReading(source: .deepseek, fetchedAt: Date(), money: .init(currency: "CNY", total: 7))
        cache.invalidate(.codex, verified: [.codex: old], display: ctx.identity, preferences: ctx.preferences)
        cache.invalidate(.deepseek, verified: [.deepseek: fresh], display: ctx.identity, preferences: ctx.preferences)
        let probe = Probe()
        await probe.hold(true)
        let store = QuotaStore(cache: cache, reader: { try await probe.read($0) })
        let input = QuotaStore.Request(context: ctx, active: true, span: 2)
        store.configure(input)
        defer { store.pause() }
        store.refresh()
        try await waitUntil { await probe.calls.count == 2 }
        cache.invalidate(.deepseek, verified: [.deepseek: fresh], display: ctx.identity, preferences: ctx.preferences)
        store.credentialChanged(.deepseek)
        #expect(store.page(for: input).loading)
        #expect(store.spread(for: input).second?.loading == false)
        await probe.hold(false)
        try await waitUntil { store.page(for: input).reading?.week?.percent == 82 }
        #expect(store.spread(for: input).second?.reading == fresh)
        #expect(await probe.calls.count == 2)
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
        cache.removeDisconnected(preferences: first.preferences)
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

    @Test("已连接来源首帧显示加载，未连接来源不冒充查询中")
    func initialLoading() {
        let store = QuotaStore()
        let connected = QuotaStore.Request(context: context([.huggingface]), active: true)
        #expect(store.page(for: connected).loading)
        var disconnected = connected.context
        disconnected.preferences.connections[.huggingface] = .unconfigured
        let disabled = QuotaStore.Request(context: disconnected, active: true)
        #expect(!store.page(for: disabled).loading)
        var hidden = connected
        hidden.active = false
        #expect(!store.page(for: hidden).loading)
    }

    @Test("网络故障短退避至五分钟，成功后恢复正常间隔并重置失败计数")
    func retryBackoff() async {
        let clock = Clock()
        let cache = QuotaRefreshCache(completedAt: { clock.now() })
        let ctx = context([.huggingface], minutes: 15)
        for seconds in [15, 30, 60, 120, 300, 300] {
            let due = max(clock.now(), cache.snapshot(ctx).next)
            clock.advance(to: due)
            await cache.fetch(ctx, at: due, force: false) { _ in
                clock.advance(to: due.addingTimeInterval(2))
                throw QuotaIssue.network
            }
            let next = cache.snapshot(ctx).next
            #expect(next == clock.now().addingTimeInterval(Double(seconds)))
            #expect(cache.retryAt(.huggingface, in: ctx) == next)
            await cache.fetch(ctx, at: next.addingTimeInterval(-0.01), force: false) { _ in
                Issue.record("Retried before backoff elapsed")
                return [:]
            }
        }
        let due = cache.snapshot(ctx).next
        clock.advance(to: due)
        await cache.fetch(ctx, at: due, force: false) { _ in
            [.huggingface: QuotaReading(source: .huggingface, fetchedAt: clock.now(), daily: .init(percent: 90))]
        }
        #expect(cache.snapshot(ctx).next == clock.now().addingTimeInterval(900))
        #expect(cache.retryAt(.huggingface, in: ctx) == nil)
        let normal = cache.snapshot(ctx).next
        clock.advance(to: normal)
        await cache.fetch(ctx, at: normal, force: false) { _ in throw QuotaIssue.timeout }
        #expect(cache.snapshot(ctx).next == clock.now().addingTimeInterval(15))
    }

    @Test("只重试失败服务，已成功服务不跟随补查")
    func retryFailedProviderOnly() async {
        let cache = QuotaRefreshCache()
        let ctx = context([.codex, .huggingface], minutes: 15)
        let probe = Probe()
        await probe.fail(.huggingface, with: .network)
        await cache.fetch(ctx, at: Date(), force: false) { try await probe.read($0) }
        #expect(cache.snapshot(ctx).batch.readings[.codex] != nil)
        let retry = cache.snapshot(ctx).next
        #expect(cache.loadingSources(ctx, at: retry, force: false) == [.huggingface])
        await probe.fail(.huggingface, with: nil)
        await cache.fetch(ctx, at: retry, force: false) { try await probe.read($0) }
        let calls = await probe.calls
        #expect(calls.count == 3)
        #expect(calls.filter { $0.contains(.codex) }.count == 1)
        #expect(calls.last == [.huggingface])
        #expect(cache.retryAt(.huggingface, in: ctx) == nil)
        #expect(cache.snapshot(ctx).batch.readings.count == 2)
    }

    @Test("认证和配置错误暂停自动查询，用户手动刷新仍可恢复",
          arguments: [QuotaIssue.signIn, .missingKey, .invalidKey, .keychain, .missingCLI,
                      .invalidCLI, .forbidden, .unsupported, .cliConfig])
    func waitForUser(issue: QuotaIssue) async {
        let cache = QuotaRefreshCache()
        let ctx = context([.kimi])
        await cache.fetch(ctx, at: Date(), force: false) { _ in throw issue }
        #expect(cache.snapshot(ctx).next == .distantFuture)
        #expect(cache.retryAt(.kimi, in: ctx) == nil)
        await cache.fetch(ctx, at: Date().addingTimeInterval(86_400), force: false) { _ in
            Issue.record("Polled a source requiring user action")
            return [:]
        }
        let probe = Probe()
        await cache.fetch(ctx, at: Date(), force: true) { try await probe.read($0) }
        #expect(await probe.calls == [[.kimi]])
        #expect(cache.snapshot(ctx).batch.issues.isEmpty)
    }

    @Test("服务限流不使用启动网络的短退避")
    func rateLimitDelay() async {
        let clock = Clock()
        let cache = QuotaRefreshCache(completedAt: { clock.now() })
        let ctx = context([.huggingface], minutes: 1)
        await cache.fetch(ctx, at: clock.now(), force: false) { _ in throw QuotaIssue.rateLimited }
        #expect(cache.snapshot(ctx).next == clock.now().addingTimeInterval(300))
    }

    @Test("另一来源自动查询时不遮住当前来源的登录错误")
    func loadingIsPerSource() async throws {
        let cache = QuotaRefreshCache()
        let probe = Probe()
        await probe.fail(.kimi, with: .signIn)
        let store = QuotaStore(cache: cache, reader: { try await probe.read($0) })
        var ctx = context([.kimi, .codex])
        ctx.preferences.rotationSeconds = 0
        let input = QuotaStore.Request(context: ctx, active: true)
        store.configure(input)
        defer { store.pause() }
        try await waitUntil {
            store.page(for: input).issue == .signIn && cache.snapshot(input.context).batch.readings[.codex] != nil
        }
        await probe.hold(true)
        store.tick(at: cache.snapshot(input.context).next)
        #expect(store.page(for: input).issue == .signIn)
        #expect(!store.page(for: input).loading)
        store.turn(1)
        #expect(store.page(for: input).source == .codex)
        #expect(store.page(for: input).loading)
        await probe.hold(false)
        try await waitUntil { !store.page(for: input).loading }
        #expect(await probe.calls.count == 3)
    }

    @Test("启动失败自动补查，隐藏和休眠期间不发起重试")
    func startupRetryRespectsPause() async throws {
        let cache = QuotaRefreshCache()
        let probe = Probe()
        await probe.fail(.huggingface, with: .network)
        var allowed = true
        let store = QuotaStore(cache: cache, canRead: { allowed }, reader: { try await probe.read($0) })
        let input = QuotaStore.Request(context: context([.huggingface], minutes: 15), active: true)
        store.configure(input)
        defer { store.pause() }
        try await waitUntil { store.page(for: input).retryAt != nil && !store.page(for: input).loading }
        let retry = try #require(store.page(for: input).retryAt)
        #expect(retry.timeIntervalSinceNow <= 15)
        store.pause()
        store.tick(at: retry)
        #expect(await probe.calls.count == 1)
        allowed = false
        store.configure(input)
        store.tick(at: retry)
        #expect(!store.page(for: input).loading)
        #expect(await probe.calls.count == 1)
        await probe.fail(.huggingface, with: nil)
        allowed = true
        store.tick(at: retry)
        try await waitUntil { store.page(for: input).reading != nil && !store.page(for: input).loading }
        #expect(await probe.calls.count == 2)
        #expect(store.page(for: input).retryAt == nil)
        #expect(cache.snapshot(input.context).next.timeIntervalSinceNow > 890)
    }
}
