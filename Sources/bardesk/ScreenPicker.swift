import AppKit
import SwiftUI

/// 首次启动 / 目标屏消失时的选屏面板：列出所有屏幕，悬停时在对应屏上闪一下色块，点击选中并记住
@MainActor
final class ScreenPickerCoordinator: NSObject {
    private var window: NSWindow?
    private let onSelect: (NSScreen) -> Void
    private var flash: FlashWindow?

    init(onSelect: @escaping (NSScreen) -> Void) {
        self.onSelect = onSelect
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
        let height = max(240, 128 + 78 * CGFloat(screens.count))
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 500, height: height),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            w.title = "bardesk · 选择要覆盖的屏幕"
            w.contentView = NSHostingView(rootView: view)
            w.center()
            w.isReleasedWhenClosed = false
            window = w
        } else {
            window?.contentView = NSHostingView(rootView: view)
            window?.setContentSize(NSSize(width: 500, height: height))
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
    let screens: [NSScreen]
    let recommended: NSScreen?
    let onHover: (NSScreen) -> Void
    let onSelect: (NSScreen) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("bardesk 要覆盖哪块屏幕？").font(.title3.bold())
            Text("选择后 bardesk 会记住这块屏；只有它被移除时才会再次询问。")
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
                    Text(screen.localizedName)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if isMain {
                        Text("主屏")
                            .font(.caption2)
                            .fixedSize()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.2))
                            .cornerRadius(4)
                    }
                    if isRecommended {
                        Text("推荐 · 长条屏")
                            .font(.caption2)
                            .fixedSize()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.25))
                            .cornerRadius(4)
                    }
                }
                Text("\(Int(screen.frame.width)) × \(Int(screen.frame.height)) 点\(screen.backingScaleFactor > 1 ? " · Retina" : "")")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            Button("选择此屏", action: onSelect)
                .buttonStyle(.borderedProminent)
                .fixedSize()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
        .onHover { hovering in if hovering { onHover() } }
    }
}
