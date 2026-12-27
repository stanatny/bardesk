import AppKit
import Testing
@testable import bardesk

@MainActor
@Suite("状态栏所有屏幕")
struct StatusScreenMenuTests {
    @Test("中英文回桌方式只出现在所有屏幕下，单屏时不勾选任何方式")
    func returnModes() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.screens.first)
        let suite = "bardesk.tests.status-all.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let binder = DisplayBinder(store: DisplayProfileStore(defaults: defaults),
                                   screenProvider: { [screen] }, observeSystemChanges: false)
        let target = AppDelegate()
        let gate = DesktopReturnGate(defaults: defaults, passwordStatus: { .configured })
        for language in [ResolvedLanguage.zhHans, .en] {
            let table = L10nTable(lang: language)
            let title = language == .zhHans ? "所有屏幕" : "All Displays"
            let labels = language == .zhHans ? ["直接回桌", "验证后回桌"] : ["Return Directly", "Verify on Return"]
            for (all, verified) in [(false, false), (true, false), (true, true), (false, true)] {
                if all { #expect(binder.bindAll()) } else { binder.bind(to: screen) }
                gate.setEnabled(verified)
                let menu = NSMenu()
                AppDelegate.addScreenMenu(to: menu, table: table, binder: binder, gate: gate, target: target)
                menu.update()
                #expect(menu.items.map(\.title) == [table.t(.menuScreens)])
                let screens = try #require(menu.item(withTitle: table.t(.menuScreens))?.submenu)
                screens.update()
                #expect(screens.items.prefix(2).map(\.title) == [table.t(.menuReselectScreen), title])
                #expect(screens.items.count == 4 && screens.items[2].isSeparatorItem)
                let allItem = try #require(screens.item(withTitle: title))
                #expect(allItem.isEnabled && allItem.state == (all ? .on : .off))
                #expect(screens.items.last?.state == (all ? .off : .on))
                let modes = try #require(allItem.submenu)
                modes.update()
                try #require(modes.items.map(\.title) == labels)
                #expect(modes.items.allSatisfy { $0.target === target && $0.isEnabled })
                #expect(modes.items.map(\.action) == [NSSelectorFromString("selectDirectReturn"),
                                                    NSSelectorFromString("selectVerifiedReturn")])
                #expect(modes.items[0].state == (all && !verified ? .on : .off))
                #expect(modes.items[1].state == (all && verified ? .on : .off))
            }
        }
    }

    @Test("密码不可用时禁用验证项，等待验证时禁止重复切换")
    func availability() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.screens.first)
        let suite = "bardesk.tests.menu-modes.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let binder = DisplayBinder(store: DisplayProfileStore(defaults: defaults),
                                   screenProvider: { [screen] }, observeSystemChanges: false)
        #expect(binder.bindAll())
        let target = AppDelegate()
        let table = L10nTable(lang: .zhHans)
        let gate = DesktopReturnGate(defaults: defaults, passwordStatus: { .configured },
                                     makeAttempt: { PendingAttempt() })
        gate.setEnabled(true)
        func submenu(_ gate: DesktopReturnGate) throws -> NSMenu {
            let menu = NSMenu()
            AppDelegate.addScreenMenu(to: menu, table: table, binder: binder, gate: gate, target: target)
            let modes = try #require(menu.items.first?.submenu?.item(withTitle: table.t(.menuAllScreens))?.submenu)
            modes.update()
            return modes
        }
        for status in [DesktopReturnGate.PasswordStatus.notSet, .unavailable] {
            let unavailable = DesktopReturnGate(defaults: defaults, passwordStatus: { status })
            let modes = try submenu(unavailable)
            #expect(modes.items.map(\.isEnabled) == [true, false])
            #expect(modes.items.map(\.state) == [.on, .off])
            #expect(modes.items.last?.toolTip == table.t(status == .notSet ? .verifyReturnNeedsPassword : .verifyReturnUnavailable))
        }
        gate.perform(protected: true, reason: "Test", failure: {}, action: {})
        let pending = try submenu(gate)
        #expect(pending.items.allSatisfy { !$0.isEnabled })
        #expect(pending.items.last?.state == .on)
        gate.cancel()
        let restored = try submenu(gate)
        #expect(restored.items.allSatisfy { $0.isEnabled })
    }

    private final class PendingAttempt: DesktopReturnAttempt {
        func evaluate(reason: String, completion: @escaping (DesktopReturnGate.Outcome) -> Void) {}
        func cancel() {}
    }
}
