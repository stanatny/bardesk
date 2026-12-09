import AppKit
import CBridge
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
    private let overrides = LaunchOverrides.current
    private let editing = WindowEditingController()
    private var window: DashboardWindow!
    private var picker: ScreenPickerCoordinator?
    private var hadTarget = false
    private var prefsWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []
    private var visible = true
    /// 最近一次应用到窗口的画布；未变化时不重复 setFrame，避免无关改动引起重绘
    private var appliedCanvas: (displayID: CGDirectDisplayID, screenFrame: NSRect, canvas: CanvasConfig)?

    private var appearanceObserver: NSKeyValueObservation?
    private var menubarIconAppearance: NSAppearance.Name?
    private var menubarIconCache: [String: NSImage] = [:]
    private var appearanceDebounce: DispatchWorkItem?

    private var l10n: L10nTable { L10nTable(lang: settings.resolvedLanguage) }
    /// 调试运行可用 BARDESK_PINNED 覆盖置顶状态（不写入设置）
    private var isPinned: Bool { overrides.pinned ?? settings.pinned }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("launch version=\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") log=\(Log.logURL.path)")
        if overrides.metricsProbe {
            runMetricsProbe()
            return
        }
        NSApp.setActivationPolicy(.accessory)   // 菜单栏应用，不显示 Dock 图标
        setupWindow()
        setupStatusItem()
        setupHotkey()

        if overrides.previewData {
            // 调试回归：注入固定样例数据与硬件能力（含电池充电模拟态），不启动真实采样
            let hasBattery = overrides.hasBattery ?? true
            metrics.usePreviewCapabilities(HardwareCapabilities(hasBattery: hasBattery))
            metrics.usePreviewSnapshot(PreviewData.snapshot(hasBattery: hasBattery))
        } else {
            metrics.start(interval: settings.refreshInterval)
        }

        // 网络状态按事件更新（NWPathMonitor），截图回归可用 BARDESK_NET_STATE 模拟
        if let simulated = ProcessInfo.processInfo.environment["BARDESK_NET_STATE"].flatMap(NetworkState.parseSimulated) {
            metrics.updateNetworkState(simulated, interface: simulated == .connected(.wired) ? "en0" : (simulated == .connected(.wifi) ? "en1" : nil))
            Log.warn("network state simulated for screenshot: \(simulated.title(l10n))")
        } else {
            network.onUpdate = { [weak self] state, iface in
                guard let self else { return }
                self.metrics.updateNetworkState(state, interface: iface)
                Log.info("network state -> \(state.title(self.l10n)) iface=\(iface ?? "-")")
            }
            network.start()
        }

        picker = ScreenPickerCoordinator(table: l10n) { [weak self] screen in
            guard let self else { return }
            self.binder.bind(to: screen)
            self.visible = true
            self.applyWindowGeometry()
            self.window.show()
            self.rebuildMenu()
        }

        scheduleDebugCapturesIfRequested()

        // 未选屏前不显示贴屏窗口
        window.hide()
        // 先确定目标屏、再订阅：订阅时的首个值就是目标屏。
        // 若先订阅后绑定，首个空值会延后投递，此时已被标记为「有过目标屏」，会被误判成目标屏丢失而闪出选屏面板。
        if let wanted = overrides.screen, let screen = Self.resolveScreen(wanted, in: binder.screens) {
            // 调试运行：直接绑定指定屏，不弹选屏面板，也不写入用户的绑定
            hadTarget = true
            binder.bind(to: screen, persist: false)
            observe()
            if ProcessInfo.processInfo.environment["BARDESK_UNLOCKED"] == "1" {
                // 调试截图：以「临时解锁」态启动，露出窗口顶部的拖动 / 锁定操作条
                DispatchQueue.main.async { [weak self] in self?.unlockWindow() }
            }
        } else {
            if let wanted = overrides.screen {
                Log.warn("BARDESK_SCREEN=\(wanted) matches no screen; falling back to the saved binding")
            }
            let bound = binder.bindInitial()
            hadTarget = bound
            observe()
            if !bound {
                showPicker()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        HotkeyService.shared.unregister()
        metrics.stop()
        network.stop()
        AppleSMCClient.shared.close()
    }

    /// 按 BARDESK_SCREEN 解析目标屏：main = 主屏，其余按 NSScreen.screens 下标
    static func resolveScreen(_ wanted: String, in screens: [NSScreen]) -> NSScreen? {
        let raw = wanted.trimmingCharacters(in: .whitespaces)
        if raw.lowercased() == "main" {
            return NSScreen.main ?? screens.first
        }
        guard let index = Int(raw), screens.indices.contains(index) else { return nil }
        return screens[index]
    }

    // MARK: - 无界面采集验收

    /// 不贴屏、不建菜单栏：只为宽屏全量组件（含合并态）启动数据源，采样若干秒后把结果写入日志并退出
    private func runMetricsProbe() {
        NSApp.setActivationPolicy(.prohibited)
        var widgets = LayoutPreset.wide4x2.widgets
        widgets.append(.thermalPower)
        metrics.updateRequiredMetrics(WidgetRegistry.requiredMetrics(for: widgets))
        metrics.start(interval: settings.refreshInterval)
        let delay = ProcessInfo.processInfo.environment["BARDESK_DUMP_DELAY"].flatMap(Double.init) ?? 8
        Log.info("metrics probe started providers=all wide4x2 + thermalPower, dump in \(Int(delay))s")
        // BARDESK_METRICS_PROBE=2：中途切到经典 5 格，验证「停用 GPU / 功耗 / 温度组件后对应采样器停止轮询」
        if ProcessInfo.processInfo.environment["BARDESK_METRICS_PROBE"] == "2" {
            DispatchQueue.main.asyncAfter(deadline: .now() + max(2, delay / 2)) {
                let classic = WidgetRegistry.requiredMetrics(for: LayoutPreset.classic5.widgets)
                Log.info("metrics probe switching to classic5 metrics=\(classic.map(\.rawValue).sorted().joined(separator: ","))")
                self.metrics.updateRequiredMetrics(classic)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            self.logMetricsDump()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: - 装配

    private func setupWindow() {
        let root = DashboardRoot(metrics: metrics, binder: binder, editing: editing)
            .environment(\.bardeskOpenPrefs, { [weak self] in self?.openPreferences() })
            .environmentObject(editing)
        let hosting = NSHostingView(rootView: AnyView(root))
        hostingRoot = hosting
        window = DashboardWindow(content: hosting)
        window.pinned = isPinned
        window.onCommandComma = { [weak self] in self?.openPreferences() }
        editing.window = window
        editing.onLock = { [weak self] in self?.lockWindow() }
    }

    private var hostingRoot: NSHostingView<AnyView>?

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
        let t = l10n
        let menu = NSMenu()
        let hotkeyLabel = HotkeyService.shared.current.label
        let toggle = NSMenuItem(
            title: visible ? "\(t.t(.menuHide))  (\(hotkeyLabel))" : "\(t.t(.menuShow))  (\(hotkeyLabel))",
            action: #selector(toggleVisible),
            keyEquivalent: ""
        )
        toggle.target = self
        menu.addItem(toggle)

        if HotkeyService.shared.registrationFailed {
            let warn = NSMenuItem(title: t.f(.menuHotkeyConflict, hotkeyLabel), action: #selector(openPreferences), keyEquivalent: "")
            warn.target = self
            menu.addItem(warn)
        }
        menu.addItem(.separator())

        let currentProfile = binder.target.map { profiles.profile(for: $0.displayID) } ?? DisplayProfile()

        let skinItem = NSMenuItem(title: t.t(.menuSkin), action: nil, keyEquivalent: "")
        let skinMenu = NSMenu()
        for item in Skin.allCases {
            let mi = NSMenuItem(title: item.title(t), action: #selector(switchSkin(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = item.rawValue
            mi.state = item == currentProfile.skin ? .on : .off
            skinMenu.addItem(mi)
        }
        skinItem.submenu = skinMenu
        menu.addItem(skinItem)

        let bgItem = NSMenuItem(title: t.t(.menuBackground), action: nil, keyEquivalent: "")
        let bgMenu = NSMenu()
        for theme in BackgroundTheme.allCases {
            let item = NSMenuItem(title: theme.title(t), action: #selector(switchBackground(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = theme.rawValue
            item.state = theme.rawValue == currentProfile.background ? .on : .off
            bgMenu.addItem(item)
        }
        bgItem.submenu = bgMenu
        menu.addItem(bgItem)

        let layoutItem = NSMenuItem(title: t.t(.menuLayout), action: nil, keyEquivalent: "")
        let layoutMenu = NSMenu()
        for preset in LayoutPreset.allCases {
            let item = NSMenuItem(title: preset.title(t), action: #selector(applyPreset(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = preset == currentProfile.preset ? .on : .off
            layoutMenu.addItem(item)
        }
        layoutItem.submenu = layoutMenu
        layoutItem.isEnabled = binder.target != nil
        menu.addItem(layoutItem)

        let screensItem = NSMenuItem(title: t.t(.menuScreens), action: nil, keyEquivalent: "")
        let screensMenu = NSMenu()
        for screen in binder.screens {
            let item = NSMenuItem(
                title: "\(screen.displayName(t)) · \(Int(screen.frame.width))×\(Int(screen.frame.height))",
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

        let reselect = NSMenuItem(title: t.t(.menuReselectScreen), action: #selector(showPickerAction), keyEquivalent: "")
        reselect.target = self
        menu.addItem(reselect)

        let pin = NSMenuItem(title: t.t(.menuKeepOnTop), action: #selector(togglePinned), keyEquivalent: "")
        pin.target = self
        pin.state = isPinned ? .on : .off
        menu.addItem(pin)

        if binder.target != nil {
            let unlocked = binder.unlockedDisplayID != nil
            let lock = NSMenuItem(title: unlocked ? t.t(.menuLockWindow) : t.t(.menuUnlockWindow), action: #selector(toggleWindowLock), keyEquivalent: "")
            lock.target = self
            menu.addItem(lock)
        }

        menu.addItem(.separator())
        let prefs = NSMenuItem(title: t.t(.menuPreferences), action: #selector(openPreferences), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)

        let logs = NSMenuItem(title: t.t(.menuOpenLog), action: #selector(openLogs), keyEquivalent: "")
        logs.target = self
        menu.addItem(logs)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: t.t(.menuQuit), action: #selector(quit), keyEquivalent: "q")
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
                    Log.info("display \(screen.displayID) profile: skin=\(profile.skin.rawValue) background=\(profile.background) layout=\(profile.layout.rawValue) scale=\(profile.scale) canvas=\(profile.canvas.mode.rawValue) widgets=\(profile.enabledWidgets.count)")
                    self.binder.unlockedDisplayID = nil
                    self.appliedCanvas = nil
                    self.applyWindowGeometry()
                    if self.visible {
                        self.window.show()
                        Log.info("window shown on \(screen.localizedName)")
                    }
                } else {
                    self.window.hide()
                    Log.warn("window hidden (no target)")
                    if self.hadTarget {
                        Log.warn("showing screen picker")
                        self.showPicker()
                    }
                }
                self.rebuildMenu()
            }
            .store(in: &cancellables)

        binder.$screens
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        binder.$unlockedDisplayID
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        // 偏好设置或菜单栏修改组件、布局、画布、皮肤、背景后，同步窗口几何、数据源与菜单栏勾选项
        profiles.$revision
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.applyWindowGeometry()
                self.updateRequiredMetrics()
                self.rebuildMenu()
            }
            .store(in: &cancellables)

        // 保持置顶：菜单栏与偏好设置双向同步
        settings.$pinned
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] pinned in
                guard let self else { return }
                self.window.pinned = self.isPinned
                Log.info("pinned=\(pinned)")
                self.rebuildMenu()
            }
            .store(in: &cancellables)

        // 刷新间隔变更：重启定时器并按新节奏重建数据源
        settings.$refreshInterval
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] interval in
                guard let self, !self.overrides.previewData else { return }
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

        // 语言切换：菜单栏、选屏面板、偏好窗口标题即时刷新（仪表盘经 AppSettings 环境自行刷新）
        settings.$resolvedLanguage
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.picker?.table = self.l10n
                self.picker?.refreshTitle()
                self.prefsWindow?.title = self.l10n.t(.prefsWindowTitle)
                self.rebuildMenu()
            }
            .store(in: &cancellables)

        // 硬件能力探测完成（是否有内置电池）：影响电池组件自动隐藏与数据源集合
        metrics.$capabilities
            .receive(on: RunLoop.main)
            .sink { [weak self] capabilities in
                guard let self else { return }
                self.binder.hasBattery = capabilities.hasBattery
                self.updateRequiredMetrics()
            }
            .store(in: &cancellables)

        // 目标屏分辨率/旋转/排列变化：重新贴附并锁定新 frame（解锁态保留用户拖出的位置）
        NotificationCenter.default.publisher(for: .bardeskDisplayReattached)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, let screen = self.binder.target else { return }
                self.appliedCanvas = nil
                self.applyWindowGeometry()
                if self.visible, self.binder.unlockedDisplayID == nil {
                    self.window.show()
                }
                self.rebuildMenu()
                Log.info("reattached on \(screen.localizedName) frame=\(Int(screen.frame.width))x\(Int(screen.frame.height))")
            }
            .store(in: &cancellables)
    }

    // MARK: - 窗口几何与数据源

    /// 当前目标屏实际生效的适配档（叠加调试覆盖）
    private func activeProfile() -> DisplayProfile? {
        guard let screen = binder.target else { return nil }
        return profiles.profile(for: screen.displayID).applying(overrides)
    }

    /// 让窗口跟随目标屏的画布配置；解锁态或画布未变化时不重复 setFrame
    private func applyWindowGeometry() {
        guard let screen = binder.target else { return }
        if binder.unlockedDisplayID == screen.displayID { return }
        guard let profile = activeProfile() else { return }
        if let applied = appliedCanvas, applied.displayID == screen.displayID,
           applied.screenFrame == screen.frame, applied.canvas == profile.canvas {
            return
        }
        window.attach(to: screen, canvas: profile.canvas)
        appliedCanvas = (screen.displayID, screen.frame, profile.canvas)
    }

    /// 只为当前屏幕启用的组件启动数据源；停用的组件立即停止轮询
    private func updateRequiredMetrics() {
        guard !overrides.previewData else { return }
        guard let screen = binder.target, let profile = activeProfile() else {
            metrics.updateRequiredMetrics([])
            return
        }
        let hasBattery = metrics.capabilities.hasBattery ?? overrides.hasBattery
        metrics.updateRequiredMetrics(profile.requiredMetrics(layout: profile.resolveLayout(for: screen), hasBattery: hasBattery))
    }

    // MARK: - 窗口解锁与锁定

    @objc private func toggleWindowLock() {
        if binder.unlockedDisplayID != nil {
            lockWindow()
        } else {
            unlockWindow()
        }
    }

    private func unlockWindow() {
        guard let screen = binder.target else { return }
        binder.unlockedDisplayID = screen.displayID
        window.unlockForEditing()
        Log.info("window unlocked for drag/resize on display \(screen.displayID)")
    }

    /// 把用户拖动 / 缩放出的窗口位置写回适配档（尺寸 + 九宫格锚点 + 偏移）并重新锁定
    private func lockWindow() {
        guard let screen = binder.target else { return }
        let canvas = CanvasConfig.capture(windowFrame: window.frame, screenFrame: screen.frame, previous: profiles.profile(for: screen.displayID).canvas)
        profiles.update(for: screen.displayID) { $0.canvas = canvas }
        binder.unlockedDisplayID = nil
        appliedCanvas = nil
        applyWindowGeometry()
        Log.info("window locked canvas=\(Int(canvas.width))x\(Int(canvas.height)) anchor=\(canvas.anchor.rawValue) offset=\(Int(canvas.offsetX)),\(Int(canvas.offsetY))")
    }

    // MARK: - 调试截图与采集验收日志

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
            let tab: PrefsState.Tab = switch env["BARDESK_PREFS_TAB"] {
            case "canvas": .canvas
            case "general": .general
            default: .widgets
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.showPreferences(initialTab: tab)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let window = self?.prefsWindow else { return }
                    Self.capture(window: window, to: out)
                }
            }
        }
        // BARDESK_L10N_PROBE=1：同一进程内「中文 → English → 中文」切换两次，
        // 每次打印状态栏菜单标题并自截窗口，验证运行态即时切换、无需重启。须配合独立调试套件使用。
        if env["BARDESK_L10N_PROBE"] == "1" {
            let directory = env["BARDESK_L10N_PROBE_DIR"] ?? NSTemporaryDirectory()
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                guard let self else { return }
                self.logMenuTitles(phase: "initial")
                self.settings.language = .en
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                guard let self else { return }
                self.logMenuTitles(phase: "after-switch-to-en")
                Self.capture(window: self.window, to: directory + "/l10n-en.png")
                self.settings.language = .zhHans
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                guard let self else { return }
                self.logMenuTitles(phase: "after-switch-to-zh")
                Self.capture(window: self.window, to: directory + "/l10n-zh.png")
            }
        }
        // 调试运行：到达指定秒数后自动退出（配合自截使用，避免调试实例常驻菜单栏）
        if let seconds = env["BARDESK_EXIT_AFTER"].flatMap(Double.init), seconds > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                Log.info("debug run exiting after \(Int(seconds))s")
                NSApp.terminate(nil)
            }
        }
        if env["BARDESK_METRICS_DUMP"] == "1" {
            let delay = env["BARDESK_DUMP_DELAY"].flatMap(Double.init) ?? 8
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                // 记录测量时窗口是否真实可见，避免把被遮挡时的低占用当成稳态数据
                if let window = self?.window {
                    Log.info("metrics dump context window visible=\(window.occlusionState.contains(.visible)) onScreen=\(window.isVisible) frame=\(Int(window.frame.width))x\(Int(window.frame.height)) canvas=\(self.map { $0.appliedCanvas.map { "\(Int($0.canvas.width))x\(Int($0.canvas.height)) \($0.canvas.mode.rawValue)" } ?? "-" } ?? "-")")
                }
                self?.logMetricsDump()
            }
        }
    }

    /// 打印状态栏菜单的顶层标题（验证菜单随语言设置即时重建）
    private func logMenuTitles(phase: String) {
        let titles = statusItem.menu?.items.map { $0.title.isEmpty ? "-" : $0.title } ?? []
        Log.info("menu titles [\(phase)] lang=\(settings.resolvedLanguage == .zhHans ? "zh-Hans" : "en"): \(titles.joined(separator: " | "))")
    }

    /// 把当前快照的采集结果写一行日志，用于验收「GPU / SoC 温度 / 整机瓦数 / 风扇 RPM 返回真实数值」
    private func logMetricsDump() {
        let s = metrics.snapshot
        func value(_ d: Double?) -> String {
            d.map { String(format: "%.1f", $0) } ?? "nil"
        }
        var parts: [String] = []
        parts.append("gpu available=\(s.gpu.isAvailable) device=\(Int(s.gpu.devicePercent))% renderer=\(Int(s.gpu.rendererPercent))% tiler=\(Int(s.gpu.tilerPercent))% vramInUseMB=\(Int(s.gpu.vramInUseBytes / 1_048_576)) vramAllocatedMB=\(Int(s.gpu.vramAllocatedBytes / 1_048_576))")
        let channels = s.thermal.channels.map { "\($0.id)=\($0.celsius)" }.joined(separator: ",")
        parts.append("thermal soc=\(value(s.thermal.socCelsius))C peak=\(value(s.thermal.socPeakCelsius))C sensors=\(s.thermal.sensorCount) source=\(String(describing: s.thermal.source)) pressure=\(s.thermal.pressure.rawValue) channels=[\(channels)]")
        parts.append("power watts=\(value(s.power.watts)) fallback=\(s.power.usesFallback) peak30s=\(value(s.power.peak30s)) historyBins=\(s.power.history.count) last=\(value(s.power.history.last))")
        parts.append("fan available=\(s.fan.isAvailable) hasFan=\(s.fan.hasFan) rpm=\(s.fan.rpm) min=\(s.fan.minRpm) max=\(s.fan.maxRpm)")
        parts.append("battery probed=\(s.battery.isAvailable) hasBattery=\(s.battery.hasBattery) onAC=\(s.battery.isOnAC) percent=\(s.battery.percent) charging=\(s.battery.isCharging) watts=\(value(s.battery.watts)) health=\(s.battery.healthPercent.map(String.init) ?? "nil") cycles=\(s.battery.cycleCount.map(String.init) ?? "nil")")
        Log.info("metrics dump " + parts.joined(separator: " | "))
    }

    static func capture(window: NSWindow, to path: String) {
        guard let image = bd_create_window_image(UInt32(truncatingIfNeeded: window.windowNumber))?.takeRetainedValue() else {
            Log.warn("window capture failed windowNumber=\(window.windowNumber)")
            return
        }
        Self.writePNG(image, to: path, label: "window")
    }

    /// 截取状态栏菜单区域（菜单是本进程的弹出窗口，按屏幕矩形截取在屏内容）
    private func captureMenuRegion(to path: String) {
        guard let button = statusItem.button, let screen = button.window?.screen ?? NSScreen.main else { return }
        let rectInWindow = button.convert(button.bounds, to: nil)
        guard let anchor = button.window?.convertToScreen(rectInWindow) else { return }
        let origin = NSPoint(x: anchor.midX - 450, y: anchor.minY - 900)
        let rect = NSRect(origin: origin, size: NSSize(width: 900, height: 900 + anchor.height))
        let flipped = NSRect(x: rect.minX, y: screen.frame.maxY - rect.maxY + screen.frame.minY, width: rect.width, height: rect.height)
        let mainHeight = NSScreen.screens[0].frame.height
        let cgRect = NSRect(x: flipped.minX, y: mainHeight - flipped.maxY, width: flipped.width, height: flipped.height)
        guard let image = bd_create_screen_image(cgRect)?.takeRetainedValue() else {
            Log.warn("menu capture failed")
            return
        }
        Self.writePNG(image, to: path, label: "menu")
    }

    private static func writePNG(_ image: CGImage, to path: String, label: String) {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            Log.warn("\(label) capture encode failed")
            return
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            Log.info("\(label) captured to \(path)")
        } catch {
            Log.warn("\(label) capture write failed: \(error.localizedDescription)")
        }
    }

    // MARK: - 动作

    @objc private func toggleVisible() {
        visible.toggle()
        if visible {
            window.show()
        } else {
            window.hide()
        }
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

    @objc private func applyPreset(_ sender: NSMenuItem) {
        guard let preset = (sender.representedObject as? String).flatMap(LayoutPreset.init(rawValue:)),
              let id = binder.target?.displayID else { return }
        profiles.applyPreset(preset, for: id)
        Log.info("layout preset -> \(preset.rawValue) for display \(id)")
    }

    @objc private func showPickerAction() { showPicker() }

    private func showPicker() {
        Log.info("screen picker shown")
        picker?.show(screens: binder.screens, recommended: binder.autoCandidate())
    }

    @objc func openPreferences() {
        showPreferences(initialTab: nil)
    }

    private func showPreferences(initialTab: PrefsState.Tab?) {
        if prefsWindow == nil {
            let view = PreferencesView(
                binder: binder,
                metrics: metrics,
                initialTab: initialTab ?? .widgets,
                editing: editing,
                onUnlock: { [weak self] in self?.unlockWindow() }
            )
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 720, height: 910),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.minSize = NSSize(width: 640, height: 640)
            window.contentView = NSHostingView(rootView: view)
            window.center()
            window.isReleasedWhenClosed = false
            prefsWindow = window
        }
        prefsWindow?.title = l10n.t(.prefsWindowTitle)
        NSApp.activate(ignoringOtherApps: true)
        prefsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func openLogs() { Log.reveal() }

    @objc private func quit() {
        Log.info("quit")
        NSApp.terminate(nil)
    }
}

