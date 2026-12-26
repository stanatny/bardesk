import AppKit
import SwiftUI

/// 贴屏窗口：无边框、默认置顶、可加入所有 Space、不抢键盘焦点。
/// 几何由 lockFrame 锁定到目标屏（或屏内自定义画布）；临时解锁后允许拖动与边缘缩放，再次锁定时写回适配档。
final class DashboardWindow: NSWindow {
    var onCommandComma: (() -> Void)?
    var contextMenuProvider: (() -> NSMenu?)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .rightMouseDown, let menu = contextMenuProvider?(), let contentView {
            NSMenu.popUpContextMenu(menu, with: event, for: contentView)
            return
        }
        super.sendEvent(event)
    }

    init(content: NSView) {
        super.init(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        // 宿主视图直接做 contentView；窗口尺寸由 lockFrame 锁定为目标屏，不受 SwiftUI 反尺寸影响
        content.autoresizingMask = [.width, .height]
        contentView = content
        isOpaque = true
        backgroundColor = .black
        level = DashboardWindow.pinnedLevel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isMovableByWindowBackground = false
        isMovable = false
        hidesOnDeactivate = false
        hasShadow = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false
    }

    /// 允许成为 key window，这样 ⌘, 等快捷键在窗口内可用；但不主动成为 main
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// 置顶时使用的层级：高于菜单栏（NSStatusWindowLevel）与 Dock，能完全盖住目标屏
    static let pinnedLevel = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)

    /// 置顶开关
    private var isPinned = true

    var pinned: Bool {
        get { isPinned }
        set {
            isPinned = newValue
            level = isPinned ? DashboardWindow.pinnedLevel : .normal
        }
    }

    private var lockFrame: NSRect?

    static func resolveFrame(for screen: NSScreen, canvas: CanvasConfig) -> NSRect {
        resolveFrame(screenFrame: screen.frame, canvas: canvas)
    }

    /// 解析画布在屏幕上的矩形：整屏贴附，或「宽高 + 九宫格锚点 + 偏移」并整体夹在屏幕内
    static func resolveFrame(screenFrame: NSRect, canvas: CanvasConfig) -> NSRect {
        guard canvas.mode == .custom else { return screenFrame }
        let config = canvas.clamped()
        let size = CGSize(width: min(config.width, screenFrame.width), height: min(config.height, screenFrame.height))
        let origin = config.anchor.origin(canvas: size, screen: screenFrame, offsetX: config.offsetX, offsetY: config.offsetY)
        let clamped = NSPoint(
            x: min(max(origin.x, screenFrame.minX), screenFrame.maxX - size.width),
            y: min(max(origin.y, screenFrame.minY), screenFrame.maxY - size.height)
        )
        return NSRect(origin: clamped, size: size)
    }

    /// 贴附到指定屏幕（或其中的自定义画布）并锁定：之后任何 setFrame 都被强制回到该矩形
    func attach(to screen: NSScreen, canvas: CanvasConfig) {
        attach(to: screen.frame, canvas: canvas)
    }

    func attach(to screenFrame: NSRect, canvas: CanvasConfig) {
        let frame = Self.resolveFrame(screenFrame: screenFrame, canvas: canvas)
        lockFrame = frame
        setEditing(false)
        applyShape(canvas: canvas)
        super.setFrame(frame, display: true)
    }

    /// 临时解锁：允许在窗口内拖动、拖边缘缩放；再次 attach 时恢复锁定
    func unlockForEditing() {
        lockFrame = nil
        setEditing(true)
    }

    var isLocked: Bool { lockFrame != nil }

    private func setEditing(_ editable: Bool) {
        if editable {
            styleMask.insert(.resizable)
        } else {
            styleMask.remove(.resizable)
        }
        isMovable = editable
        isMovableByWindowBackground = editable
    }

    /// 自定义画布带圆角时窗口透明并由 SwiftUI 内容裁出圆角
    private func applyShape(canvas: CanvasConfig) {
        let radius = canvas.mode == .custom ? canvas.cornerRadius : 0
        isOpaque = radius <= 0
        backgroundColor = radius > 0 ? .clear : .black
        hasShadow = radius > 0
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        // contentView 的 frame 由窗口自己管理（窗口内坐标），不要手动改
        super.setFrame(lockFrame ?? frameRect, display: flag)
    }

    func show() {
        orderFrontRegardless()
    }

    func hide() {
        orderOut(nil)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // ⌘, 打开偏好设置
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "," {
            onCommandComma?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

extension CanvasConfig {
    /// 把用户拖动 / 缩放出来的窗口矩形换算回「尺寸 + 九宫格锚点 + 偏移」（偏移向下为正）
    static func capture(windowFrame: NSRect, screenFrame: NSRect, previous: CanvasConfig) -> CanvasConfig {
        var next = previous
        next.mode = .custom
        next.width = Double(min(windowFrame.width, screenFrame.width))
        next.height = Double(min(windowFrame.height, screenFrame.height))
        let relativeX = screenFrame.width > 0 ? (windowFrame.midX - screenFrame.minX) / screenFrame.width : 0.5
        let relativeY = screenFrame.height > 0 ? (windowFrame.midY - screenFrame.minY) / screenFrame.height : 0.5   // AppKit y 向上
        let column = relativeX < 1.0 / 3.0 ? 0 : (relativeX < 2.0 / 3.0 ? 1 : 2)
        let lineFromBottom = relativeY < 1.0 / 3.0 ? 0 : (relativeY < 2.0 / 3.0 ? 1 : 2)
        next.anchor = CanvasAnchor(rawValue: (2 - lineFromBottom) * 3 + column) ?? .center
        next = next.clamped()
        let size = CGSize(width: min(next.width, screenFrame.width), height: min(next.height, screenFrame.height))
        let anchorOrigin = next.anchor.origin(canvas: size, screen: screenFrame, offsetX: 0, offsetY: 0)
        next.offsetX = Double(windowFrame.minX - anchorOrigin.x)
        next.offsetY = Double(anchorOrigin.y - windowFrame.minY)
        return next.clamped()
    }
}
