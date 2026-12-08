import AppKit
import Combine
import SwiftUI

/// 应用委托：装配各服务、管理窗口与菜单栏，确保菜单栏 / 偏好设置 / 画面三端严格同步
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let binder = DisplayBinder()
    private let metrics = MetricsService()
    private let network = NetworkStatusService()
    private let settings = AppSettings.shared
    private let profiles = ProfileStoreModel.shared
    private var window: DashboardWindow!
    private var picker: ScreenPickerCoordinator?
    private var hadTarget = false
    private var prefsWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []
    private var visible = true
    private var hostingRoot: NSHostingView<AnyView>?

    private var appearanceObserver: NSKeyValueObservation?
    private var menubarIconAppearance: NSAppearance.Name?
    private var menubarIconCache: [String: NSImage] = [:]
    private var appearanceDebounce: DispatchWorkItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("launch version=\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") log=\(Log.logURL.path)")
        NSApp.setActivationPolicy(.accessory)   // 菜单栏应用，不显示 Dock 图标
        setupWindow()
        setupStatusItem()
        setupHotkey()
        metrics.start(interval: settings.refreshInterval)

        // 网络状态按事件更新（NWPathMonitor），截图回归可用 BARDESK_NET_STATE 模拟
        if let simulated = ProcessInfo.processInfo.environment["BARDESK_NET_STATE"].flatMap(NetworkState.parseSimulated) {
            metrics.updateNetworkState(simulated, interface: simulated == .connected(.wired) ? "en0" : (simulated == .connected(.wifi) ? "en1" : nil))
            Log.warn("network state simulated for screenshot: \(simulated.title)")
        } else {
            network.onUpdate = { [weak self] state, iface in
                self?.metrics.updateNetworkState(state, interface: iface)
                Log.info("network state -> \(state.title) iface=\(iface ?? "-")")
            }
            network.start()
        }

        picker = ScreenPickerCoordinator { [weak self] screen in
            guard let self else { return }
            self.binder.bind(to: screen)
            self.visible = true
            self.window.attach(to: screen)
            self.window.pinned = self.settings.pinned
            self.window.show()
            self.rebuildMenu()
        }

        scheduleDebugCapturesIfRequested()

        // 未选屏前不显示贴屏窗口
        window.hide()
        if binder.bindInitial() {
            observe()
            if let screen = binder.target {
                hadTarget = true
                window.attach(to: screen)
                window.pinned = settings.pinned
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
        network.stop()
    }

    // MARK: - 装配

    private func setupWindow() {
        let root = DashboardRoot(metrics: metrics, binder: binder)
            .environment(\.bardeskOpenPrefs, { [weak self] in self?.openPreferences() })
        let hosting = NSHostingView(rootView: AnyView(root))
        hostingRoot = hosting
        window = DashboardWindow(content: hosting)
        window.pinned = settings.pinned
        window.onCommandComma = { [weak self] in self?.openPreferences() }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            applyMenubarIcon(for: button.effectiveAppearance)
            // 多屏菜单栏外观各异时 KVO 会短时间连发，做轻量防抖避免重复读图与刷日志
            appearanceObserver = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] button, _ in
                let appearance = button.effectiveAppearance
                Task { @MainActor [weak self] in
                    self?.scheduleMenubarIconUpdate(for: appearance)
                }
            }
        }
        rebuildMenu()
    }

    private func scheduleMenubarIconUpdate(for appearance: NSAppearance) {
        appearanceDebounce?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.applyMenubarIcon(for: appearance)
        }
        appearanceDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        let hotkeyLabel = HotkeyService.shared.current.label
        let toggle = NSMenuItem(
            title: visible ? "隐藏 bardesk  (\(hotkeyLabel))" : "显示 bardesk  (\(hotkeyLabel))",
            action: #selector(toggleVisible),
            keyEquivalent: ""
        )
        toggle.target = self
        menu.addItem(toggle)

        if HotkeyService.shared.registrationFailed {
            let warn = NSMenuItem(title: "⚠ 回桌键 \(hotkeyLabel) 冲突，请在偏好中更换", action: #selector(openPreferences), keyEquivalent: "")
            warn.target = self
            menu.addItem(warn)
        }
        menu.addItem(.separator())

        let currentProfile = binder.target.map { profiles.profile(for: $0.displayID) } ?? DisplayProfile()

        let skinItem = NSMenuItem(title: "皮肤", action: nil, keyEquivalent: "")
        let skinMenu = NSMenu()
        for item in Skin.allCases {
            let mi = NSMenuItem(title: item.title, action: #selector(switchSkin(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = item.rawValue
            mi.state = item == currentProfile.skin ? .on : .off
            skinMenu.addItem(mi)
        }
        skinItem.submenu = skinMenu
        menu.addItem(skinItem)

        let bgItem = NSMenuItem(title: "背景", action: nil, keyEquivalent: "")
        let bgMenu = NSMenu()
        for theme in BackgroundTheme.allCases {
            let item = NSMenuItem(title: theme.title, action: #selector(switchBackground(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = theme.rawValue
            item.state = theme.rawValue == currentProfile.background ? .on : .off
            bgMenu.addItem(item)
        }
        bgItem.submenu = bgMenu
        menu.addItem(bgItem)

        let screensItem = NSMenuItem(title: "屏幕", action: nil, keyEquivalent: "")
        let screensMenu = NSMenu()
        for screen in binder.screens {
            let item = NSMenuItem(
                title: "\(screen.localizedName) · \(Int(screen.frame.width))×\(Int(screen.frame.height))",
                action: #selector(switchScreen(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = screen.displayID
            item.state = screen.displayID == binder.target?.displayID ? .on : .off
            screensMenu.addItem(item)
        }
        screensItem.submenu = screensMenu
        menu.addItem(screensItem)

        let reselect = NSMenuItem(title: "重新选屏…", action: #selector(showPickerAction), keyEquivalent: "")
        reselect.target = self
        menu.addItem(reselect)

        let pin = NSMenuItem(title: "保持置顶（盖住菜单栏）", action: #selector(togglePinned), keyEquivalent: "")
        pin.target = self
        pin.state = settings.pinned ? .on : .off
        menu.addItem(pin)

        menu.addItem(.separator())
        let prefs = NSMenuItem(title: "偏好设置…", action: #selector(openPreferences), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)

        let logs = NSMenuItem(title: "打开日志文件", action: #selector(openLogs), keyEquivalent: "")
        logs.target = self
        menu.addItem(logs)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出 bardesk", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func applyMenubarIcon(for appearance: NSAppearance) {
        let name = appearance.bestMatch(from: [.darkAqua, .aqua])
        guard name != menubarIconAppearance, let button = statusItem.button else { return }
        menubarIconAppearance = name
        let resource = name == .darkAqua ? "menubar-dark" : "menubar-light"
        if let cached = menubarIconCache[resource] {
            button.image = cached
            return
        }
        if let url = Resources.url(forResource: resource, withExtension: "png"), let image = NSImage(contentsOf: url) {
            image.size = NSSize(width: 18, height: 18)
            menubarIconCache[resource] = image
            button.image = image
            Log.info("menubar icon applied: \(resource)")
        } else {
            button.image = NSImage(systemSymbolName: "rectangle.bottomthird.inset.filled", accessibilityDescription: "bardesk")
            Log.warn("menubar icon resource missing, using symbol fallback")
        }
    }

    private func setupHotkey() {
        HotkeyService.shared.onToggle = { [weak self] in self?.toggleVisible() }
        let preset = HotkeyService.presets[settings.hotkeyIndex]
        if HotkeyService.shared.register(preset) {
            Log.info("hotkey registered \(preset.label)")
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
                    let profile = self.profiles.profile(for: screen.displayID)
                    Log.info("display \(screen.displayID) profile: skin=\(profile.skin.rawValue) background=\(profile.background) layout=\(profile.layout.rawValue) scale=\(profile.scale)")
                    self.window.attach(to: screen)
                    self.window.pinned = self.settings.pinned
                    if self.visible { self.window.show(); Log.info("window shown on \(screen.localizedName)") }
                } else {
                    self.window.hide()
                    Log.warn("window hidden (no target)")
                    if self.hadTarget { Log.warn("showing screen picker"); self.showPicker() }
                }
                self.rebuildMenu()
            }
            .store(in: &cancellables)

        binder.$screens
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        // 偏好设置或菜单栏修改皮肤/背景/布局/缩放后，同步刷新菜单栏勾选项
        profiles.$revision
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        // 保持置顶：菜单栏与偏好设置双向同步
        settings.$pinned
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] pinned in
                guard let self else { return }
                self.window.pinned = pinned
                Log.info("pinned=\(pinned)")
                self.rebuildMenu()
            }
            .store(in: &cancellables)

        // 刷新间隔变更：立即重启指标定时器
        settings.$refreshInterval
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] interval in
                guard let self else { return }
                self.metrics.start(interval: interval)
                Log.info("refresh interval -> \(interval)s")
            }
            .store(in: &cancellables)

        // 热键变更：同步更新菜单提示
        settings.$hotkeyIndex
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        // 目标屏分辨率/旋转/排列变化：重新贴附并锁定新 frame
        NotificationCenter.default.publisher(for: .bardeskDisplayReattached)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, let screen = self.binder.target else { return }
                self.window.attach(to: screen)
                self.window.pinned = self.settings.pinned
                if self.visible { self.window.show() }
                self.rebuildMenu()
                Log.info("reattached on \(screen.localizedName) frame=\(Int(screen.frame.width))x\(Int(screen.frame.height))")
            }
            .store(in: &cancellables)
    }

    // MARK: - 调试截图辅助

    private func scheduleDebugCapturesIfRequested() {
        let env = ProcessInfo.processInfo.environment
        if let out = env["BARDESK_SELF_CAPTURE"] {
            let delay = env["BARDESK_CAPTURE_DELAY"].flatMap(Double.init) ?? 3
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                Self.capture(window: self.window, to: out)
            }
        }
        if let out = env["BARDESK_MENU_CAPTURE"] {
            let target = env["BARDESK_MENU_TARGET"] ?? "root"
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, let button = self.statusItem.button else { return }
                let timer = Timer(timeInterval: 0.9, repeats: false) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.captureMenuRegion(to: out)
                        self.statusItem.menu?.cancelTracking()
                        self.statusItem.menu?.items.forEach { $0.submenu?.cancelTracking() }
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
                if target == "root" {
                    button.performClick(nil)
                } else if let item = self.statusItem.menu?.items.first(where: { $0.title == target }),
                          let window = button.window {
                    let rect = button.convert(button.bounds, to: nil)
                    let anchor = window.convertToScreen(rect)
                    item.submenu?.popUp(positioning: nil, at: NSPoint(x: anchor.minX, y: anchor.minY), in: nil)
                }
            }
        }
        if let out = env["BARDESK_PREFS_CAPTURE"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.openPreferences()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    if let w = self?.prefsWindow { Self.capture(window: w, to: out) }
                }
            }
        }
    }

    @available(macOS, deprecated: 14.0, message: "Debug self-capture only")
    static func capture(window: NSWindow, to path: String) {
        guard let img = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.boundsIgnoreFraming, .bestResolution]),
              let tiff = NSImage(cgImage: img, size: .zero).tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    @available(macOS, deprecated: 14.0, message: "Debug menu capture only")
    private func captureMenuRegion(to path: String) {
        guard let button = statusItem.button, let screen = button.window?.screen ?? NSScreen.main else { return }
        let rectInWindow = button.convert(button.bounds, to: nil)
        guard let anchor = button.window?.convertToScreen(rectInWindow) else { return }
        let origin = NSPoint(x: anchor.midX - 450, y: anchor.minY - 900)
        let rect = NSRect(origin: origin, size: NSSize(width: 900, height: 900 + anchor.height))
        let flipped = NSRect(x: rect.minX, y: screen.frame.maxY - rect.maxY + screen.frame.minY, width: rect.width, height: rect.height)
        let mainHeight = NSScreen.screens[0].frame.height
        let cgRect = NSRect(x: flipped.minX, y: mainHeight - flipped.maxY, width: flipped.width, height: flipped.height)
        guard let img = CGWindowListCreateImage(cgRect, .optionOnScreenOnly, kCGNullWindowID, [.bestResolution]),
              let tiff = NSImage(cgImage: img, size: .zero).tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    // MARK: - 动作

    @objc private func toggleVisible() {
        visible.toggle()
        if visible { window.show() } else { window.hide() }
        Log.info("toggle visible=\(visible)")
        rebuildMenu()
    }

    @objc private func togglePinned() {
        settings.pinned.toggle()
    }

    @objc private func switchScreen(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? CGDirectDisplayID,
              let screen = binder.screens.first(where: { $0.displayID == id }) else { return }
        binder.bind(to: screen)
    }

    @objc private func switchSkin(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let skin = Skin(rawValue: raw), let id = binder.target?.displayID else { return }
        profiles.setSkin(skin, for: id)
        Log.info("skin -> \(skin.rawValue) for display \(id)")
    }

    @objc private func switchBackground(_ sender: NSMenuItem) {
        guard let theme = (sender.representedObject as? String).flatMap(BackgroundTheme.init(rawValue:)),
              let id = binder.target?.displayID else { return }
        profiles.setBackground(theme, for: id)
        Log.info("background -> \(theme.rawValue) for display \(id)")
    }

    @objc private func showPickerAction() { showPicker() }

    private func showPicker() {
        Log.info("screen picker shown")
        picker?.show(screens: binder.screens, recommended: binder.autoCandidate())
    }

    @objc func openPreferences() {
        if prefsWindow == nil {
            let view = PreferencesView(binder: binder)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 620),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.minSize = NSSize(width: 480, height: 560)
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

/// 窗口根视图：根据目标屏、适配档与全局网络模式渲染指标页。
/// 不直接订阅 metrics，避免每秒刷新触发根级 GeometryReader、UserDefaults 解码与静态背景重算。
struct DashboardRoot: View {
    private struct EnvOverrides {
        let layout: LayoutMode?
        let scale: Double?
        let background: String?
        let skin: Skin?
        let netPref: NetworkDisplayPreference?

        init() {
            let env = ProcessInfo.processInfo.environment
            if env["BARDESK_LAYOUT"] == "regular" {
                layout = .regular
            } else if env["BARDESK_LAYOUT"] == "compact" {
                layout = .compact
            } else {
                layout = nil
            }
            scale = env["BARDESK_SCALE_FACTOR"].flatMap(Double.init)
            background = env["BARDESK_BACKGROUND"] ?? env["BARDESK_THEME"]
            skin = env["BARDESK_SKIN"].flatMap(Skin.init(rawValue:))
            if env["BARDESK_NET_MODE"] == "status" || env["BARDESK_NET_STATE"] != nil {
                netPref = .statusOnly
            } else if env["BARDESK_NET_MODE"] == "traffic" {
                netPref = .auto
            } else {
                netPref = nil
            }
        }
    }

    private static let envOverrides = EnvOverrides()

    let metrics: MetricsService
    @ObservedObject var binder: DisplayBinder
    @ObservedObject private var profiles = ProfileStoreModel.shared
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.bardeskOpenPrefs) private var openPrefs

    var body: some View {
        GeometryReader { geo in
            let _ = profiles.revision
            let screen = binder.target
            let id = screen?.displayID ?? 0
            let profile = profiles.profile(for: id)
            let ov = Self.envOverrides
            let layout: LayoutMode = ov.layout ?? screen.map { profile.resolveLayout(for: $0) } ?? .compact
            let effectiveScale = ov.scale ?? profile.scale
            let baseDivisor: CGFloat = layout == .regular ? 40 : 24
            let unit = geo.size.height / baseDivisor * CGFloat(effectiveScale)
            let background = ov.background ?? profile.background
            let skin = ov.skin ?? profile.skin
            let netPref = ov.netPref ?? settings.networkDisplay

            MetricsPage(
                metrics: metrics,
                layout: layout,
                unit: unit,
                scale: CGFloat(effectiveScale),
                size: geo.size,
                background: background,
                skin: skin,
                networkPreference: netPref
            )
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
