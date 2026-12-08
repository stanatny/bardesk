import AppKit
import Combine
import SwiftUI

/// 应用委托：装配各服务、管理窗口与菜单栏
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let binder = DisplayBinder()
    private let metrics = MetricsService()
    private var window: DashboardWindow!
    private var picker: ScreenPickerCoordinator?
    private var hadTarget = false
    private var prefsWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []
    private var visible = true
    private var pinned = true
    private var hostingRoot: NSHostingView<AnyView>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("launch version=\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") log=\(Log.logURL.path)")
        NSApp.setActivationPolicy(.accessory)   // 菜单栏应用，不显示 Dock 图标
        setupWindow()
        setupStatusItem()
        setupHotkey()
        metrics.start()
        picker = ScreenPickerCoordinator { [weak self] screen in
            guard let self else { return }
            self.binder.bind(to: screen)
            self.visible = true
            self.window.attach(to: screen)
            self.window.show()
            self.rebuildMenu()
        }
        // 调试：BARDESK_SELF_CAPTURE=/path.png 时 3 秒后自截本窗口（自家窗口无需屏幕录制权限）
        if let out = ProcessInfo.processInfo.environment["BARDESK_SELF_CAPTURE"] {
            let delay = ProcessInfo.processInfo.environment["BARDESK_CAPTURE_DELAY"].flatMap(Double.init) ?? 3
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                if let img = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(self.window.windowNumber), [.boundsIgnoreFraming, .bestResolution]),
                   let tiff = NSImage(cgImage: img, size: .zero).tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: out))
                }
            }
        }
        // 未选屏前不显示贴屏窗口
        window.hide()
        if binder.bindInitial() {
            observe()
            if let screen = binder.target {
                hadTarget = true
                window.attach(to: screen)
                window.show()
            }
        } else {
            observe()
            showPicker()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        HotkeyService.shared.unregister()
        metrics.stop()
    }

    // MARK: - 装配

    private func setupWindow() {
        let root = DashboardRoot(metrics: metrics, binder: binder)
            .environment(\.bardeskOpenPrefs, { [weak self] in self?.openPreferences() })
        let hosting = NSHostingView(rootView: AnyView(root))
        hostingRoot = hosting
        window = DashboardWindow(content: hosting)
        window.onCommandComma = { [weak self] in self?.openPreferences() }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            // 菜单栏图标：主图标 Tri-bar 的小尺寸版；深色菜单栏用无描边深色版，浅色用带描边版，随系统外观自动切换
            applyMenubarIcon(for: button.effectiveAppearance)
            appearanceObserver = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] button, _ in
                self?.applyMenubarIcon(for: button.effectiveAppearance)
            }
        }
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        let toggle = NSMenuItem(title: visible ? "隐藏 bardesk" : "显示 bardesk", action: #selector(toggleVisible), keyEquivalent: "")
        toggle.keyEquivalentModifierMask = []
        menu.addItem(toggle)
        if let item = statusItem.menu?.items.first, false { _ = item }
        menu.addItem(.separator())
        let bg = NSMenuItem(title: "背景", action: nil, keyEquivalent: "")
        let bgMenu = NSMenu()
        let current = binder.target.map { ProfileStoreModel.shared.profile(for: $0.displayID).background } ?? "nebula"
        for theme in BackgroundTheme.allCases {
            let item = NSMenuItem(title: theme.title, action: #selector(switchBackground(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = theme.rawValue
            item.state = theme.rawValue == current ? .on : .off
            bgMenu.addItem(item)
        }
        bg.submenu = bgMenu
        menu.addItem(bg)
        let screens = NSMenuItem(title: "屏幕", action: nil, keyEquivalent: "")
        let screensMenu = NSMenu()
        for screen in binder.screens {
            let item = NSMenuItem(title: "\(screen.localizedName) · \(Int(screen.frame.width))×\(Int(screen.frame.height))",
                                  action: #selector(switchScreen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = screen.displayID
            item.state = screen.displayID == binder.target?.displayID ? .on : .off
            screensMenu.addItem(item)
        }
        screens.submenu = screensMenu
        menu.addItem(screens)
        let reselect = NSMenuItem(title: "重新选屏…", action: #selector(showPickerAction), keyEquivalent: "")
        reselect.target = self
        menu.addItem(reselect)
        let pin = NSMenuItem(title: "保持置顶（盖住菜单栏）", action: #selector(togglePinned), keyEquivalent: "")
        pin.target = self
        pin.state = pinned ? .on : .off
        menu.addItem(pin)
        menu.addItem(.separator())
        let prefs = NSMenuItem(title: "偏好设置…", action: #selector(openPreferences), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        let logs = NSMenuItem(title: "打开日志文件", action: #selector(openLogs), keyEquivalent: "")
        logs.target = self
        menu.addItem(logs)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出 bardesk", action: #selector(quit), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    private var appearanceObserver: NSKeyValueObservation?
    private var menubarIconAppearance: NSAppearance.Name?

    private func applyMenubarIcon(for appearance: NSAppearance) {
        let name = appearance.bestMatch(from: [.darkAqua, .aqua])
        guard name != menubarIconAppearance, let button = statusItem.button else { return }
        menubarIconAppearance = name
        let resource = name == .darkAqua ? "menubar-dark" : "menubar-light"
        if let url = Resources.url(forResource: resource, withExtension: "png"), let image = NSImage(contentsOf: url) {
            image.size = NSSize(width: 18, height: 18)
            button.image = image
            Log.info("menubar icon applied: \(resource)")
        } else {
            button.image = NSImage(systemSymbolName: "rectangle.bottomthird.inset.filled", accessibilityDescription: "bardesk")
            Log.warn("menubar icon resource missing, using symbol fallback")
        }
    }

    private func setupHotkey() {
        HotkeyService.shared.onToggle = { [weak self] in self?.toggleVisible() }
        if HotkeyService.shared.register(HotkeyService.presets[0]) {
            Log.info("hotkey registered \(HotkeyService.presets[0].label)")
        } else {
            Log.error("hotkey registration failed (in use by another app)")
        }
    }

    private func observe() {
        binder.$target
            .receive(on: RunLoop.main)
            .sink { [weak self] screen in
                guard let self else { return }
                if let screen {
                    self.hadTarget = true
                    self.window.attach(to: screen)
                    if self.visible { self.window.show(); Log.info("window shown on \(screen.localizedName)") }
                } else {
                    self.window.hide()
                    Log.warn("window hidden (no target)")
                    // 目标屏被移除：需要用户重新选择
                    if self.hadTarget { Log.warn("showing screen picker"); self.showPicker() }
                }
                self.rebuildMenu()
            }
            .store(in: &cancellables)
        binder.$screens
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .bardeskPinnedChanged)
            .sink { [weak self] value in
                guard let self, let pinned = value as? Bool else { return }
                self.pinned = pinned
                self.window.pinned = pinned
                self.rebuildMenu()
            }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: .bardeskDisplayReattached)
            .sink { [weak self] _ in
                guard let self, let screen = self.binder.target else { return }
                self.window.attach(to: screen)
                self.window.pinned = self.pinned
                if self.visible { self.window.show() }
                Log.info("reattached on \(screen.localizedName)")
            }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: .bardeskRefreshChanged)
            .sink { [weak self] value in
                guard let self, let interval = value as? Double else { return }
                self.metrics.start(interval: interval)
            }.store(in: &cancellables)
    }

    // MARK: - 动作

    @objc private func toggleVisible() {
        visible.toggle()
        if visible { window.show() } else { window.hide() }
        Log.info("toggle visible=\(visible)")
        rebuildMenu()
    }

    @objc private func togglePinned() {
        pinned.toggle()
        window.pinned = pinned
        Log.info("pinned=\(pinned)")
        rebuildMenu()
    }

    @objc private func switchScreen(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? CGDirectDisplayID,
              let screen = binder.screens.first(where: { $0.displayID == id }) else { return }
        binder.bind(to: screen)
    }

    @objc private func switchBackground(_ sender: NSMenuItem) {
        guard let theme = (sender.representedObject as? String).flatMap(BackgroundTheme.init(rawValue:)),
              let id = binder.target?.displayID else { return }
        ProfileStoreModel.shared.setBackground(theme, for: id)
        rebuildMenu()
    }

    @objc private func showPickerAction() { showPicker() }

    private func showPicker() {
        Log.info("screen picker shown")
        picker?.show(screens: binder.screens, recommended: binder.autoCandidate())
    }

    @objc func openPreferences() {
        if prefsWindow == nil {
            let view = PreferencesView(binder: binder, pinned: pinned)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 420),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "bardesk 偏好设置"
            window.contentView = NSHostingView(rootView: view)
            window.center()
            window.isReleasedWhenClosed = false
            prefsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        prefsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func openLogs() { Log.reveal() }

    @objc private func quit() {
        Log.info("quit")
        NSApp.terminate(nil)
    }
}

/// 窗口根视图：根据目标屏与适配档渲染指标页
struct DashboardRoot: View {
    @ObservedObject var metrics: MetricsService
    @ObservedObject var binder: DisplayBinder
    @ObservedObject private var profiles = ProfileStoreModel.shared
    @Environment(\.bardeskOpenPrefs) private var openPrefs

    var body: some View {
        GeometryReader { geo in
            let screen = binder.target
            let id = screen?.displayID ?? 0
            let profile = profiles.profile(for: id)
            let layout = screen.map { profile.resolveLayout(for: $0) } ?? .compact
            let unit = profile.baseUnit(screenHeight: geo.size.height, effectiveLayout: layout == .regular ? .regular : .compact)
            MetricsPage(metrics: metrics, layout: layout, unit: unit, size: geo.size, background: profile.background)
            // 隐藏按钮承接 ⌘,（窗口为 key 时生效）
            Button("") { openPrefs?() }
                .keyboardShortcut(",", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
        }
    }
}

private struct OpenPrefsKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var bardeskOpenPrefs: (() -> Void)? {
        get { self[OpenPrefsKey.self] }
        set { self[OpenPrefsKey.self] = newValue }
    }
}
