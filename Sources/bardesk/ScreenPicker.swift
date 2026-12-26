import AppKit
import SwiftUI

/// 首次启动或用户主动请求时显示；断屏不会强制弹出。
@MainActor
final class ScreenPickerCoordinator: NSObject {
    static let presentationLevel = NSWindow.Level(rawValue: DashboardWindow.pinnedLevel.rawValue + 2)
    static let flashLevel = NSWindow.Level(rawValue: DashboardWindow.pinnedLevel.rawValue + 1)
    private var window: NSWindow?
    private var coveredDisplayID: CGDirectDisplayID?
    var presentedWindow: NSWindow? { window }
    private let onSelectAll: (() -> Void)?
    private let onSelect: (NSScreen) -> Void
    private var flash: FlashWindow?
    /// 当前界面语言（随偏好即时更新）
    var table: L10nTable {
        didSet { refreshTitle() }
    }

    init(table: L10nTable, onSelectAll: (() -> Void)? = nil, onSelect: @escaping (NSScreen) -> Void) {
        self.table = table
        self.onSelectAll = onSelectAll
        self.onSelect = onSelect
    }

    /// 语言切换后同步窗口标题
    func refreshTitle() {
        window?.title = table.t(.pickerWindowTitle)
    }

    func show(screens: [NSScreen], recommended: NSScreen?, coveredDisplayID: CGDirectDisplayID? = nil) {
        self.coveredDisplayID = coveredDisplayID
        configure(screens: screens, recommended: recommended)
        guard let window, !screens.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        Log.info("screen picker presented level=\(window.level.rawValue) frame=\(NSStringFromRect(window.frame))")
    }

    /// 清单变化时只刷新已打开的面板，不抢焦点、不自动打开。
    func refresh(screens: [NSScreen], recommended: NSScreen?) {
        guard window?.isVisible == true else { return }
        configure(screens: screens, recommended: recommended)
    }

    private func configure(screens: [NSScreen], recommended: NSScreen?) {
        guard let id = ScreenPickerPlacement.preferredDisplayID(available: screens.map(\.displayID),
                                                               main: NSScreen.main?.displayID, covered: coveredDisplayID),
              let screen = screens.first(where: { $0.displayID == id }) else {
            hide()
            return
        }
        let view = ScreenPickerView(
            screens: screens,
            recommended: recommended,
            onHover: { [weak self] screen in self?.flash(screen, briefly: true) },
            onSelectAll: onSelectAll.map { selectAll in
                { [weak self] in
                    self?.hide()
                    selectAll()
                }
            },
            onSelect: { [weak self] screen in
                self?.hide()
                self?.onSelect(screen)
            }
        ).environment(\.l10n, table)
        let height = max(240, (onSelectAll == nil ? 128 : 166) + 76 * CGFloat(screens.count))
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: height),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window = panel
        }
        guard let window else { return }
        window.level = Self.presentationLevel
        window.title = table.t(.pickerWindowTitle)
        window.contentView = NSHostingView(rootView: view)
        let desired = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 500, height: height)).size
        window.setFrame(ScreenPickerPlacement.frame(windowSize: desired, visibleFrame: screen.visibleFrame), display: true)
    }

    func hide() {
        flash?.orderOut(nil)
        flash = nil
        window?.orderOut(nil)
    }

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
        level = ScreenPickerCoordinator.flashLevel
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
    let onSelectAll: (() -> Void)?
    let onSelect: (NSScreen) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(l10n.t(.pickerTitle)).font(.title3.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let onSelectAll {
                        allDisplaysRow(action: onSelectAll)
                    }
                    Text(l10n.t(.pickerBody))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    ForEach(screens, id: \.displayID) { screen in
                        ScreenRow(
                            screen: screen,
                            isRecommended: screen.displayID == recommended?.displayID,
                            isMain: screen.displayID == NSScreen.main?.displayID,
                            onHover: { onHover(screen) },
                            onSelect: { onSelect(screen) }
                        )
                    }
                }
            }
        }
        .padding(20)
    }

    private func allDisplaysRow(action: @escaping () -> Void) -> some View {
        let hotkey = HotkeyService.shared
        let hint = hotkey.registrationFailed ? l10n.t(.pickerAllMenu) : l10n.f(.pickerAllShortcut, hotkey.current.label)
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(hint).font(.headline)
                Text(l10n.t(.menuAllScreensHelp))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(l10n.t(.pickerChooseAll), action: action)
                .buttonStyle(.borderedProminent)
                .fixedSize()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.10)))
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
            let aspect = max(1, screen.frame.width) / max(1, screen.frame.height)
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1.5)
                .background(Color.accentColor.opacity(0.12))
                .aspectRatio(aspect, contentMode: .fit)
                .frame(width: 72, height: 46)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(screen.displayName(l10n))
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(screen.displayName(l10n))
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
