import AppKit
import Testing
@testable import bardesk

@Suite("所有屏幕显示与休眠")
struct DashboardAllScreensTests {
    @Test("全选只记住目标，启动时等待快捷键，不覆盖桌面")
    func startupAndToggle() {
        var state = DashboardPresentationState()
        state.start(available: true, allDisplays: true)
        #expect(state.hasTarget && !state.isVisible)
        state.setVisible(true)
        #expect(state.keepAwake(allDisplays: true, suspended: false, onScreen: true))
        #expect(!state.keepAwake(allDisplays: false, suspended: false, onScreen: true))
        #expect(!state.keepAwake(allDisplays: true, suspended: true, onScreen: true))
        #expect(!state.keepAwake(allDisplays: true, suspended: false, onScreen: false))
        state.setVisible(false)
        #expect(!state.keepAwake(allDisplays: true, suspended: false, onScreen: true))
    }

    @Test("全屏显示临时覆盖自定义画布，保留本屏的金额遮挡和组件配置")
    func canvasRestoration() {
        var saved = DisplayProfile()
        saved.canvas.mode = .custom
        saved.canvas.width = 880
        saved.canvas.height = 460
        saved.quota.hideMoney = true
        let expanded = saved.forDashboard(allDisplays: true)
        #expect(expanded.canvas.mode == .fullScreen)
        #expect(expanded.quota.hideMoney && expanded.widgetSpans == saved.widgetSpans)
        #expect(saved.forDashboard(allDisplays: false).canvas == saved.canvas)
        #expect(saved.canvas.mode == .custom && saved.canvas.width == 880)
    }

    @Test("全选时拔掉编辑屏不影响其他屏，全部断开后插回不自动显示")
    func unplug() {
        var state = DashboardPresentationState()
        state.userSelectedTarget()
        state.targetLost(allDisplays: true, hasOtherScreens: true)
        #expect(state.isVisible)
        state.targetLost(allDisplays: true, hasOtherScreens: false)
        #expect(!state.hasTarget && !state.isVisible)
        state.targetChanged(available: true)
        #expect(!state.isVisible)
        state.userSelectedTarget()
        state.targetLost(allDisplays: false, hasOtherScreens: true)
        #expect(!state.isVisible)
    }

    @Test("三块屏幕只为另外两块建窗口，重复通知复用，主次切换与隐藏清理旧窗口")
    @MainActor func reuseAndRetire() throws {
        _ = NSApplication.shared
        let others = DashboardCompanions()
        let screens = (1...3).map { id in
            DashboardDisplay(identity: .init(displayID: UInt32(id), uuid: "test-\(id)"),
                             frame: CGRect(x: -id * 400, y: 0, width: 400, height: 240))
        }
        func reconcile(_ excluded: Int, _ displays: [DashboardDisplay]) {
            others.reconcile(displays, excluding: screens[excluded].identity, pinned: false) { _ in
                DashboardWindow(content: NSView())
            }
        }
        reconcile(0, screens)
        #expect(others.windows.count == 2)
        let existing = try #require(others.windows[screens[2].identity])
        #expect(existing.frame == screens[2].frame)
        reconcile(0, screens)
        #expect(others.windows[screens[2].identity] === existing)
        var rotated = screens[2]
        rotated.frame = CGRect(x: -240, y: -160, width: 240, height: 400)
        reconcile(1, [screens[1], rotated])
        #expect(others.windows.count == 1)
        #expect(others.windows[rotated.identity] === existing)
        #expect(existing.frame == rotated.frame)
        reconcile(2, [rotated, screens[1]])
        #expect(!existing.isVisible)
        #expect(others.windows.count == 1 && others.windows[screens[1].identity] != nil)
        reconcile(2, [])
        #expect(others.windows.isEmpty)
    }
}
