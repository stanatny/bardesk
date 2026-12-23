import Foundation
import Testing
@testable import bardesk

@Suite("额度分页与数据边界")
struct QuotaPageTests {
    @Test("新建配置和没有翻页字段的旧档默认每 15 秒翻页，不自动启用账户查询")
    func defaultRotation() throws {
        let legacy = Data(#"{"sources":["kimi","codex"]}"#.utf8)
        let restored = try JSONDecoder().decode(QuotaPreferences.self, from: legacy)
        #expect(QuotaPreferences().rotationSeconds == 15)
        #expect(restored.rotationSeconds == 15)
        #expect(restored.sources == [.kimi, .codex])
        #expect(!restored.useLocalHelper)
    }

    @Test("重启后保留用户选择的关闭或具体翻页间隔", arguments: [0, 15, 30, 60])
    func savedRotation(seconds: Int) throws {
        let prefs = QuotaPreferences(sources: [.kimi, .codex], rotationSeconds: seconds)
        let encoded = try JSONEncoder().encode(prefs)
        let restored = try JSONDecoder().decode(QuotaPreferences.self, from: encoded)
        #expect(restored.rotationSeconds == seconds)
    }

    @Test("页码与来源一一对应，切换布局不改变来源，同页的短周期和周额度不能串号")
    func sameSource() {
        var prefs = QuotaPreferences(sources: [QuotaSource.codex, .kimi, .antigravity, .zhipu, .deepseek])
        let sample = QuotaReading(source: .kimi, fetchedAt: Date(),
                                  session: .init(percent: 40), week: .init(percent: 75))
        func page(_ index: Int) -> QuotaPage {
            .make(preferences: prefs, index: index, readings: [.kimi: sample])
        }
        for stacked in [true, false] {
            prefs.stackedPeriods = stacked
            #expect(page(0).count == 5)
            #expect(page(0).reading == nil)
            #expect((0..<5).compactMap { page($0).source } == prefs.sources)
            #expect(page(-1).source == .deepseek)
            #expect(page(5).source == .codex)
            let pair = page(1).reading?.separatePeriods
            #expect(pair?.session.source == .kimi && pair?.week.source == .kimi)
            #expect(pair?.session.session?.percent == 40 && pair?.session.week == nil)
            #expect(pair?.week.week?.percent == 75 && pair?.week.session == nil)
        }
    }

    @Test("过滤到当前页和用户选择的周期，旧数据与过期窗口有提示")
    func projection() {
        let now = Date()
        let prefs = QuotaPreferences(sources: [.codex, .kimi, .deepseek], periods: [.codex: .week, .kimi: .session])
        let stale = QuotaWindow(percent: 20, reset: now.addingTimeInterval(-5))
        let current = QuotaWindow(percent: 60, reset: now.addingTimeInterval(600))
        let readings: [QuotaSource: QuotaReading] = [
            .codex: .init(source: .codex, fetchedAt: now, session: stale, week: current),
            .kimi: .init(source: .kimi, fetchedAt: now, session: stale, week: current),
            .deepseek: .init(source: .deepseek, fetchedAt: now.addingTimeInterval(-1900),
                             money: .init(currency: "CNY", total: 1))
        ]
        func page(_ index: Int) -> QuotaPage {
            .make(preferences: prefs, index: index, readings: readings, now: now)
        }
        #expect(page(0).reading?.session == nil)
        #expect(page(0).reading?.week == current)
        #expect(page(0).reading?.separatePeriods == nil)
        #expect(!page(0).failed)
        #expect(page(1).reading?.week == nil)
        #expect(page(1).reading?.session == stale)
        #expect(page(1).failed)
        #expect(page(2).failed)
    }

    @Test("未知来源、重复条目或异常时长不会使旧档失效，同服务只查一次")
    func sourceNames() throws {
        let json = #"{"sources":["kimi","future","kimi","antigravity","antigravityClaude"],"periods":{"kimi":"week","future":"future"},"refreshMinutes":-2,"rotationSeconds":1}"#
        let prefs = try JSONDecoder().decode(QuotaPreferences.self, from: Data(json.utf8))
        #expect(prefs.sources == [.kimi, .antigravity, .antigravityClaude])
        #expect(prefs.periods == [.kimi: .week])
        #expect(prefs.refreshMinutes == 15 && prefs.rotationSeconds == 0)
        #expect(!prefs.useLocalHelper)
        #expect(QuotaConnection.providers(prefs.sources) == ["kimi", "antigravity"])
        #expect(try QuotaConnection.read(sources: [], useLocalHelper: true).isEmpty)
    }

    @Test("拒绝符号链接、可被其他人写入和超大文件")
    func files() throws {
        let manager = FileManager.default
        let dir = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: dir) }
        let file = dir.appendingPathComponent("sample.json")
        let link = dir.appendingPathComponent("link.json")
        try Data("{}".utf8).write(to: file)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        #expect(try QuotaConnection.readFile(file) == Data("{}".utf8))
        try manager.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(throws: (any Error).self) { try QuotaConnection.readFile(link) }
        try manager.setAttributes([.posixPermissions: 0o620], ofItemAtPath: file.path)
        #expect(throws: (any Error).self) { try QuotaConnection.readFile(file) }
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try Data(count: 1_048_577).write(to: file)
        #expect(throws: (any Error).self) { try QuotaConnection.readFile(file) }
    }
}

