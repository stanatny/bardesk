import SwiftUI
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
        #expect(restored.sources.allSatisfy { restored.access($0) == .unconfigured })
    }

    @Test("重启后保留用户选择的关闭或具体翻页间隔", arguments: [0, 15, 30, 60])
    func savedRotation(seconds: Int) throws {
        let prefs = QuotaPreferences(sources: [.kimi, .codex], rotationSeconds: seconds)
        let encoded = try JSONEncoder().encode(prefs)
        let restored = try JSONDecoder().decode(QuotaPreferences.self, from: encoded)
        #expect(restored.rotationSeconds == seconds)
    }

    @Test("单格页码与来源一一对应，周期排版不改变来源，短周期和周额度不能串号")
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
            #expect(pair?.session.source == .kimi && pair?.longTerm.source == .kimi)
            #expect(pair?.session.session?.percent == 40 && pair?.session.week == nil)
            #expect(pair?.longTerm.week?.percent == 75 && pair?.longTerm.session == nil)
        }
    }

    @Test("Kimi 三项同页，两个同刻重置的月窗保留各自的读数")
    func kimiMonthlyDials() throws {
        let now = Date()
        let reset = now.addingTimeInterval(86400)
        let sample = QuotaReading(source: .kimi, fetchedAt: now, session: .init(percent: 83),
                                  monthTotal: .init(percent: 35, reset: reset), monthCode: .init(percent: 64, reset: reset))
        let prefs = QuotaPreferences(sources: [.codex, .kimi, .deepseek])
        let page = QuotaPage.make(preferences: prefs, index: 1, readings: [.kimi: sample], now: now)
        #expect(page.index == 1 && page.count == 3 && page.source == .kimi)
        #expect(page.reading == sample)
        #expect(!page.failed)
        let pair = try #require(page.reading?.separatePeriods)
        #expect(pair.longTerm.primaryWindow == sample.monthTotal)
        #expect(pair.longTerm.sharedMonthlyReset)
        #expect(pair.session == QuotaReading(source: .kimi, fetchedAt: now, session: sample.session))
        #expect(pair.longTerm == QuotaReading(source: .kimi, fetchedAt: now, monthTotal: sample.monthTotal,
                                              monthCode: sample.monthCode))
    }

    @Test("Kimi 仅检查所选周期的过期时间，月度偏好可保存和恢复")
    func kimiMonthlyFilter() throws {
        let now = Date()
        let sample = QuotaReading(source: .kimi, fetchedAt: now, session: .init(percent: 60),
                                  monthTotal: .init(percent: 42, reset: now.addingTimeInterval(600)),
                                  monthCode: .init(percent: 17, reset: now.addingTimeInterval(-1)))
        func page(_ period: QuotaPeriod) throws -> QuotaPage {
            let prefs = QuotaPreferences(sources: [.kimi], periods: [.kimi: period])
            let restored = try JSONDecoder().decode(QuotaPreferences.self, from: JSONEncoder().encode(prefs))
            #expect(restored.periods[.kimi] == period)
            return .make(preferences: restored, index: 0, readings: [.kimi: sample], now: now)
        }
        let short = try page(.session)
        #expect(short.reading == QuotaReading(source: .kimi, fetchedAt: now, session: sample.session))
        #expect(!short.failed)
        let monthly = try page(.monthly)
        #expect(monthly.reading == sample.separatePeriods?.longTerm)
        #expect(monthly.reading?.sharedMonthlyReset == false)
        #expect(monthly.failed)
        #expect(try page(.both).failed)
    }

    @Test("月度重置时刻缺失时不合并，单独的代码额度可以作为主读数")
    func kimiPartialDates() {
        let now = Date()
        var sample = QuotaReading(source: .kimi, fetchedAt: now, monthCode: .init(percent: 12))
        #expect(sample.primaryWindow == sample.monthCode)
        sample.monthTotal = .init(percent: 39)
        #expect(!sample.sharedMonthlyReset)
        sample.monthCode?.reset = now
        #expect(!sample.sharedMonthlyReset)
        #expect(sample.primaryWindow?.reset == nil)
    }

    @Test("Kimi 旧周偏好遇到无周窗的月度套餐时展示全部，恢复周窗后仍只显示周额度")
    func kimiLegacyWeek() throws {
        let json = #"{"sources":["kimi"],"periods":{"kimi":"week"}}"#
        let prefs = try JSONDecoder().decode(QuotaPreferences.self, from: Data(json.utf8))
        let now = Date()
        var sample = QuotaReading(source: .kimi, fetchedAt: now, session: .init(percent: 80),
                                  monthTotal: .init(percent: 40), monthCode: .init(percent: 57))
        let fallback = QuotaPage.make(preferences: prefs, index: 0, readings: [.kimi: sample], now: now)
        #expect(fallback.reading == sample)
        #expect(fallback.preferences.periods[.kimi] == .week)
        sample.week = .init(percent: 22)
        let weekly = QuotaPage.make(preferences: fallback.preferences, index: 0, readings: [.kimi: sample], now: now)
        #expect(weekly.reading == QuotaReading(source: .kimi, fetchedAt: now, week: sample.week))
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

    @Test("未知来源、重复条目或异常时长不会使旧档失效")
    func sourceNames() throws {
        let json = #"{"sources":["kimi","future","kimi","antigravity","antigravityClaude"],"periods":{"kimi":"week","future":"future"},"refreshMinutes":-2,"rotationSeconds":1}"#
        let prefs = try JSONDecoder().decode(QuotaPreferences.self, from: Data(json.utf8))
        #expect(prefs.sources == [.kimi, .antigravity, .antigravityClaude])
        #expect(prefs.periods == [.kimi: .week])
        #expect(prefs.refreshMinutes == 15 && prefs.rotationSeconds == 0)
        #expect(prefs.sources.allSatisfy { prefs.access($0) == .unconfigured })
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
    @Test("Claude 等待本地首条读数，30 秒复查不触发其他服务查询")
    func claudeSync() async throws {
        actor Calls {
            var values: [QuotaSource: Int] = [:]
            func count(_ name: QuotaSource) -> Int { values[name, default: 0] }
            func read(_ source: QuotaSource) throws -> [QuotaSource: QuotaReading] {
                values[source, default: 0] += 1
                if source == .claude && count(source) == 1 { throw QuotaIssue.waitingForClaude }
                return [source: .init(source: source, fetchedAt: Date(), week: .init(percent: 65))]
            }
        }
        let calls = Calls()
        let store = QuotaStore(reader: { sources in try await calls.read(sources[0]) })
        let prefs = QuotaPreferences(sources: [.claude, .minimax], rotationSeconds: 0,
                                     connections: [.claude: .direct, .minimax: .direct])
        let input = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        store.configure(input)
        defer { store.pause() }
        for _ in 0..<100 where store.page(for: input).loading {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(store.page(for: input).issue == .waitingForClaude)
        store.tick(at: Date().addingTimeInterval(31))
        for _ in 0..<100 where store.page(for: input).reading == nil {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(store.page(for: input).reading?.week?.percent == 65)
        #expect(store.page(for: input).issue == nil)
        #expect(await calls.count(.minimax) == 1)
        #expect(await calls.count(.claude) == 2)
        store.pause()
        store.tick(at: Date().addingTimeInterval(75))
        #expect(await calls.count(.claude) == 2)
    }

    @Test("点击仅在活跃且有多个来源时可用，与自动轮播开关无关")
    func clickEligibility() {
        func canAdvance(_ sources: [QuotaSource], rotation: Int = 15, active: Bool = true) -> Bool {
            let prefs = QuotaPreferences(sources: sources, rotationSeconds: rotation)
            return QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: active).canAdvance
        }
        #expect(!canAdvance([]))
        #expect(!canAdvance([.codex]))
        #expect(canAdvance([.codex, .kimi]))
        #expect(canAdvance([.codex, .kimi], rotation: 0))
        #expect(!canAdvance([.codex, .kimi], active: false))
    }

    @Test("单击仅切换当前组件，关闭轮播后仍可连续翻页并从末页回到首页")
    func clickLocality() {
        let prefs = QuotaPreferences(sources: [.codex, .kimi, .deepseek], rotationSeconds: 0)
        let a = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        let b = QuotaStore.Request(context: .init(display: 2, preferences: prefs), active: true)
        let first = QuotaStore(canRead: { false })
        let second = QuotaStore(canRead: { false })
        first.configure(a)
        second.configure(b)
        defer { first.pause(); second.pause() }
        for source in [QuotaSource.kimi, .deepseek, .codex] {
            first.turn(1)
            first.didPresent(first.turnID)
            #expect(first.page(for: a).source == source)
            #expect(second.page(for: b).source == .codex)
        }
    }

    @Test("单格和双格的按钮平分组件，左右点击反向循环，双格一次翻整页", arguments: [1, 2])
    func clickHalves(span: Int) throws {
        let sources: [QuotaSource] = [.codex, .kimi, .claude, .antigravity, .deepseek]
        let prefs = QuotaPreferences(sources: sources, rotationSeconds: 0)
        let request = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true, span: span)
        let store = QuotaStore(canRead: { false })
        store.configure(request)
        defer { store.pause() }

        let width: CGFloat = span == 1 ? 224 : 460
        let host = NSHostingView(rootView: QuotaPageControls { store.turn($0) }
            .environment(\.l10n, L10nTable(lang: .zhHans))
            .frame(width: width, height: 180))
        // 让 AppKit 生成实际按钮及命中区域，不把测试窗口显示在桌面。
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: 180),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let left = try #require(host.hitTest(CGPoint(x: width / 2 - 1, y: 1)) as? NSButton)
        let right = try #require(host.hitTest(CGPoint(x: width / 2 + 1, y: 179)) as? NSButton)
        #expect(left !== right)
        #expect(left.toolTip == "查看上一页 AI 额度")
        #expect(right.toolTip == "查看下一页 AI 额度")
        #expect(left.acceptsFirstMouse(for: nil) && right.acceptsFirstMouse(for: nil))
        left.performClick(nil)
        #expect(store.direction == .backward)
        #expect(store.spread(for: request).sources == [.deepseek])
        let firstTurn = try #require(store.turnID)
        left.performClick(nil)
        #expect(store.spread(for: request).sources == [.deepseek])
        right.performClick(nil)
        #expect(store.direction == .backward)
        #expect(store.spread(for: request).sources == [.deepseek])
        #expect(store.turnID == firstTurn)
        store.didPresent(firstTurn)
        right.performClick(nil)
        #expect(store.direction == .forward)
        #expect(store.spread(for: request).sources == Array(sources.prefix(span)))
        store.didPresent(store.turnID)
        right.performClick(nil)
        #expect(store.spread(for: request).sources == Array(sources.dropFirst(span).prefix(span)))
    }

    @Test("转场前后连点不排队，忽略的点击不影响轮播时间，自动翻页也等画面就绪", arguments: [1, 2])
    func waitForPresentation(span: Int) throws {
        let prefs = QuotaPreferences(sources: [.codex, .kimi, .claude, .antigravity, .deepseek])
        let input = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true, span: span)
        let store = QuotaStore(canRead: { false })
        store.configure(input)
        defer { store.pause() }

        let start = store.page(for: input).now
        store.turn(input.pageCount, at: start)
        #expect(store.turnID == nil)
        store.turn(1, at: start)
        let id = try #require(store.turnID)
        let next = store.spread(for: input)
        #expect(next.first.index == 1)
        for i in 0..<20 {
            store.turn(i.isMultiple(of: 2) ? 1 : -1, at: start.addingTimeInterval(Double(i) / 10))
            #expect(store.spread(for: input) == next)
            #expect(store.direction == .forward)
        }
        store.didPresent(id)
        #expect(store.spread(for: input) == next)
        store.tick(at: start.addingTimeInterval(15))
        let automatic = try #require(store.turnID)
        store.turn(-1)
        #expect(store.page(for: input).index == 2)
        // 即使显示异常慢，也不在上一页落定的瞬间补翻。
        store.tick(at: start.addingTimeInterval(30))
        store.didPresent(automatic)
        store.tick(at: start.addingTimeInterval(31))
        #expect(store.page(for: input).index == 2)
        store.turn(-1)
        #expect(store.page(for: input).index == 1)
    }

    @Test("换屏及暂停取消旧翻页，迟到的完成回调不能提前放行新页")
    func interruptedTurn() throws {
        let prefs = QuotaPreferences(sources: [.codex, .kimi, .claude], rotationSeconds: 0)
        var input = QuotaStore.Request(context: .init(display: 1, preferences: prefs), active: true)
        let store = QuotaStore(canRead: { false })
        store.configure(input)
        defer { store.pause() }
        store.turn(1)
        let old = try #require(store.turnID)
        input = .init(context: .init(display: 2, preferences: prefs), active: true)
        store.configure(input)
        #expect(store.turnID == nil)
        store.turn(-1)
        let current = try #require(store.turnID)
        store.didPresent(old)
        store.turn(1)
        #expect(store.turnID == current)
        #expect(store.page(for: input).source == .claude)
        store.pause()
        #expect(store.turnID == nil)
        store.configure(input)
        store.turn(1)
        #expect(store.page(for: input).source == .codex)
        store.didPresent(current)
        #expect(store.turnID != nil)
    }

    @Test("登录重试按钮在翻页层之上，单页、双格和两种皮肤都能第一次点击生效", arguments: [false, true])
    func loginRetryHitTest(matrix: Bool) throws {
        _ = NSApplication.shared
        for span in [1, 2] {
            let sources: [QuotaSource] = span == 1 ? [.antigravity] : [.codex, .antigravity, .kimi]
            let prefs = QuotaPreferences(sources: sources, connections: [.antigravity: .direct])
            let spread = QuotaSpread.make(preferences: prefs, index: 0, span: span, readings: [:], issues: [.antigravity: .signIn])
            var retried: [QuotaSource] = []
            var turns: [Int] = []
            let width = CGFloat(span * 270)
            let tile = QuotaTile(page: spread.first, span: span, unit: 14, regular: true,
                                 matrix: matrix, companion: spread.second)
                .frame(width: width, height: 300)
                .overlay { if span == 2 { QuotaPageControls { turns.append($0) } } }
                .modifier(QuotaLoginControls { retried.append($0) })
                .environment(\.quotaClickEnabled, true)
                .environment(\.l10n, L10nTable(lang: matrix ? .en : .zhHans))
            let host = NSHostingView(rootView: tile)
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: 300),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            defer { window.contentView = nil }
            host.layoutSubtreeIfNeeded()
            func buttons(_ view: NSView) -> [NSButton] {
                if let button = view as? NSButton { return [button] }
                return view.subviews.flatMap(buttons)
            }
            let retry = try #require(buttons(host).first { $0.toolTip?.contains("Antigravity") == true })
            let frame = retry.convert(retry.bounds, to: host)
            #expect(frame.minX > width - 270 && frame.maxX < width)
            #expect(frame.height >= 22 && frame.minY >= 0 && frame.maxY <= 300)
            #expect(retry.acceptsFirstMouse(for: nil))
            #expect(retry.toolTip?.contains(matrix ? "Refresh" : "重新拉取") == true)
            // hitTest 接收父视图坐标。NSHostingView 的垂直坐标方向与窗口相反。
            let point = host.convert(CGPoint(x: frame.midX, y: frame.midY), to: host.superview)
            let hit = try #require(host.hitTest(point) as? NSButton)
            #expect(hit === retry)
            hit.performClick(nil)
            #expect(retried == [.antigravity])
            #expect(turns.isEmpty)
            if span == 2 {
                let side = try #require(host.hitTest(CGPoint(x: width - 10, y: 150)) as? NSButton)
                side.performClick(nil)
                #expect(turns == [1])
            }
        }
    }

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
        let prefs = QuotaPreferences(sources: [.deepseek, .kimi], connections: [.deepseek: .direct, .kimi: .direct])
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
        revoked.connections[.deepseek] = .unconfigured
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
        store.didPresent(store.turnID)
        store.turn(1)
        #expect(store.page(for: input).source == sources.first)
        #expect(store.direction == .forward)
        store.didPresent(store.turnID)
        store.turn(1)
        #expect(store.page(for: input).source == .kimi)
        #expect(store.direction == .forward)
        store.didPresent(store.turnID)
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
        store.didPresent(store.turnID)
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
            store.didPresent(store.turnID)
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
        let store = QuotaStore(reader: { _ in [:] })
        let prefs = QuotaPreferences(sources: [.codex, .kimi], connections: [.codex: .direct, .kimi: .direct])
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
        store.didPresent(store.turnID)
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
                var result: [QuotaSource: QuotaReading] = [
                    .antigravityClaude: .init(source: .antigravityClaude, fetchedAt: Date(), week: .init(percent: Double(calls)))
                ]
                if calls == 1 {
                    result[.antigravity] = .init(source: .antigravity, fetchedAt: Date(), week: .init(percent: 15))
                }
                return result
            }
        }
        let probe = Probe()
        let store = QuotaStore(reader: { sources in
            #expect(sources == [.antigravity, .antigravityClaude])
            return probe.fetch()
        })
        let prefs = QuotaPreferences(sources: [.antigravity, .antigravityClaude], rotationSeconds: 15,
                                     connections: [.antigravity: .direct, .antigravityClaude: .direct])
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
        #expect(store.page(for: request).source == .antigravityClaude)
        store.didPresent(store.turnID)
        store.turn(-1)
        #expect(store.page(for: request).source == .antigravity)
        #expect(probe.calls == 1)
        store.refresh()
        try await wait()
        #expect(store.page(for: request).reading?.week?.percent == 15)
        #expect(store.page(for: request).failed)
        store.didPresent(store.turnID)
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
