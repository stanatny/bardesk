import Testing
@testable import bardesk

@MainActor
@Suite("设置入口和默认页")
struct PreferencesNavigationTests {
    @Test("常规入口默认打开通用，自定义布局仍能直达组件布局")
    func ordering() {
        #expect(PrefsState.Tab.allCases == [.general, .widgets, .canvas])
        #expect(PrefsState().tab == .general)
        #expect(PrefsState(initialTab: .widgets).tab == .widgets)
        #expect(PrefsState(initialTab: .canvas).tab == .canvas)
    }

    @Test("从背景页切换到其他设置页再返回时保留图库草稿")
    func galleryDraft() {
        let state = PrefsState(initialTab: .canvas)
        state.canvas.gallery.search = "Moon"
        state.canvas.gallery.draft = ["moon"]
        state.tab = .widgets
        state.tab = .general
        state.tab = .canvas
        #expect(state.canvas.gallery.search == "Moon")
        #expect(state.canvas.gallery.draft == ["moon"])
    }

    @Test("中英文设置菜单和窗口名称一致，与组件布局分开")
    func labels() {
        for language in [ResolvedLanguage.zhHans, .en] {
            let table = L10nTable(lang: language)
            let titles = PrefsState.Tab.allCases.map { table.t($0.titleKey) }
            #expect(titles == [table.t(.tabGeneral), table.t(.tabWidgets), table.t(.tabCanvas)])
            #expect(table.t(.menuPreferences) == table.t(.prefsWindowTitle) + "…")
            #expect(table.t(.prefsWindowTitle) != table.t(.tabWidgets))
        }
    }
}