@Test("转轴在组件内平滑移动，前后翻页互为镜像，首尾恢复原尺寸")
func quotaFoldGeometry() {
    var last: CGFloat = 1
    for step in 0...100 {
        let t = CGFloat(step) / 100
        let next = QuotaFold(progress: t, direction: .forward)
        let back = QuotaFold(progress: t, direction: .backward)
        #expect(next.hinge <= last && next.hinge >= 0)
        #expect(abs(next.hinge + back.hinge - 1) < 1e-8)
        #expect(next.angle == -back.angle)
        #expect(next.heightScale <= 1 && next.widthScale <= 1)
        if step == 0 || step == 100 {
            #expect(abs(next.hinge - (1 - t)) < 1e-8)
            #expect(abs(next.depth) < 1e-8)
            #expect(abs(next.widthScale - 1) < 1e-8 && abs(next.heightScale - 1) < 1e-8)
        }
        last = next.hinge
    }
}

@MainActor
@Suite("额度组件生命周期")
struct QuotaStoreTests {
    @Test("手动翻页也有过渡，隐藏、节能、减弱动态效果或单页时不动画")
    func transitionEligibility() {
        let prefs = QuotaPreferences(sources: [.codex, .kimi], rotationSeconds: 0)
        var input = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        #expect(QuotaTransitionScope(input, reduceMotion: false, lowPower: false) != nil)
        #expect(QuotaTransitionScope(input, reduceMotion: true, lowPower: false) == nil)
        #expect(QuotaTransitionScope(input, reduceMotion: false, lowPower: true) == nil)
        input.active = false
        #expect(QuotaTransitionScope(input, reduceMotion: false, lowPower: false) == nil)
        let single = QuotaStore.Request(context: .init(display: 1, preferences: .init(sources: [.codex])), active: true)
        #expect(QuotaTransitionScope(single, reduceMotion: false, lowPower: false) == nil)
    }

    @Test("只在同一显示器的相同偏好内过渡，跨屏、隐藏金额或撤回授权立即丢弃旧页")
    func transitionIsolation() throws {
        let prefs = QuotaPreferences(sources: [.deepseek, .kimi], useLocalHelper: true)
        func scope(_ preferences: QuotaPreferences, display: UInt32 = 1) -> QuotaTransitionScope? {
            let input = QuotaStore.Request(context: .init(display: display, preferences: preferences), active: true)
            return QuotaTransitionScope(input, reduceMotion: false, lowPower: false)
        }
        let original = try #require(scope(prefs))
        #expect(scope(prefs, display: 2) != original)
        var hidden = prefs
        hidden.hideMoney = true
        #expect(scope(hidden) != original)
        var revoked = prefs
        revoked.useLocalHelper = false
        #expect(scope(revoked) != original)
    }

    @Test("手动翻页按操作方向过渡，两页互换和首尾循环都不能按页码大小判断", arguments: [2, 3])
    func turnDirection(count: Int) {
        let store = QuotaStore(canRead: { false })
        let sources = Array([QuotaSource.codex, .kimi, .deepseek].prefix(count))
        let prefs = QuotaPreferences(sources: sources)
        let input = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        store.configure(input)
        defer { store.pause() }

        store.turn(-1)
        #expect(store.page(for: input).source == sources.last)
        #expect(store.direction == .backward)
        store.turn(1)
        #expect(store.page(for: input).source == sources.first)
        #expect(store.direction == .forward)
        store.turn(1)
        #expect(store.page(for: input).source == .kimi)
        #expect(store.direction == .forward)
        store.turn(-1)
        #expect(store.page(for: input).source == .codex)
        #expect(store.direction == .backward)
    }

    @Test("手动回翻后自动翻页恢复正向，原地和暂停时的操作不改变方向")
    func rotationDirection() {
        let store = QuotaStore(canRead: { false })
        let prefs = QuotaPreferences(sources: [.codex, .kimi, .deepseek])
        let input = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        store.configure(input)
        let start = store.page(for: input).now
        store.turn(-1, at: start)
        for delta in [0, prefs.sources.count] {
            store.turn(delta, at: start)
            #expect(store.page(for: input).source == .deepseek)
            #expect(store.direction == .backward)
        }
        store.tick(at: start.addingTimeInterval(15))
        #expect(store.page(for: input).source == .codex)
        #expect(store.direction == .forward)
        store.pause()
        store.turn(-1)
        #expect(store.page(for: input).source == .codex)
        #expect(store.direction == .forward)
    }

