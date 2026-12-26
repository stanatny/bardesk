import AppKit
import Testing
@testable import bardesk

@MainActor
@Suite("状态栏全选屏幕")
struct StatusScreenMenuTests {
    @Test("全选只在屏幕子菜单的重新选屏下方出现，与单屏互斥勾选")
    func selectAll() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.screens.first)
        let suite = "bardesk.tests.status-all.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let binder = DisplayBinder(store: DisplayProfileStore(defaults: defaults),
                                   screenProvider: { [screen] }, observeSystemChanges: false)
        let target = NSObject()
        for language in [ResolvedLanguage.zhHans, .en] {
            let table = L10nTable(lang: language)
            for all in [false, true, false] {
                if all { #expect(binder.bindAll()) } else { binder.bind(to: screen) }
                let menu = NSMenu()
                AppDelegate.addScreenMenu(to: menu, table: table, binder: binder, target: target)
                #expect(menu.items.map(\.title) == [table.t(.menuScreens)])
                let screens = try #require(menu.item(withTitle: table.t(.menuScreens))?.submenu)
                #expect(screens.items.prefix(2).map(\.title) == [table.t(.menuReselectScreen), table.t(.menuAllScreens)])
                #expect(screens.items.filter { $0.title == table.t(.menuAllScreens) }.count == 1)
                let allItem = try #require(screens.item(withTitle: table.t(.menuAllScreens)))
                #expect(allItem.target === target)
                #expect(allItem.action == NSSelectorFromString("selectAllScreens"))
                #expect(allItem.state == (all ? .on : .off))
                #expect(screens.items.last?.state == (all ? .off : .on))
            }
        }
    }
}
