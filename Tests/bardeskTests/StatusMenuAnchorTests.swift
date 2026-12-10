import Foundation
import Testing
@testable import bardesk

@Suite("菜单栏图标弹出定位")
struct StatusMenuAnchorTests {
    @Test("图标被重排或代理显示时，横向使用实际点击位置")
    func reorderedStatusItem() {
        let staleFrame = CGRect(x: 260, y: 1056, width: 24, height: 24)
        let anchor = StatusMenuAnchor.fallbackLocation(buttonFrame: staleFrame, clickLocation: CGPoint(x: 104, y: 1068))
        #expect(anchor == CGPoint(x: 92, y: 1056))
    }

    @Test("副屏负坐标与不同垂直排列不沿用原屏幕位置，也不乘 Retina 比例")
    func relocatedAcrossDisplays() {
        let staleFrame = CGRect(x: 1800, y: 1056, width: 28, height: 24)
        #expect(StatusMenuAnchor.fallbackLocation(buttonFrame: staleFrame, clickLocation: CGPoint(x: -1300, y: 600))
                == CGPoint(x: -1314, y: 588))
        #expect(StatusMenuAnchor.fallbackLocation(buttonFrame: staleFrame, clickLocation: CGPoint(x: 2700, y: 1800))
                == CGPoint(x: 2686, y: 1788))
    }

    @Test("正常左右键与键盘打开沿用按钮位置，容忍边缘两点误差")
    func actualButtonAndKeyboard() {
        let frame = CGRect(x: 100, y: 1056, width: 24, height: 24)
        for click in [CGPoint(x: 112, y: 1068), CGPoint(x: 99, y: 1068), CGPoint(x: 125, y: 1068)] {
            #expect(StatusMenuAnchor.fallbackLocation(buttonFrame: frame, clickLocation: click) == nil)
        }
        #expect(StatusMenuAnchor.fallbackLocation(buttonFrame: frame, clickLocation: nil) == nil)
    }
}
