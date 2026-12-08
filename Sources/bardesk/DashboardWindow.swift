import AppKit
import SwiftUI

/// 贴屏窗口：无边框、默认置顶、可加入所有 Space、不抢键盘焦点
final class DashboardWindow: NSWindow {
    var onCommandComma: (() -> Void)?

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
    var pinned: Bool = true {
        didSet { level = pinned ? DashboardWindow.pinnedLevel : .normal }
    }

    private var lockFrame: NSRect?

    /// 贴附到指定屏幕的全区域，并锁定：之后任何 setFrame 都被强制回到该屏幕 frame
    func attach(to screen: NSScreen) {
        lockFrame = screen.frame
        super.setFrame(screen.frame, display: true)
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
