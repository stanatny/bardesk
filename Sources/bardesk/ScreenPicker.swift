import AppKit
import SwiftUI

/// 首次启动 / 目标屏消失时的选屏面板：列出所有屏幕，悬停时在对应屏上闪一下色块，点击选中并记住
@MainActor
final class ScreenPickerCoordinator: NSObject {
    private var window: NSWindow?
    private let onSelect: (NSScreen) -> Void
    private var flash: FlashWindow?
    /// 当前界面语言（随偏好即时更新）
    var table: L10nTable {
        didSet { refreshTitle() }
    }

    init(table: L10nTable, onSelect: @escaping (NSScreen) -> Void) {
        self.table = table
        self.onSelect = onSelect
    }

    /// 语言切换后同步窗口标题
    func refreshTitle() {
        window?.title = table.t(.pickerWindowTitle)
    }

    func show(screens: [NSScreen], recommended: NSScreen?) {
        let view = ScreenPickerView(
            screens: screens,
            recommended: recommended,
            onHover: { [weak self] screen in self?.flash(screen, briefly: true) },
            onSelect: { [weak self] screen in
                self?.window?.close()
                self?.onSelect(screen)
            }
        )
        .environment(\.l10n, table)
        let height = max(240, 128 + 78 * CGFloat(screens.count))
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 500, height: height),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            w.title = table.t(.pickerWindowTitle)
            w.contentView = NSHostingView(rootView: view)
            w.center()
            w.isReleasedWhenClosed = false
            window = w
        } else {
            window?.contentView = NSHostingView(rootView: view)
            window?.setContentSize(NSSize(width: 500, height: height))
            window?.title = table.t(.pickerWindowTitle)
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func hide() { window?.close() }

    /// 在指定屏上闪一下色块，帮助用户确认是哪一块
    func flash(_ screen: NSScreen, briefly: Bool) {
        flash?.orderOut(nil)
        let w = FlashWindow(screen: screen)
        w.orderFrontRegardless()
        flash = w
        if briefly {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak w] in w?.orderOut(nil) }
        }
    }
}

final class FlashWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        level = .statusBar   // 略低于 bardesk 置顶层，高于普通窗口
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.systemTeal.withAlphaComponent(0.55).cgColor
        view.layer?.borderWidth = 6
        view.layer?.borderColor = NSColor.systemTeal.cgColor
        contentView = view
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }
    override var canBecomeKey: Bool { false }
}

struct ScreenPickerView: View {
    @Environment(\.l10n) private var l10n
    let screens: [NSScreen]
    let recommended: NSScreen?
    let onHover: (NSScreen) -> Void
    let onSelect: (NSScreen) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(l10n.t(.pickerTitle)).font(.title3.bold())
            Text(l10n.t(.pickerBody))
                .font(.caption)
                .foregroundColor(.secondary)
            ForEach(screens, id: \.displayID) { screen in
                ScreenRow(
                    screen: screen,
                    isRecommended: screen == recommended,
                    isMain: screen == NSScreen.main,
                    onHover: { onHover(screen) },
                    onSelect: { onSelect(screen) }
                )
            }
            Spacer(minLength: 0)
        }
        .padding(20)
    }
}

private struct ScreenRow: View {
    @Environment(\.l10n) private var l10n
    let screen: NSScreen
    let isRecommended: Bool
    let isMain: Bool
    let onHover: () -> Void
    let onSelect: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            // 按屏幕比例画的缩略图
            let aspect = screen.frame.width > 0 ? screen.frame.height / screen.frame.width : 0.5
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1.5)
                .background(Color.accentColor.opacity(0.12))
                .frame(width: 72, height: max(min(72 * aspect, 46), 12))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(screen.displayName(l10n))
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if isMain {
                        Text(l10n.t(.pickerMain))
                            .font(.caption2)
                            .fixedSize()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.2))
                            .cornerRadius(4)
                    }
                    if isRecommended {
                        Text(l10n.t(.pickerRecommended))
                            .font(.caption2)
                            .fixedSize()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.25))
                            .cornerRadius(4)
                    }
                }
                Text(l10n.f(.pickerPoints, Int(screen.frame.width), Int(screen.frame.height)) + (screen.backingScaleFactor > 1 ? l10n.t(.pickerRetina) : ""))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            Button(l10n.t(.pickerChoose), action: onSelect)
                .buttonStyle(.borderedProminent)
                .fixedSize()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
        .onHover { hovering in if hovering { onHover() } }
    }
}
