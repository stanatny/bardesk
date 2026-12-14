import Foundation

/// 选屏面板优先放到未被仪表盘覆盖的可用屏幕，并限制在该屏的可见范围内。
enum ScreenPickerPlacement {
    static func preferredDisplayID(available: [UInt32], main: UInt32?, covered: UInt32?) -> UInt32? {
        if let main, available.contains(main), main != covered { return main }
        if let free = available.first(where: { $0 != covered }) { return free }
        if let main, available.contains(main) { return main }
        return available.first
    }

    static func frame(windowSize: CGSize, visibleFrame: CGRect) -> CGRect {
        let margin: CGFloat = 16
        let width = min(windowSize.width, max(1, visibleFrame.width - margin * 2))
        let height = min(windowSize.height, max(1, visibleFrame.height - margin * 2))
        return CGRect(x: visibleFrame.midX - width / 2, y: visibleFrame.midY - height / 2,
                      width: width, height: height)
    }
}
