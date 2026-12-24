import AppKit
import Testing
@testable import bardesk

@MainActor
@Suite("设置页文本编辑快捷键")
struct EditingMenuTests {
    @Test("中英文主菜单将粘贴、全选交给当前输入框，不绑定固定窗口")
    func editingShortcuts() throws {
        _ = NSApplication.shared
        for language in [ResolvedLanguage.zhHans, .en] {
            let menu = AppDelegate.editingMenu(L10nTable(lang: language))
            let items = menu.items.flatMap { $0.submenu?.items ?? [] }
            for (key, action) in [("v", #selector(NSText.paste(_:))), ("a", #selector(NSText.selectAll(_:)))] {
                let item = try #require(items.first { $0.keyEquivalent == key })
                #expect(item.keyEquivalentModifierMask == .command)
                #expect(item.action == action)
                #expect(item.target == nil)
            }
        }
    }
}
