import AppKit
import Testing
@testable import bardesk

@MainActor
@Suite("离席与日常选屏")
struct StatusScreenMenuTests {
    @Test("旧全选迁移保留编辑屏和验证偏好，入口独立于日常选屏")
    func migrate() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.screens.first)
        let suite = "bardesk.tests.status-all.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayProfileStore(defaults: defaults)
        let binder = DisplayBinder(store: store, screenProvider: { [screen] }, observeSystemChanges: false)
        let target = AppDelegate()
        let gate = DesktopReturnGate(defaults: defaults, passwordStatus: { .configured })
        binder.bind(to: screen)
        #expect(binder.bindAll())
        gate.setEnabled(true)
        #expect(binder.migrateAllDisplaysForAway())
        #expect(!binder.migrateAllDisplaysForAway())
        #expect(binder.bindInitial() && !binder.allDisplays && binder.target?.displayID == screen.displayID)
        #expect(gate.isEnabled)
        for language in [ResolvedLanguage.zhHans, .en] {
            let table = L10nTable(lang: language)
            let menu = NSMenu()
            AppDelegate.addScreenMenu(to: menu, table: table, binder: binder, target: target)
            let screens = try #require(menu.item(withTitle: table.t(.menuScreens))?.submenu)
            #expect(screens.items.first?.title == table.t(.menuReselectScreen))
            #expect(screens.item(withTitle: table.t(.menuAllScreens)) == nil)
            #expect(screens.items.count == 3 && screens.items[1].isSeparatorItem)
            #expect(screens.items.last?.state == .on)
            let en = language == .en
            #expect(AppDelegate.awayMenuTitle(table, active: false, verified: true) == (en ? "Start Away Mode" : "立即离席"))
            #expect(AppDelegate.awayMenuTitle(table, active: true, verified: false) == (en ? "Return to Desktop" : "返回桌面"))
            #expect(AppDelegate.awayMenuTitle(table, active: true, verified: true) == (en ? "Verify to Return…" : "验证后回桌…"))
        }
    }

    @Test("默认免密码，离席快捷键独立记忆，返回只执行一次")
    func directReturn() throws {
        let suite = "bardesk.tests.direct.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let actions = AwayActions(defaults: defaults, gate: DesktopReturnGate(defaults: defaults, passwordStatus: { .configured }))
        #expect(!actions.gate.isEnabled)
        #expect(actions.shortcutIndex == 0)
        actions.onShortcutChanged = { $0 != 1 }
        actions.shortcutIndex = 1
        #expect(actions.shortcutFailed)
        actions.shortcutIndex = 2
        #expect(!actions.shortcutFailed)
        #expect(AwayActions(defaults: defaults).shortcutIndex == 2)
        #expect(actions.begin() && !actions.requiresVerification)
        #expect(!actions.begin())
        var count = 0
        for _ in 0..<2 {
            actions.requestReturn(reason: "Test", failure: { Issue.record("Unexpected prompt") }) { count += 1 }
        }
        #expect(count == 1 && !actions.active)
    }

    private final class Attempt: DesktopReturnAttempt {
        var finish: ((DesktopReturnGate.Outcome) -> Void)?
        func evaluate(reason: String, completion: @escaping (DesktopReturnGate.Outcome) -> Void) { finish = completion }
        func cancel() {}
    }

    @Test("取消、失败、重复按键和暂时不可用不会放行，验证通过后才能回桌")
    func protectedReturn() throws {
        let suite = "bardesk.tests.protected.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var attempts: [Attempt] = []
        var configured = true
        let gate = DesktopReturnGate(defaults: defaults, passwordStatus: { configured ? .configured : .unavailable },
                                     makeAttempt: { let attempt = Attempt(); attempts.append(attempt); return attempt })
        let actions = AwayActions(defaults: defaults, gate: gate)
        actions.setVerified(true)
        #expect(actions.begin())
        actions.setVerified(false)
        #expect(actions.requiresVerification && gate.isEnabled)
        configured = false
        var success = 0
        var failed = 0
        func request() {
            actions.requestReturn(reason: "Test", failure: { failed += 1 }) { success += 1 }
        }
        request()
        request()
        #expect(attempts.count == 1 && success == 0)
        attempts.last?.finish?(.cancelled)
        #expect(actions.active && failed == 0)
        request()
        attempts.last?.finish?(.failed)
        #expect(actions.active && failed == 1)
        request()
        gate.cancel()
        attempts.last?.finish?(.success)
        #expect(actions.active && success == 0)
        configured = true
        request()
        attempts.last?.finish?(.success)
        #expect(!actions.active && success == 1 && gate.isEnabled)
    }

    @Test("四屏离席全部铺满，重新排列、拔出、重接不会漏掉日常目标屏")
    func coverEveryDisplay() throws {
        _ = NSApplication.shared
        let windows = DashboardCompanions()
        defer { windows.removeMissing(from: []) }
        var screens = (1...4).map { number in
            DashboardDisplay(identity: .init(displayID: UInt32(number), uuid: "away-\(number)"),
                             frame: CGRect(x: -number * 480, y: -960, width: 460, height: 240))
        }
        func show(_ displays: [DashboardDisplay]) {
            windows.reconcile(displays, excluding: nil, pinned: true) { _ in DashboardWindow(content: NSView()) }
            #expect(windows.windows.count == displays.count)
            for display in displays {
                let window = windows.windows[display.identity]
                #expect(window?.frame == display.frame && window?.isVisible == true && window?.pinned == true)
            }
        }
        show(screens)
        let first = try #require(windows.windows[screens[0].identity])
        screens[0].frame.size = CGSize(width: 240, height: 460)
        show(screens.reversed())
        #expect(windows.windows[screens[0].identity] === first)
        show(Array(screens.dropFirst()))
        #expect(!first.isVisible)
        show([])
        show(screens)
    }
}