    @Test("默认每 15 秒切换一个来源，末页回到首页，暂停后不再翻页")
    func autoRotation() {
        let store = QuotaStore(canRead: { false })
        let prefs = QuotaPreferences(sources: [.codex, .kimi, .deepseek])
        let input = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        store.configure(input)
        let start = store.page(for: input).now
        for (step, source) in [QuotaSource.codex, .kimi, .deepseek].enumerated() {
            store.tick(at: start.addingTimeInterval(15 * Double(step)))
            #expect(store.page(for: input).source == source)
            store.tick(at: start.addingTimeInterval(15 * Double(step) + 14.9))
            #expect(store.page(for: input).source == source)
        }
        store.tick(at: start.addingTimeInterval(45))
        #expect(store.page(for: input).source == .codex)
        store.pause()
        store.tick(at: start.addingTimeInterval(60))
        #expect(store.page(for: input).source == .codex)
    }

    @Test("首次查询尚未完成时，即使过了一个轮播周期也保留首页")
    func pendingFirstRead() {
        let store = QuotaStore(reader: { _, _ in [:] })
        let prefs = QuotaPreferences(sources: [.codex, .kimi])
        let input = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        store.configure(input)
        // 同步推进时间，先不让主线程接收异步查询结果。
        let first = store.page(for: input)
        #expect(first.loading)
        store.tick(at: first.now.addingTimeInterval(16))
        #expect(store.page(for: input).loading)
        #expect(store.page(for: input).source == .codex)
        store.pause()
    }

    @Test("只有一个来源时不触发翻页")
    func singleSource() {
        let store = QuotaStore(canRead: { false })
        let prefs = QuotaPreferences(sources: [.kimi])
        let input = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        store.configure(input)
        let first = store.page(for: input)
        store.tick(at: first.now.addingTimeInterval(15))
        #expect(store.page(for: input) == first)
        store.pause()
    }

    @Test("手动翻页重置倒计时，刷新和关闭轮播不跳页", arguments: [0, 15, 30, 60])
    func dwellTime(seconds: Int) {
        let store = QuotaStore(canRead: { false })
        let prefs = QuotaPreferences(sources: [.kimi, .codex], rotationSeconds: seconds)
        let input = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        store.configure(input)
        let manual = Date().addingTimeInterval(7)
        store.turn(1, at: manual)
        let interval = TimeInterval(seconds == 0 ? 120 : seconds)
        store.tick(at: manual.addingTimeInterval(interval - 0.1))
        #expect(store.page(for: input).source == .codex)
        store.tick(at: manual.addingTimeInterval(interval))
        #expect(store.page(for: input).source == (seconds == 0 ? .codex : .kimi))
        store.pause()
    }

    @Test("隐藏不拉取，翻页不联网，失败保留旧值，切屏第一帧不串读")
    func visibility() async throws {
        final class Probe: @unchecked Sendable {
            private let lock = NSLock()
            private var count = 0
            var calls: Int { lock.withLock { count } }
            func fetch() -> [QuotaSource: QuotaReading] {
                lock.withLock { count += 1 }
                var result: [QuotaSource: QuotaReading] = [.kimi: .init(source: .kimi, fetchedAt: Date(),
                                                                          week: .init(percent: Double(calls)))]
                if calls == 1 { result[.codex] = .init(source: .codex, fetchedAt: Date(), week: .init(percent: 15)) }
                return result
            }
        }
        let probe = Probe()
        let store = QuotaStore(reader: { _, _ in probe.fetch() })
        let prefs = QuotaPreferences(sources: [.codex, .kimi], rotationSeconds: 15)
        var request = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: false)
        func wait() async throws {
            for _ in 0..<200 where store.page(for: request).loading {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            #expect(!store.page(for: request).loading)
        }
        store.configure(request)
        store.refresh()
        #expect(!store.page(for: request).loading)
        request.active = true
        store.configure(request)
        store.refresh()
        try await wait()
        #expect(probe.calls == 1)
        store.tick(at: Date().addingTimeInterval(16))
        #expect(store.page(for: request).source == .kimi)
        store.turn(-1)
        #expect(store.page(for: request).source == .codex)
        #expect(probe.calls == 1)
        store.refresh()
        try await wait()
        #expect(store.page(for: request).reading?.week?.percent == 15)
        #expect(store.page(for: request).failed)
        store.turn(1)
        #expect(store.page(for: request).reading?.week?.percent == 2)
        store.pause()
        store.tick(at: .distantFuture)
        store.refresh()
        #expect(probe.calls == 2)
        let other = QuotaStore.Request(context: .init(display: 2, preferences: prefs), active: false)
        #expect(store.page(for: other).reading == nil)
        store.configure(other)
        #expect(store.page(for: other).reading == nil)
    }
}
