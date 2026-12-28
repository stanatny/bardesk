import Foundation
import Testing
@testable import bardesk

@Suite("双格额度固定配对")
struct QuotaSpreadTests {
    private let sources: [QuotaSource] = [.codex, .kimi, .claude, .antigravity, .deepseek, .openrouter, .huggingface]

    @Test("双格按设置顺序两两配对，七个来源为四页，末页不循环补入首页")
    func fixedPairs() {
        let now = Date()
        let prefs = QuotaPreferences(sources: sources)
        let readings = Dictionary(uniqueKeysWithValues: sources.enumerated().map { index, source in
            (source, QuotaReading(source: source, fetchedAt: now, week: .init(percent: Double(index + 20))))
        })
        let spreads = (0..<4).map { QuotaSpread.make(preferences: prefs, index: $0, span: 2, readings: readings, now: now) }
        #expect(spreads.flatMap(\.sources) == sources)
        for (index, spread) in spreads.enumerated() {
            #expect(spread.first.index == index && spread.first.count == 4)
            #expect(spread.first.source == sources[index * 2])
            #expect(spread.first.reading?.source == spread.first.source)
            if let second = spread.second {
                #expect(second.index == index && second.count == 4)
                #expect(second.source == sources[index * 2 + 1])
                #expect(second.reading?.source == second.source)
            }
        }
        #expect(spreads.last?.first.source == .huggingface)
        #expect(spreads.last?.second == nil)
        #expect(QuotaSpread.make(preferences: prefs, index: 4, span: 2, readings: [:]).sources == [.codex, .kimi])
        #expect(QuotaSpread.make(preferences: prefs, index: -1, span: 2, readings: [:]).sources == [.huggingface])
    }

    @Test("空列表、单来源及单双宽度都使用合法整页数", arguments: Array(0...7))
    func pageCounts(count: Int) {
        let prefs = QuotaPreferences(sources: Array(sources.prefix(count)))
        #expect(QuotaSpread.pageCount(sourceCount: count, span: 1) == max(1, count))
        #expect(QuotaSpread.pageCount(sourceCount: count, span: 2) == max(1, (count + 1) / 2))
        let spread = QuotaSpread.make(preferences: prefs, index: 0, span: 2, readings: [:])
        #expect(spread.first.count == max(1, (count + 1) / 2))
        #expect((spread.second != nil) == (count >= 2))
        if count == 0 { #expect(spread.first.source == nil) }
        let single = QuotaSpread.make(preferences: prefs, index: count - 1, span: 1, readings: [:])
        #expect(single.second == nil)
        #expect(single.first.source == prefs.sources.last)
    }

    @Test("两个来源各自过滤周期和过期状态，不串读数或借用重置时间")
    func independentPeriods() throws {
        let now = Date()
        let shortReset = now.addingTimeInterval(-1)
        let weekReset = now.addingTimeInterval(600)
        let monthReset = now.addingTimeInterval(1_200)
        let prefs = QuotaPreferences(sources: [.codex, .kimi], periods: [.codex: .week, .kimi: .monthly])
        let codex = QuotaReading(source: .codex, fetchedAt: now, session: .init(percent: 18, reset: shortReset),
                                 week: .init(percent: 77, reset: weekReset))
        let kimi = QuotaReading(source: .kimi, fetchedAt: now, session: .init(percent: 94),
                                monthTotal: .init(percent: 62, reset: monthReset),
                                monthCode: .init(percent: 48, reset: monthReset.addingTimeInterval(900)))
        let spread = QuotaSpread.make(preferences: prefs, index: 0, span: 2,
                                       readings: [.codex: codex, .kimi: kimi], now: now)
        #expect(spread.first.reading?.session == nil)
        #expect(spread.first.reading?.week == codex.week)
        #expect(!spread.first.failed)
        let second = try #require(spread.second)
        #expect(second.reading?.source == .kimi && second.reading?.session == nil)
        #expect(second.reading?.monthTotal == kimi.monthTotal && second.reading?.monthCode == kimi.monthCode)
        #expect(second.reading?.sharedMonthlyReset == false)
        #expect(!second.failed)
    }

    @Test("失败、加载和等待重试只影响自己的来源，固定配对不跳过异常项")
    func independentStates() throws {
        let now = Date()
        let retry = now.addingTimeInterval(15)
        let prefs = QuotaPreferences(sources: [.codex, .kimi, .claude, .huggingface, .deepseek])
        let codex = QuotaReading(source: .codex, fetchedAt: now, week: .init(percent: 72))
        let hf = QuotaReading(source: .huggingface, fetchedAt: now, daily: .init(percent: 34))
        func spread(_ index: Int) -> QuotaSpread {
            .make(preferences: prefs, index: index, span: 2, readings: [.codex: codex, .huggingface: hf],
                  issues: [.kimi: .signIn, .huggingface: .network], loadingSources: [.claude],
                  retryDates: [.huggingface: retry], now: now)
        }
        #expect(spread(0).sources == [.codex, .kimi])
        #expect(spread(0).first.reading == codex && !spread(0).first.failed && !spread(0).first.loading)
        #expect(spread(0).second?.issue == .signIn && spread(0).second?.retryAt == nil)
        let next = spread(1)
        #expect(next.sources == [.claude, .huggingface])
        #expect(next.first.loading && next.first.issue == nil && next.first.reading == nil)
        let second = try #require(next.second)
        #expect(second.reading == hf && second.failed && second.issue == .network)
        #expect(second.retryAt == retry && !second.loading)
        #expect(spread(2).sources == [.deepseek] && spread(2).second == nil)
    }
}

@MainActor
@Suite("双格额度翻页与生命周期")
struct QuotaSpreadStoreTests {
    private let sources: [QuotaSource] = [.codex, .kimi, .claude, .antigravity, .deepseek, .openrouter, .huggingface]

