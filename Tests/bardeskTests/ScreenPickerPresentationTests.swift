import AppKit
import Testing
@testable import bardesk

@Suite("选屏窗口层级回归")
@MainActor
struct ScreenPickerPresentationTests {
    @Test("选屏面板必须位于置顶仪表盘和悬停闪光之上")
    func pickerIsReachableAboveDashboard() {
        #expect(ScreenPickerCoordinator.presentationLevel.rawValue > DashboardWindow.pinnedLevel.rawValue)
        #expect(ScreenPickerCoordinator.presentationLevel.rawValue > ScreenPickerCoordinator.flashLevel.rawValue)
    }

    @Test("优先未覆盖屏幕；仅有覆盖屏幕时仍可展示面板")
    func placementChoosesReachableDisplay() {
        #expect(ScreenPickerPlacement.preferredDisplayID(available: [1, 2], main: 1, covered: 1) == 2)
        #expect(ScreenPickerPlacement.preferredDisplayID(available: [1], main: 1, covered: 1) == 1)
        #expect(ScreenPickerPlacement.preferredDisplayID(available: [], main: 1, covered: nil) == nil)
    }

    @Test("竖屏、负坐标和矮屏均不把面板放到可见区之外")
    func placementClampsToVisibleFrame() {
        for available in [CGRect(x: -1080, y: -320, width: 1080, height: 1920),
                          CGRect(x: 1200, y: 300, width: 320, height: 260)] {
            let frame = ScreenPickerPlacement.frame(windowSize: CGSize(width: 500, height: 900), visibleFrame: available)
            #expect(available.contains(frame))
            #expect(frame.width <= available.width && frame.height <= available.height)
        }
    }

    @Test("悬停识别层可覆盖仪表盘但不能挡住选择窗口")
    func hoverHighlightRemainsVisible() {
        #expect(ScreenPickerCoordinator.flashLevel.rawValue > DashboardWindow.pinnedLevel.rawValue)
    }
}
