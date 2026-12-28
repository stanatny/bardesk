import CoreGraphics
import Testing
@testable import bardesk

@MainActor
@Suite("设置入口和默认页")
struct PreferencesNavigationTests {
    @Test("常规入口默认打开通用，自定义布局仍能直达组件布局")
    func ordering() {
        #expect(PrefsState.Tab.allCases == [.general, .widgets, .canvas, .away])
        #expect(PrefsState().tab == .general)
        #expect(PrefsState(initialTab: .widgets).tab == .widgets)
        #expect(PrefsState(initialTab: .canvas).tab == .canvas)
        #expect(PrefsState(initialTab: .away).tab == .away)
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
            #expect(titles == [table.t(.tabGeneral), table.t(.tabWidgets), table.t(.tabCanvas), table.t(.tabAway)])
            #expect(table.t(.tabAway) == (language == .en ? "Away Mode" : "离席模式"))
            #expect(table.t(.menuPreferences) == table.t(.prefsWindowTitle) + "…")
            #expect(table.t(.prefsWindowTitle) != table.t(.tabWidgets))
        }
    }

    @Test("离席排布按系统坐标统一缩放，窗口顺序不改变上下左右")
    func awayMap() throws {
        let screens = [
            CGRect(x: -1512, y: 0, width: 1512, height: 982),
            CGRect(x: 0, y: 0, width: 2560, height: 1440),
            CGRect(x: 2560, y: -480, width: 1440, height: 2560),
            CGRect(x: 320, y: -480, width: 1920, height: 480),
        ]
        let size = CGSize(width: 626, height: 288)
        let result = AwayDisplayGeometry.frames(screens, in: size)
        try #require(result.count == 4)
        #expect(result[0].midX < result[1].minX)
        #expect(result[2].midX > result[1].maxX)
        #expect(result[2].height > result[2].width)
        #expect(result[3].midY > result[1].maxY)
        #expect(abs(result[3].width / result[3].height - 4) < 0.001)
        #expect(AwayDisplayGeometry.frames(Array(screens.reversed()), in: size) == Array(result.reversed()))
        #expect(AwayDisplayGeometry.frames([], in: size).isEmpty)
        #expect(AwayDisplayGeometry.frames(screens, in: .zero).isEmpty)
    }
}
