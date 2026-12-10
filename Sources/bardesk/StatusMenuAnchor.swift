import Foundation

/// 坐标统一为 AppKit 的屏幕点；不转换为像素，也不假设主屏位于原点。
enum StatusMenuAnchor {
    /// 正常点击交给按钮的本地坐标定位；代理图标与原按钮不重合时才回退。
    static func fallbackLocation(buttonFrame: CGRect, clickLocation: CGPoint?) -> CGPoint? {
        guard let click = clickLocation, click.x.isFinite, click.y.isFinite,
              buttonFrame.width > 0, buttonFrame.height > 0,
              !buttonFrame.insetBy(dx: -2, dy: -2).contains(click) else { return nil }
        let sameRow = click.y >= buttonFrame.minY - 2 && click.y <= buttonFrame.maxY + 2
        return CGPoint(x: click.x - buttonFrame.width / 2,
                       y: sameRow ? buttonFrame.minY : click.y - buttonFrame.height / 2)
    }
}