/// 窗口根视图：根据目标屏、适配档与自由网格渲染指标页。
/// 不直接订阅 metrics 快照，避免每秒刷新触发根级 UserDefaults 解码与网格重算；只跟随适配档与硬件能力变化。
struct DashboardRoot: View {
    let metrics: MetricsService
    @ObservedObject var binder: DisplayBinder
    @ObservedObject var editing: WindowEditingController
    @ObservedObject private var profiles = ProfileStoreModel.shared
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.bardeskOpenPrefs) private var openPrefs

    private static let overrides = LaunchOverrides.current

    var body: some View {
        let table = L10nTable(lang: settings.resolvedLanguage)
        GeometryReader { geo in
            let _ = profiles.revision
            let id = binder.target?.displayID ?? 0
            let profile = profiles.profile(for: id).applying(Self.overrides)
            // 以实际窗口内容尺寸解析布局：自定义画布按画布自身的宽高比判断紧凑 / 常规
            let layout = profile.resolveLayout(for: geo.size)
            let hasBattery = binder.hasBattery ?? Self.overrides.hasBattery
            let widgets = profile.effectiveWidgets(layout: layout, hasBattery: hasBattery)
            let grid = GridLayoutEngine.resolve(
                widgets: widgets,
                layout: layout,
                columns: profile.gridColumns,
                rows: profile.gridRows,
                spans: profile.widgetSpans,
                canvas: geo.size
            )
            let unit = grid.cellUnit(canvas: geo.size, scale: profile.scale)
            let netPref = Self.overrides.networkPreference ?? settings.networkDisplay
            let radius: CGFloat = profile.canvas.mode == .custom ? CGFloat(profile.canvas.clamped().cornerRadius) : 0

            MetricsPage(
                metrics: metrics,
                layout: layout,
                unit: unit,
                scale: CGFloat(profile.scale),
                size: geo.size,
                background: profile.background,
                skin: profile.skin,
                networkPreference: netPref,
                grid: grid
            )
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                if radius > 0 {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                }
            }
            .overlay(alignment: .top) {
                if binder.unlockedDisplayID != nil {
                    WindowLockBar()
                        .padding(.top, max(10, geo.size.height * 0.02))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if binder.unlockedDisplayID != nil {
                    WindowResizeHandle()
                        .padding(6)
                }
            }
            .environment(\.l10n, table)
            // 隐藏按钮承接 ⌘,（窗口为 key 时生效）
            Button("") { openPrefs?() }
                .keyboardShortcut(",", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
        }
    }
}