    private actor Probe {
        private(set) var calls = 0
        private var held = true
        func release() { held = false }
        func read(_ sources: [QuotaSource]) async throws -> [QuotaSource: QuotaReading] {
            calls += 1
            while held { try await Task.sleep(for: .milliseconds(2)) }
            return Dictionary(uniqueKeysWithValues: sources.map {
                ($0, QuotaReading(source: $0, fetchedAt: Date(), week: .init(percent: 83)))
            })
        }
    }

    private func waitUntil(_ done: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await done() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Timed out waiting for mock quota spread query")
    }

    @Test("双格两个来源只有一页，无点击、自动轮播或棱镜过渡")
    func twoSourcesNeedNoPaging() {
        let prefs = QuotaPreferences(sources: [.codex, .kimi])
        let request = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true, span: 2)
        #expect(request.pageCount == 1 && !request.canAdvance)
        #expect(QuotaTransitionScope(request, reduceMotion: false, lowPower: false) == nil)
        let store = QuotaStore(canRead: { false })
        store.configure(request)
        defer { store.pause() }
        let initial = store.spread(for: request)
        store.turn(1)
        store.tick(at: initial.first.now.addingTimeInterval(60))
        #expect(store.spread(for: request).sources == [.codex, .kimi])
        #expect(store.page(for: request).index == 0 && store.page(for: request).count == 1)
    }