/// 解锁态悬浮在窗口顶部的操作条：左侧按住拖动窗口，右侧一键重新锁定
private struct WindowLockBar: View {
    @EnvironmentObject private var editing: WindowEditingController
    @Environment(\.l10n) private var l10n

    var body: some View {
        let drag = DragGesture(minimumDistance: 2)
            .onChanged { value in
                editing.beginDrag()
                editing.drag(translation: value.translation)
            }
            .onEnded { _ in
                editing.endDrag()
            }
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.system(size: 12, weight: .bold))
                Text(l10n.t(.unlockBarHint))
            }
            .contentShape(Rectangle())
            .gesture(drag)

            Rectangle()
                .fill(Color.primary.opacity(0.18))
                .frame(width: 1, height: 16)

            Button {
                editing.onLock?()
            } label: {
                Label(l10n.t(.lockWindow), systemImage: "lock.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

/// 解锁态右下角的缩放手柄：无边框窗口不依赖系统的边缘缩放，显式提供拖拽入口
private struct WindowResizeHandle: View {
    @EnvironmentObject private var editing: WindowEditingController
    @Environment(\.l10n) private var l10n

    var body: some View {
        let resize = DragGesture(minimumDistance: 2)
            .onChanged { value in
                editing.beginResize()
                editing.resize(translation: value.translation)
            }
            .onEnded { _ in
                editing.endResize()
            }
        Image(systemName: "arrow.down.right")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.primary)
            .frame(width: 30, height: 30)
            .background(.ultraThinMaterial, in: Circle())
            .contentShape(Circle())
            .gesture(resize)
            .help(l10n.t(.unlockHint))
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

extension LayoutPreset {
    func title(_ t: L10nTable) -> String {
        switch self {
        case .lite4: return t.t(.presetLite4)
        case .classic5: return t.t(.presetClassic5)
        case .dev6: return t.t(.presetDev6)
        case .wide4x2: return t.t(.presetWide4x2)
        }
    }
}