    @Test("七个来源双格自动逐页循环，末页回首页及回翻方向正确")
    func rotationAndWrap() {
        let prefs = QuotaPreferences(sources: sources)
        let request = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true, span: 2)
        let store = QuotaStore(canRead: { false })
        store.configure(request)
        defer { store.pause() }
        let start = store.page(for: request).now
        let expected: [[QuotaSource]] = [[.codex, .kimi], [.claude, .antigravity], [.deepseek, .openrouter], [.huggingface]]
        for (index, pair) in expected.enumerated() {
            store.tick(at: start.addingTimeInterval(Double(index * 15)))
            store.didPresent(store.turnID)
            #expect(store.spread(for: request).sources == pair)
            #expect(store.page(for: request).index == index && store.page(for: request).count == 4)
        }
        store.tick(at: start.addingTimeInterval(60))
        #expect(store.spread(for: request).sources == expected[0] && store.direction == .forward)
        store.didPresent(store.turnID)
        store.turn(-1)
        #expect(store.spread(for: request).sources == expected[3] && store.direction == .backward)
        store.didPresent(store.turnID)
        store.turn(1)
        #expect(store.spread(for: request).sources == expected[0] && store.direction == .forward)
    }

    @Test("单双格切换保留原来源所在页，第一帧和配置完成后保持一致")
    func resizeKeepsSource() {
        let prefs = QuotaPreferences(sources: sources)
        let single = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        var paired = single
        paired.span = 2
        let store = QuotaStore(canRead: { false })
        store.configure(single)
        defer { store.pause() }
        store.turn(3)
        #expect(store.page(for: single).source == .antigravity)
        #expect(store.spread(for: paired).sources == [.claude, .antigravity])
        store.configure(paired)
        #expect(store.spread(for: paired).sources == [.claude, .antigravity])
        #expect(store.page(for: paired).index == 1 && store.page(for: paired).count == 4)
        store.turn(1)
        #expect(store.spread(for: paired).sources == [.deepseek, .openrouter])
        #expect(store.page(for: single).source == .deepseek)
        store.configure(single)
        #expect(store.page(for: single).source == .deepseek && store.page(for: single).index == 4)
    }

    @Test("跨宽度、节能、隐藏和偏好变化都不能延用旧整页的过渡")
    func transitionScope() throws {
        let prefs = QuotaPreferences(sources: [.codex, .kimi, .deepseek])
        let single = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        var paired = single
        paired.span = 2
        let original = try #require(QuotaTransitionScope(single, reduceMotion: false, lowPower: false))
        #expect(QuotaTransitionScope(paired, reduceMotion: false, lowPower: false) != original)
        #expect(QuotaTransitionScope(paired, reduceMotion: false, lowPower: true) == nil)
        #expect(QuotaTransitionScope(paired, reduceMotion: true, lowPower: false) == nil)
        paired.active = false
        #expect(QuotaTransitionScope(paired, reduceMotion: false, lowPower: false) == nil)
        var hiddenContext = paired.context
        hiddenContext.preferences.hideMoney = true
        let hidden = QuotaStore.Request(context: hiddenContext, active: true, span: 2)
        #expect(QuotaTransitionScope(hidden, reduceMotion: false, lowPower: false) != original)
    }

    @Test("在途查询改为双格不重复联网，两侧各自展示查询完成的读数")
    func resizeDuringFetch() async throws {
        let probe = Probe()
        let selected: [QuotaSource] = [.codex, .kimi, .huggingface]
        let prefs = QuotaPreferences(sources: selected,
                                     connections: Dictionary(uniqueKeysWithValues: selected.map { ($0, .direct) }))
        let single = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        var paired = single
        paired.span = 2
        let store = QuotaStore(reader: { try await probe.read($0) })
        store.configure(single)
        store.configure(paired)
        defer { store.pause() }
        #expect(store.spread(for: paired).first.loading && store.spread(for: paired).second?.loading == true)
        try await waitUntil { await probe.calls == 3 }
        await probe.release()
        try await waitUntil {
            let spread = store.spread(for: paired)
            return spread.first.reading != nil && spread.second?.reading != nil && !spread.first.loading
        }
        #expect(store.spread(for: paired).first.reading?.source == .codex)
        #expect(store.spread(for: paired).second?.reading?.source == .kimi)
        store.turn(1)
        #expect(store.spread(for: paired).sources == [.huggingface])
        #expect(store.spread(for: paired).first.reading?.source == .huggingface)
        #expect(await probe.calls == 3)
    }

    @Test("同页未连接来源不被右侧查询掩盖，跨屏首帧不出现旧来源读数")
    func loadingAndIsolation() async throws {
        let probe = Probe()
        let prefs = QuotaPreferences(sources: [.codex, .kimi], connections: [.kimi: .direct])
        let request = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true, span: 2)
        let store = QuotaStore(reader: { try await probe.read($0) })
        store.configure(request)
        defer { store.pause() }
        let pending = store.spread(for: request)
        #expect(pending.first.issue == .unconfigured && !pending.first.loading)
        #expect(pending.second?.loading == true)
        await probe.release()
        try await waitUntil { store.spread(for: request).second?.reading != nil }
        #expect(store.spread(for: request).second?.reading?.source == .kimi)
        let other = QuotaStore.Request(context: .init(display: 2, preferences: prefs), active: false, span: 2)
        #expect(store.spread(for: other).first.reading == nil && store.spread(for: other).second?.reading == nil)
        store.configure(other)
        #expect(store.spread(for: other).first.reading == nil && store.spread(for: other).second?.reading == nil)
    }
}
