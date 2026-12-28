import AppKit
import CBridge
import Combine
import SwiftUI

/// 应用委托：装配各服务、管理窗口与菜单栏，确保菜单栏 / 偏好设置 / 画面三端严格同步
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu?
    private var statusMenuIsTracking = false
    private var debugStatusMenuCaptureCount = 0
    /// 只在隔离的原生回归中替换清单，不更改系统的实际显示器配置。
    private var debugScreensOverride: [NSScreen]?
    private lazy var binder = DisplayBinder(screenProvider: { [weak self] in self?.debugScreensOverride ?? NSScreen.screens })
    private var debugScreenProbeResults: [[String: Any]] = []
    private var debugLoginInitial: Bool?
    private let metrics = MetricsService()
    private let network = NetworkStatusService()
    private let settings = AppSettings.shared
    private let profiles = ProfileStoreModel.shared
    private let overrides = LaunchOverrides.current
    private let editing = WindowEditingController()
    private var window: DashboardWindow!
    private let companions = DashboardCompanions()
    private let wakeLock = DashboardWakeLock()
    private let away = AwayActions.shared
    private var awayOrigin: DisplaySelectionIdentity?
    private var coveredPanels: [NSWindow] = []
    private var picker: ScreenPickerCoordinator?
    private var prefsWindow: NSWindow?
    private let prefsState = PrefsState()
    private var updateWindow: NSWindow?
    private var aboutWindow: NSWindow?
    private var tipsWindow: NSWindow?
    private let tipsState = TipsState()
    /// 仅调试录制时持有；取样、编码与严格定时均在独立串行队列完成。
    private var debugFrameRecorder: DebugFrameRecorder?
    private let updater = ReleaseUpdater.shared
    /// 记录菜单栏提示的版本号，避免下载进度回调反复重建菜单
    private var menubarUpdateVersion: String?
    private var cancellables: Set<AnyCancellable> = []
    private var presentation = DashboardPresentationState()
    private var visible: Bool {
        get { presentation.isVisible }
        set { presentation.setVisible(newValue) }
    }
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
        NSApp.mainMenu = Self.editingMenu(l10n)
        setupWindow()
        setupStatusItem()
        setupHotkey()
        // 背景引擎：动效环境（窗口可见性 / 睡眠 / 低电量）与定时轮播
        _ = MotionEnvironment.shared
        BackgroundCarousel.shared.start()
        BackgroundCarousel.shared.onAdvance = { [weak self] reason in self?.advanceBackground(reason: reason) }
        // 正式版静默更新：启动 10 秒后检查一次，之后每 6 小时；偏好里可以关闭自动检查
        updater.startAutomaticChecks(enabled: settings.autoCheckUpdates)
        observeUpdater()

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
            self?.selectScreen(screen.displayID)
        }

        AwayFixture.configure()
        scheduleDebugCapturesIfRequested()
        scheduleScreenLifecycleProbeIfRequested()
        scheduleAwayProbeIfRequested()

        // 未选屏前不显示贴屏窗口
        window.hide()
        // 先确定目标屏、再订阅：订阅时的首个值就是目标屏。
        // 若先订阅后绑定，首个空值会延后投递，此时已被标记为「有过目标屏」，会被误判成目标屏丢失而闪出选屏面板。
        if let wanted = overrides.screen, let screen = Self.resolveScreen(wanted, in: binder.screens) {
            // 调试运行：直接绑定指定屏，不弹选屏面板，也不写入用户的绑定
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
            let wasAll = binder.migrateAllDisplaysForAway()
            let bound = binder.bindInitial()
            observe(startHidden: wasAll)
            if !bound && !binder.hasRememberedSelection {
                showPicker()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        visible = false
        away.gate.cancel()
        AwayRotation.shared.stop()
        wakeLock.update(active: false)
        debugFrameRecorder?.cancel()
        HotkeyService.shared.unregister()
        HotkeyService.shared.unregisterAway()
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

    private func makeWindow(for display: DisplaySelectionIdentity? = nil) -> DashboardWindow {
        let root = DashboardRoot(metrics: metrics, binder: binder, editing: editing, fixedDisplay: display,
                                 refreshOrigin: display == nil ? nil : awayOrigin)
            .environment(\.bardeskOpenPrefs, { [weak self] in self?.openPreferences() })
            .environmentObject(editing)
        let hosting = NSHostingView(rootView: AnyView(root))
        let dashboard = DashboardWindow(content: hosting)
        if display == nil {
            dashboard.pinned = isPinned
            dashboard.onCommandComma = { [weak self] in self?.openPreferences() }
        } else {
            dashboard.contextMenuProvider = { [weak self] in self?.awayMenu() }
        }
        return dashboard
    }

    private func setupWindow() {
        window = makeWindow()
        editing.window = window
        editing.onLock = { [weak self] in self?.lockWindow() }
        editing.onEditEnded = { [weak self] in self?.binder.saveEditedCanvas() }
        // 系统边缘缩放不经过浮屏右下角的手柄，同样仅在操作结束时写回。
        NotificationCenter.default.publisher(for: NSWindow.didEndLiveResizeNotification, object: window)
            .sink { [weak self] _ in self?.binder.saveEditedCanvas() }
            .store(in: &cancellables)
        binder.editedWindowFrame = { [weak self] screen in
            guard let self, self.overrides.screen == nil, self.overrides.canvas == nil,
                  !self.overrides.previewData, self.debugScreensOverride == nil,
                  !self.window.isLocked, self.window.screen?.selectionIdentity == screen.selectionIdentity,
                  let applied = self.appliedCanvas, applied.displayID == screen.displayID,
                  applied.screenFrame == screen.frame else { return nil }
            return self.window.frame
        }
    }


    /// 菜单栏应用没有默认的「编辑」菜单。将快捷键交给当前第一响应者，
    /// 让系统安全输入框自行处理粘贴和选择，浮屏不直接读取剪贴板。
    static func editingMenu(_ table: L10nTable) -> NSMenu {
        let zh = table.lang == .zhHans
        let menu = NSMenu()
        menu.addItem(withTitle: "bardesk", action: nil, keyEquivalent: "").submenu = NSMenu(title: "bardesk")
        let edit = NSMenu(title: zh ? "编辑" : "Edit")
        edit.addItem(withTitle: zh ? "粘贴" : "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: zh ? "全选" : "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(withTitle: edit.title, action: nil, keyEquivalent: "").submenu = edit
        return menu
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.menu = nil
        if let button = statusItem.button {
            button.setAccessibilityLabel("bardesk")
            button.target = self
            button.action = #selector(openStatusMenu(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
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
        Log.info("status menu button action=\(statusItem.button?.action.map(NSStringFromSelector) ?? "none")")
    }

    @objc private func openStatusMenu(_ button: NSStatusBarButton) {
        rebuildMenu()
        guard let menu = statusMenu else { return }
        let click: NSPoint?
        switch NSApp.currentEvent?.type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp:
            click = NSEvent.mouseLocation
        default:
            click = nil
        }
        presentStatusMenu(menu, from: button, clickLocation: click)
    }

    private func presentStatusMenu(_ menu: NSMenu, from button: NSStatusBarButton, clickLocation: NSPoint? = nil) {
        guard !statusMenuIsTracking, let buttonWindow = button.window else { return }
        statusMenuIsTracking = true
        button.highlight(true)
        defer {
            button.highlight(false)
            statusMenuIsTracking = false
        }
        let frame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let fallback = StatusMenuAnchor.fallbackLocation(buttonFrame: frame, clickLocation: clickLocation)
        Log.info("status menu anchor mode=\(fallback == nil ? "button" : "click") button=\(NSStringFromRect(frame)) click=\(clickLocation.map(NSStringFromPoint) ?? "none")")
        if let directory = ProcessInfo.processInfo.environment["BARDESK_STATUS_MENU_CAPTURE_DIR"] {
            debugStatusMenuCaptureCount += 1
            let path = URL(fileURLWithPath: directory).appendingPathComponent("status-menu-\(debugStatusMenuCaptureCount).png").path
            let capture: @MainActor @Sendable () -> Void = {
                self.captureStatusMenuAlignment(buttonFrame: frame, to: path)
                menu.cancelTracking()
            }
            let timer = Timer(timeInterval: 0.8, repeats: false) { _ in
                MainActor.assumeIsolated { capture() }
            }
            RunLoop.main.add(timer, forMode: .common)
        }
        if let fallback {
            // 菜单栏图标可能被代理显示；此时以真实点击位置替代旧按钮窗口的位置。
            menu.popUp(positioning: nil, at: fallback, in: nil)
        } else {
            let bottom = button.isFlipped ? button.bounds.maxY : button.bounds.minY
            menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: bottom), in: button)
        }
    }

    private func scheduleMenubarIconUpdate(for appearance: NSAppearance) {
        appearanceDebounce?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.applyMenubarIcon(for: appearance)
        }
        appearanceDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func awayMenu() -> NSMenu {
        let menu = NSMenu()
        let count = binder.awayDisplays.count
        let summary = l10n.lang == .en
            ? "Away · \(count) " + (count == 1 ? "display" : "displays") : "离席中 · \(count) 块屏幕"
        menu.addItem(withTitle: summary, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        addAwayItem(to: menu)
        return menu
    }

    private func addAwayItem(to menu: NSMenu) {
        let title = Self.awayMenuTitle(l10n, active: away.active, verified: away.requiresVerification)
        let item = menu.addItem(withTitle: title, action: #selector(toggleAway), keyEquivalent: "")
        let icon = away.active ? (away.requiresVerification ? "checkmark.shield" : "desktopcomputer") : "figure.walk"
        item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        item.target = self
        if !away.shortcutFailed {
            let key = HotkeyService.awayPresets[away.shortcutIndex]
            item.keyEquivalent = key.menuKey
            item.keyEquivalentModifierMask = key.menuModifiers
        }
    }

    static func awayMenuTitle(_ table: L10nTable, active: Bool, verified: Bool) -> String {
        let en = table.lang == .en
        guard active else { return en ? "Start Away Mode" : "立即离席" }
        if verified { return en ? "Verify to Return…" : "验证后回桌…" }
        return en ? "Return to Desktop" : "返回桌面"
    }

    private func rebuildMenu() {
        if away.active {
            statusMenu = awayMenu()
            return
        }
        let t = l10n
        let menu = NSMenu()
        // 发现新版本：置顶高亮；图标由系统随选中态着色，标题加粗
        if let update = updater.state.available {
            let title = t.f(.menuUpdateAvailable, "v\(update.version)")
            let item = NSMenuItem(title: title, action: #selector(showUpdateAction), keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)
            item.attributedTitle = NSAttributedString(string: title, attributes: [
                .font: NSFontManager.shared.convert(NSFont.menuBarFont(ofSize: 0), toHaveTrait: .boldFontMask),
            ])
            menu.addItem(item)
            menu.addItem(.separator())
        }
        let hotkeyLabel = HotkeyService.shared.current.label
        let toggle = NSMenuItem(
            title: t.t(visible ? .menuHide : .menuShow),
            action: #selector(toggleVisible),
            keyEquivalent: ""
        )
        toggle.target = self
        toggle.isEnabled = binder.canShow
        menu.addItem(toggle)
        addAwayItem(to: menu)

        if HotkeyService.shared.registrationFailed {
            let warn = NSMenuItem(title: t.f(.menuHotkeyConflict, hotkeyLabel), action: #selector(openPreferences), keyEquivalent: "")
            warn.target = self
            menu.addItem(warn)
        }
        menu.addItem(.separator())

        let currentProfile = activeProfile() ?? DisplayProfile()

        let skinItem = NSMenuItem(title: t.t(.menuSwitchSkin), action: nil, keyEquivalent: "")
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
        let dynamicItem = NSMenuItem(title: WallpaperKind.dynamic.title(t), action: nil, keyEquivalent: "")
        let dynamicMenu = NSMenu()
        addAutoSwitchItem(to: dynamicMenu, kind: .dynamic, profile: currentProfile)
        for scene in DynamicWallpaper.allCases {
            let item = NSMenuItem(title: scene.title(t), action: #selector(switchDynamicWallpaper(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = scene.rawValue
            item.state = currentProfile.wallpaperKind == .dynamic && !currentProfile.usesVideoWallpaper && !currentProfile.isAutoSwitching(.dynamic) && currentProfile.dynamicWallpaper == scene ? .on : .off
            dynamicMenu.addItem(item)
        }
        dynamicItem.submenu = dynamicMenu
        bgMenu.addItem(dynamicItem)
        let stillItem = NSMenuItem(title: WallpaperKind.still.title(t), action: nil, keyEquivalent: "")
        let stillMenu = NSMenu()
        addAutoSwitchItem(to: stillMenu, kind: .still, profile: currentProfile)
        for theme in BackgroundTheme.pickerThemes(hasCustomImage: currentProfile.customImage != nil) {
            let item = NSMenuItem(title: theme.title(t), action: #selector(switchBackground(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = theme.rawValue
            item.state = currentProfile.wallpaperKind == .still && !currentProfile.isAutoSwitching(.still) && theme.rawValue == currentProfile.background ? .on : .off
            stillMenu.addItem(item)
        }
        stillItem.submenu = stillMenu
        bgMenu.addItem(stillItem)
        bgItem.submenu = bgMenu
        menu.addItem(bgItem)

        let layoutItem = NSMenuItem(title: t.t(.menuLayout), action: nil, keyEquivalent: "")
        let layoutMenu = NSMenu()
        for preset in LayoutPreset.allCases {
            let item = NSMenuItem(title: preset.title(t), action: #selector(applyPreset(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            let layout = binder.target.map { currentProfile.resolveLayout(for: $0) } ?? .compact
            item.state = preset == currentProfile.selectedPreset(layout: layout) ? .on : .off
            layoutMenu.addItem(item)
        }
        let custom = NSMenuItem(title: t.t(.presetCustom) + "…", action: #selector(openCustomLayout), keyEquivalent: "")
        custom.target = self
        let layout = binder.target.map { currentProfile.resolveLayout(for: $0) } ?? .compact
        custom.state = currentProfile.selectedPreset(layout: layout) == nil ? .on : .off
        layoutMenu.addItem(custom)
        layoutItem.submenu = layoutMenu
        layoutItem.isEnabled = binder.target != nil
        menu.addItem(layoutItem)

        if visible, let screen = binder.target, !currentProfile.quota.sources.isEmpty {
            let size = binder.allDisplays ? screen.frame.size : (window?.frame.size ?? currentProfile.canvasSize(of: screen))
            let mode = currentProfile.resolveLayout(for: size)
            let grid = GridLayoutEngine.resolve(
                widgets: currentProfile.effectiveWidgets(layout: mode, hasBattery: binder.hasBattery), layout: mode,
                columns: currentProfile.gridColumns, rows: currentProfile.gridRows, spans: currentProfile.widgetSpans,
                canvas: size)
            if let quota = grid.placements.first(where: { $0.widget == .aiQuota }) {
                let root = NSMenuItem(title: t.t(.quotaTitle), action: nil, keyEquivalent: "")
                let submenu = NSMenu()
                if QuotaSpread.pageCount(sourceCount: currentProfile.quota.sources.count, span: quota.span) > 1 {
                    for (label, step) in [(L10nKey.quotaPrevious, -1), (.quotaNext, 1)] {
                        let item = submenu.addItem(withTitle: t.t(label), action: #selector(pageQuota(_:)), keyEquivalent: "")
                        item.target = self
                        item.tag = step
                    }
                    submenu.addItem(.separator())
                }
                submenu.addItem(withTitle: t.t(.quotaRefresh), action: #selector(refreshQuota), keyEquivalent: "").target = self
                root.submenu = submenu
                menu.addItem(root)
            }
        }

        let languageItem = NSMenuItem(title: t.t(.languageLabel), action: nil, keyEquivalent: "")
        let languageMenu = NSMenu()
        for language in AppLanguage.allCases {
            let item = NSMenuItem(title: language.title(t), action: #selector(switchLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = language.rawValue
            item.state = settings.language == language ? .on : .off
            languageMenu.addItem(item)
        }
        languageItem.submenu = languageMenu
        menu.addItem(languageItem)

        Self.addScreenMenu(to: menu, table: t, binder: binder, target: self)

        let pin = NSMenuItem(title: t.t(.menuKeepOnTop), action: #selector(togglePinned), keyEquivalent: "")
        pin.target = self
        pin.state = isPinned ? .on : .off
        menu.addItem(pin)

        let login = NSMenuItem(title: t.t(.launchAtLogin), action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = settings.launchAtLoginNeedsApproval ? .mixed : (settings.launchAtLogin ? .on : .off)
        menu.addItem(login)

        if binder.target != nil, !binder.allDisplays {
            let unlocked = binder.unlockedDisplayID != nil
            let lock = NSMenuItem(title: unlocked ? t.t(.menuLockWindow) : t.t(.menuUnlockWindow), action: #selector(toggleWindowLock), keyEquivalent: "")
            lock.target = self
            menu.addItem(lock)
        }

        menu.addItem(.separator())
        let prefs = NSMenuItem(title: t.t(.menuPreferences), action: #selector(openPreferences), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        let check = NSMenuItem(title: t.t(.menuCheckUpdates), action: #selector(checkUpdatesAction), keyEquivalent: "")
        check.target = self
        menu.addItem(check)
        menu.addItem(withTitle: t.t(.menuTips), action: #selector(openTips), keyEquivalent: "").target = self

        menu.addItem(.separator())
        let about = NSMenuItem(title: t.t(.menuAbout), action: #selector(openAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        let quitItem = NSMenuItem(title: t.t(.menuQuit), action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        // 独立保存菜单，避免系统沿用图标重排前的自动弹出位置。
        statusMenu = menu
    }

    static func addScreenMenu(to menu: NSMenu, table t: L10nTable, binder: DisplayBinder,
                              target: AnyObject) {
        let screensItem = NSMenuItem(title: t.t(.menuScreens), action: nil, keyEquivalent: "")
        let screensMenu = NSMenu()
        let reselect = NSMenuItem(title: t.t(.menuReselectScreen), action: #selector(AppDelegate.showPickerAction), keyEquivalent: "")
        reselect.target = target
        screensMenu.addItem(reselect)
        if !binder.screens.isEmpty { screensMenu.addItem(.separator()) }
        for screen in binder.screens {
            let item = NSMenuItem(
                title: "\(screen.displayName(t)) · \(Int(screen.frame.width))×\(Int(screen.frame.height))",
                action: #selector(AppDelegate.switchScreen(_:)),
                keyEquivalent: ""
            )
            item.target = target
            item.representedObject = screen.displayID
            item.state = !binder.allDisplays && screen.displayID == binder.target?.displayID ? .on : .off
            screensMenu.addItem(item)
        }
        screensItem.submenu = screensMenu
        menu.addItem(screensItem)
    }

    private func addAutoSwitchItem(to menu: NSMenu, kind: WallpaperKind, profile: DisplayProfile) {
        let item = NSMenuItem(title: l10n.t(.menuAutoSwitch), action: #selector(toggleBackgroundAutoSwitch(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = kind.rawValue
        item.state = profile.isAutoSwitching(kind) ? .on : .off
        item.isEnabled = binder.target != nil
        menu.addItem(item)
        menu.addItem(.separator())
    }

    private func applyMenubarIcon(for appearance: NSAppearance) {
        let name = appearance.bestMatch(from: [.darkAqua, .aqua])
        guard name != menubarIconAppearance, let button = statusItem.button else { return }
        menubarIconAppearance = name
        // 发现新版本时，图标右下角带一枚微蓝提示点
        let marked = updater.state.available != nil
        let resource = name == .darkAqua ? "menubar-dark" : "menubar-light"
        let key = resource + (marked ? "+update" : "")
        if let cached = menubarIconCache[key] {
            button.image = cached
            return
        }
        if let url = Resources.url(forResource: resource, withExtension: "png"),
           let image = Self.menubarImage(resourceURL: url, updateDot: marked) {
            menubarIconCache[key] = image
            button.image = image
            Log.info("menubar icon applied: \(key)")
        } else {
            button.image = NSImage(systemSymbolName: "rectangle.bottomthird.inset.filled", accessibilityDescription: "bardesk")
            Log.warn("menubar icon resource missing, using symbol fallback")
        }
    }

    /// 按标题查找任意层级的子菜单，供调试截图定位。
    private static func findSubmenu(titled title: String, in menu: NSMenu?) -> NSMenu? {
        for item in menu?.items ?? [] {
            if item.title == title, let submenu = item.submenu { return submenu }
            if let submenu = findSubmenu(titled: title, in: item.submenu) { return submenu }
        }
        return nil
    }

    /// 视图树里的第一个滚动视图（偏好页自截前滚动用）
    private static func firstScrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView { return scrollView }
        for subview in view.subviews {
            if let found = firstScrollView(in: subview) { return found }
        }
        return nil
    }

    /// 菜单栏图标（18×18 点）；`updateDot` 为真时在右下角画一枚微蓝提示点
    static func menubarImage(resourceURL: URL, updateDot: Bool) -> NSImage? {
        guard let base = NSImage(contentsOf: resourceURL) else { return nil }
        base.size = NSSize(width: 18, height: 18)
        guard updateDot else { return base }
        let marked = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            base.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            let dot = NSRect(x: rect.maxX - 6.5, y: rect.minY + 0.5, width: 6, height: 6)
            NSColor.white.setStroke()
            let outline = NSBezierPath(ovalIn: dot.insetBy(dx: -1, dy: -1))
            outline.lineWidth = 1
            outline.stroke()
            NSColor.systemBlue.setFill()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        return marked
    }

    /// 更新状态变化后强制重画菜单栏图标（带点 / 不带点是两张不同的缓存图）
    private func refreshMenubarIcon() {
        menubarIconAppearance = nil
        if let button = statusItem.button {
            applyMenubarIcon(for: button.effectiveAppearance)
        }
    }

    private func observeUpdater() {
        updater.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let self else { return }
                // 切换偏好时可能从一个候选直接换到另一个，菜单标题也要同步版本号。
                let version = state.available?.version
                if version != self.menubarUpdateVersion {
                    self.menubarUpdateVersion = version
                    self.refreshMenubarIcon()
                    self.rebuildMenu()
                }
                // 结果窗口自截只观察真实可见窗口，不代替手动检查打开窗口。
                if let directory = ProcessInfo.processInfo.environment["BARDESK_UPDATE_RESULT_CAPTURE_DIR"] {
                    let name: String?
                    switch state {
                    case .checking: name = "checking"
                    case .upToDate: name = "up-to-date"
                    case .available, .needsInstallableLocation: name = "available"
                    case .failed: name = "failed"
                    default: name = nil
                    }
                    if let name {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            guard let window = self.updateWindow, window.isVisible else { return }
                            Self.capture(window: window, to: directory + "/" + name + ".png")
                        }
                    }
                }
                // 演练：发现更新后打开更新窗口并自截
                if let capture = ProcessInfo.processInfo.environment["BARDESK_UPDATE_WINDOW_CAPTURE"], state.available != nil {
                    self.showUpdateWindow()
                    // 第一张：发现更新的初始状态；第二张：约 3 秒后的下载或安装状态
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        guard let window = self.updateWindow else { return }
                        Self.capture(window: window, to: capture)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4.3) {
                        guard let window = self.updateWindow, window.isVisible else { return }
                        let second = (capture as NSString).deletingPathExtension + "-2." + (capture as NSString).pathExtension
                        Self.capture(window: window, to: second)
                    }
                }
            }
            .store(in: &cancellables)
        settings.$autoCheckUpdates
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                guard let self else { return }
                self.updater.startAutomaticChecks(enabled: enabled)
                // 菜单里「检查更新…」行尾的「自动 / 手动」跟着变
                self.rebuildMenu()
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .bardeskShowUpdateWindow)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.showUpdateWindow() }
            .store(in: &cancellables)
    }

    @objc private func showUpdateAction() { showUpdateWindow() }

    @objc private func checkUpdatesAction() { updater.checkNow() }

    /// 更新窗口：版本号、更新内容、下载进度与安装状态（由菜单栏、偏好页与更新状态共同打开）
    func showUpdateWindow() {
        guard !away.active else { return }
        if updateWindow == nil {
            let view = UpdateWindowView(
                updater: updater,
                onInstall: { [weak self] in
                    self?.verifyReturn { owner in
                        owner.updater.downloadAndInstall()
                    }
                },
                onLater: { [weak self] in self?.updateWindow?.close() }
            )
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 540, height: 500),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.contentView = NSHostingView(rootView: view)
            window.center()
            window.isReleasedWhenClosed = false
            updateWindow = window
        }
        updateWindow?.title = l10n.t(.updateWindowTitle)
        NSApp.activate(ignoringOtherApps: true)
        updateWindow?.makeKeyAndOrderFront(nil)
        Log.info("update window shown")
    }

    private func setupHotkey() {
        HotkeyService.shared.onAway = { [weak self] in self?.toggleAway() }
        away.onPreview = { [weak self] in self?.enterAway() }
        away.onShortcutChanged = { index in
            HotkeyService.shared.registerAway(HotkeyService.awayPresets[index])
        }
        away.registerShortcut()
        HotkeyService.shared.onToggle = { [weak self] in self?.toggleVisible() }
        let preset = HotkeyService.presets[settings.hotkeyIndex]
        if HotkeyService.shared.register(preset) {
            Log.info("hotkey registered \(preset.label)")
        } else {
            Log.error("hotkey registration failed (in use by another app)")
        }
    }

    private func observe(startHidden: Bool = false) {
        // 在首条异步通知到达前就记录缺屏，避免启动时快速重连被误当成已显示。
        presentation.start(available: binder.target != nil, allDisplays: startHidden)
        MotionEnvironment.shared.setWindowVisible(visible)
        binder.$target
            .receive(on: RunLoop.main)
            .sink { [weak self] screen in
                guard let self, self.presentation.acceptTargetChange(screen?.displayID, current: self.binder.target?.displayID)
                else { return }
                self.binder.unlockedDisplayID = nil
                self.syncDashboards()
            }
            .store(in: &cancellables)

        binder.$screens
            .sink { [weak self] screens in
                guard let self else { return }
                // 拔屏时立即移除失效窗口；其余屏保留显隐意图。等绑定器重选编辑目标后再排布。
                if screens.isEmpty { self.away.gate.cancel() }
                let available = AwayFixture.displays ?? screens.map {
                    DashboardDisplay(identity: $0.selectionIdentity, frame: $0.frame)
                }
                AwayStore.shared.reconcile(available)
                if self.away.active { self.syncAway(available) }
                let lostWindow = self.binder.target != nil && !self.binder.currentTargetIsPresent(in: screens)
                if lostWindow {
                    self.presentation.targetLost(allDisplays: self.binder.allDisplays, hasOtherScreens: !screens.isEmpty)
                    self.appliedCanvas = nil
                    self.window.hide()
                    if !self.away.active { MotionEnvironment.shared.setWindowVisible(self.visible) }
                    self.updateWakeLock()
                }
                self.picker?.refresh(screens: screens, recommended: self.binder.autoCandidate(in: screens))
                DispatchQueue.main.async { [weak self] in self?.syncDashboards() }
            }
            .store(in: &cancellables)

        MotionEnvironment.shared.$suspended.sink { [weak self] suspended in
            if suspended { self?.away.gate.cancel() }
            self?.updateWakeLock(suspended: suspended)
        }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)
            .filter { $0.object is DashboardWindow }
            .sink { [weak self] _ in self?.updateWakeLock() }
            .store(in: &cancellables)

        settings.$launchAtLogin
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)
        settings.$launchAtLoginNeedsApproval
            .dropFirst()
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
                self.syncDashboards()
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
            .sink { [weak self] _ in
                guard let self else { return }
                self.rebuildMenu()
                self.picker?.refresh(screens: self.binder.screens, recommended: self.binder.autoCandidate())
            }
            .store(in: &cancellables)

        // 语言切换：菜单栏、选屏面板、偏好窗口标题即时刷新（仪表盘经 AppSettings 环境自行刷新）
        settings.$resolvedLanguage
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                NSApp.mainMenu = Self.editingMenu(self.l10n)
                self.picker?.table = self.l10n
                self.picker?.refresh(screens: self.binder.screens, recommended: self.binder.autoCandidate())
                self.prefsWindow?.title = self.l10n.t(.prefsWindowTitle)
                self.updateWindow?.title = self.l10n.t(.updateWindowTitle)
                self.aboutWindow?.title = self.l10n.t(.menuAbout)
                self.tipsWindow?.title = self.l10n.t(.tipsTitle)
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
    }

    // MARK: - 窗口几何与数据源

    /// 离席层不借用日常窗口。拔掉日常目标屏时仍覆盖其他屏，也不把当前离席布局写入日常配置。
    private func syncAway(_ screens: [DashboardDisplay]) {
        MotionEnvironment.shared.setWindowVisible(!screens.isEmpty)
        AwayRotation.shared.reconcile(screens, store: .shared)
        companions.reconcile(screens, excluding: nil, pinned: true) { makeWindow(for: $0) }
        if window.isVisible { window.hide() }
        updateWakeLock()
    }

    private func syncDashboards(bringForward: Bool = false) {
        if away.active {
            syncAway(binder.awayDisplays)
        } else {
            let showing = visible && binder.target != nil
            if window.pinned != isPinned { window.pinned = isPinned }
            MotionEnvironment.shared.setWindowVisible(showing)
            applyWindowGeometry()
            if showing && (bringForward || !window.isVisible) { window.show() }
            if !showing && window.isVisible { window.hide() }
            companions.removeMissing(from: [])
            AwayRotation.shared.stop()
            updateWakeLock()
        }
        updateRequiredMetrics()
        syncCarousel()
        rebuildMenu()
    }

    private func updateWakeLock(suspended: Bool? = nil) {
        let awake = away.active && !(suspended ?? MotionEnvironment.shared.suspended)
            && companions.windows.values.contains { $0.isVisible && $0.occlusionState.contains(.visible) }
        if away.active { AwayRotation.shared.setPaused(!awake) }
        wakeLock.update(active: awake)
    }

    private func activeProfile() -> DisplayProfile? {
        binder.target.map { effectiveProfile(for: $0) }
    }

    private func effectiveProfile(for screen: NSScreen) -> DisplayProfile {
        DashboardRoot.resolvedProfile(id: screen.displayID)
    }

    private func syncCarousel() {
        let carousel = BackgroundCarousel.shared
        guard !away.active, let screen = binder.target else { carousel.stopScheduling(); return }
        let profile = effectiveProfile(for: screen)
        if profile.usesVideoWallpaper {
            carousel.stopScheduling()
        } else {
            carousel.schedule(displayID: screen.displayID, config: profile.activeSlideshow,
                              current: profile.activeWallpaperID, kind: profile.wallpaperKind)
        }
    }

    func advanceBackground(reason: String) {
        guard !away.active, let screen = binder.target else { return }
        let profile = effectiveProfile(for: screen)
        guard !profile.usesVideoWallpaper else { return }
        let carousel = BackgroundCarousel.shared
        let next = carousel.nextWallpaper(after: profile.activeWallpaperID, kind: profile.wallpaperKind, config: profile.activeSlideshow)
        carousel.markAdvanced()
        guard next != profile.activeWallpaperID else { return }
        profiles.update(for: screen.displayID) {
            if profile.wallpaperKind == .still { $0.background = next }
            else if let scene = DynamicWallpaper(rawValue: next) { $0.dynamicWallpaper = scene }
        }
        Log.info("background carousel -> \(next) kind=\(profile.wallpaperKind.rawValue) reason=\(reason)")
    }

    /// 让窗口跟随目标屏的画布配置；解锁态或画布未变化时不重复 setFrame
    private func applyWindowGeometry() {
        guard let screen = binder.dashboardScreen else { return }
        if binder.unlockedDisplayID == screen.displayID { return }
        let profile = effectiveProfile(for: screen)
        if let applied = appliedCanvas, applied.displayID == screen.displayID,
           applied.screenFrame == screen.frame, applied.canvas == profile.canvas, window.isLocked,
           window.frame == DashboardWindow.resolveFrame(for: screen, canvas: profile.canvas) {
            return
        }
        window.attach(to: screen, canvas: profile.canvas)
        appliedCanvas = (screen.displayID, screen.frame, profile.canvas)
    }

    /// 各屏取并集，共享同一份采样。
    private func updateRequiredMetrics() {
        guard !overrides.previewData else { return }
        let hasBattery = metrics.capabilities.hasBattery ?? overrides.hasBattery
        var required = Set<MetricKind>()
        if away.active {
            for screen in binder.awayDisplays {
                let profile = AwayStore.shared.profile(for: screen.identity)
                required.formUnion(profile.requiredMetrics(layout: profile.resolveLayout(for: screen.frame.size),
                                                          hasBattery: hasBattery))
            }
        } else if let screen = binder.target {
            let profile = effectiveProfile(for: screen)
            required.formUnion(profile.requiredMetrics(layout: profile.resolveLayout(for: screen), hasBattery: hasBattery))
        }
        metrics.updateRequiredMetrics(required)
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
        guard !binder.allDisplays, let screen = binder.target else { return }
        binder.unlockedDisplayID = screen.displayID
        window.unlockForEditing()
        Log.info("window unlocked for drag/resize on display \(screen.displayID)")
    }

    /// 把用户拖动 / 缩放出的窗口位置写回适配档（尺寸 + 九宫格锚点 + 偏移）并重新锁定
    private func lockWindow() {
        guard !binder.allDisplays, let screen = binder.target else { return }
        let canvas = CanvasConfig.capture(windowFrame: window.frame, screenFrame: screen.frame, previous: profiles.profile(for: screen.displayID).canvas)
        profiles.update(for: screen.displayID) { $0.canvas = canvas }
        binder.unlockedDisplayID = nil
        appliedCanvas = nil
        applyWindowGeometry()
        Log.info("window locked canvas=\(Int(canvas.width))x\(Int(canvas.height)) anchor=\(canvas.anchor.rawValue) offset=\(Int(canvas.offsetX)),\(Int(canvas.offsetY))")
    }

    // MARK: - 调试截图与采集验收日志

    /// 在隔离测试套件中走真实菜单、两种快捷键回调及窗口，不访问用户的凭据或生产设置。
    private func scheduleAwayProbeIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["BARDESK_AWAY_PROBE_DIR"], !path.isEmpty, overrides.previewData,
              overrides.screen != nil, AwayFixture.displays == nil, env["BARDESK_EXIT_AFTER"] != nil,
              env["BARDESK_DEFAULTS_SUITE"]?.hasPrefix("bardesk.tests.") == true else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, let screen = binder.target, !away.gate.isEnabled else { return }
            let identity = screen.selectionIdentity
            let store = AwayStore.shared
            let original = activeProfile()
            let frame = window.frame
            let url = URL(fileURLWithPath: path)
            var configuration = AwayConfiguration()
            configuration.mode = .clock
            configuration.profile.selectDynamicWallpaper(.mist)
            let timed = env["BARDESK_AWAY_ROTATION_PROBE"] == "1"
            if timed {
                configuration.profile.dynamicSlideshow = SlideshowConfig(
                    interval: .custom, themes: [DynamicWallpaper.mist.id, DynamicWallpaper.koi.id], customSeconds: 10)
            }
            store.save(configuration, for: identity)
            HotkeyService.shared.onAway?()
            try? await Task.sleep(for: .seconds(1.5))
            guard let cover = companions.windows[identity], let menu = cover.contextMenuProvider?() else { return }
            let covered = away.active && wakeLock.isActive && !window.isVisible && cover.isVisible
                && cover.frame == screen.frame && companions.windows.count == binder.awayDisplays.count
            Self.capture(window: cover, to: url.appendingPathComponent("clock.png").path)
            if timed {
                try? await Task.sleep(for: .seconds(10))
                guard AwayRotation.shared.profile(for: identity, store: store).dynamicWallpaper == .koi,
                      store.profile(for: identity).dynamicWallpaper == .mist else { return }
                Self.capture(window: cover, to: url.appendingPathComponent("next-clock.png").path)
            }
            HotkeyService.shared.onToggle?()
            try? await Task.sleep(for: .milliseconds(500))
            let restored = !away.active && !wakeLock.isActive && window.isVisible && window.frame == frame
                && activeProfile() == original && companions.windows.isEmpty
            HotkeyService.shared.onToggle?()
            configuration.mode = .widgets
            configuration.profile.enabledWidgets = [.cpu, .memory]
            configuration.profile.selectStillWallpaper(.blueHour)
            if timed {
                configuration.profile.slideshow = SlideshowConfig(
                    interval: .custom, themes: [BackgroundTheme.blueHour.id, BackgroundTheme.teaTerraces.id],
                    customSeconds: 10, transitionSeconds: 0.6)
                store.applyBackground(configuration.profile, to: nil)
            }
            store.save(configuration, for: identity)
            away.preview()
            try? await Task.sleep(for: .seconds(1))
            guard let cover2 = companions.windows[identity], let current = cover2.contextMenuProvider?() else { return }
            Self.capture(window: cover2, to: url.appendingPathComponent("widgets.png").path)
            if timed {
                try? await Task.sleep(for: .seconds(11))
                guard AwayRotation.shared.profile(for: identity, store: store).background == BackgroundTheme.teaTerraces.id,
                      store.profile(for: identity).background == BackgroundTheme.blueHour.id else { return }
                Self.capture(window: cover2, to: url.appendingPathComponent("next-widgets.png").path)
            }
            let menuOK = current.items.last?.title == menu.items.last?.title && current.items.count == 3
            current.performActionForItem(at: current.items.count - 1)
            try? await Task.sleep(for: .milliseconds(500))
            let hidden = !away.active && !wakeLock.isActive && !window.isVisible && companions.windows.isEmpty
                && binder.target?.selectionIdentity == identity && activeProfile() == original
            let results = ["covered": covered, "visibleRestored": restored, "hiddenRestored": hidden, "returnMenu": menuOK]
            try? JSONEncoder().encode(results).write(to: url.appendingPathComponent("results.json"))
        }
    }

    private func scheduleDebugCapturesIfRequested() {
        let env = ProcessInfo.processInfo.environment
        if let directory = env["BARDESK_FRAME_CAPTURE_DIR"] {
            let count = min(240, max(2, Int(env["BARDESK_FRAME_CAPTURE_COUNT"] ?? "") ?? 33))
            let fps = min(24, max(1, Double(env["BARDESK_FRAME_CAPTURE_FPS"] ?? "") ?? 4))
            let windowNumber = UInt32(truncatingIfNeeded: window.windowNumber)
            debugFrameRecorder?.cancel()
            let recorder = DebugFrameRecorder(
                windowNumber: windowNumber, directory: directory, frameCount: count,
                framesPerSecond: fps
            )
            debugFrameRecorder = recorder
            recorder.start()
        }
        if let out = env["BARDESK_ABOUT_CAPTURE"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.openAbout()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    guard let window = self?.aboutWindow else { return }
                    Self.capture(window: window, to: out)
                }
            }
        }
        if let out = env["BARDESK_SELF_CAPTURE"] {
            let delay = env["BARDESK_CAPTURE_DELAY"].flatMap(Double.init) ?? 3
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                Self.capture(window: self.window, to: out)
            }
        }
        // BARDESK_MENU_CAPTURE=/path.png（BARDESK_MENU_TARGET=子菜单标题）：弹出状态栏菜单并自截。
        // popUp 是同步的：先排好截图定时器，它在菜单跟踪的嵌套事件循环里触发，截完收起菜单
        if let out = env["BARDESK_MENU_CAPTURE"] {
            let target = env["BARDESK_MENU_TARGET"] ?? "root"
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, let button = self.statusItem.button, button.window != nil else { return }
                let menu: NSMenu
                if target == "root" {
                    menu = self.statusMenu ?? NSMenu()
                } else if let submenu = Self.findSubmenu(titled: target, in: self.statusMenu) {
                    menu = submenu
                } else {
                    Log.warn("menu capture: no submenu titled \(target)")
                    return
                }
                let timer = Timer(timeInterval: 1.0, repeats: false) { _ in
                    // 定时器在主线程触发：同步截图并收起菜单，不经过并发调度
                    MainActor.assumeIsolated {
                        Log.info("menu capture: timer fired")
                        self.captureMenuRegion(to: out)
                        menu.cancelTracking()
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
                Log.info("menu capture: popping up \(target) with \(menu.items.count) items")
                // 使用同一个菜单对象弹出和收起，避免按钮回调重建菜单后定时器关错实例。
                self.presentStatusMenu(menu, from: button)
                Log.info("menu capture: tracking ended")
            }
        }
        // BARDESK_STATUS_ICON_CAPTURE=/path.png：自截状态栏图标（核对更新提示点）。
        // 菜单栏图标的窗口归系统的菜单栏进程所有，按本进程列不出来；只截图标自身那一小块屏幕。
        if let out = env["BARDESK_STATUS_ICON_CAPTURE"] {
            // BARDESK_CAPTURE_DELAY 可推迟到指定秒数再截（默认 3 秒），用来截之后发生的事
            let delay = Double(env["BARDESK_CAPTURE_DELAY"] ?? "") ?? 3
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, let button = self.statusItem.button, let window = button.window else { return }
                let anchor = window.convertToScreen(button.convert(button.bounds, to: nil)).insetBy(dx: -2, dy: -2)
                let mainHeight = NSScreen.screens[0].frame.height
                let cgRect = CGRect(x: anchor.minX, y: mainHeight - anchor.maxY, width: anchor.width, height: anchor.height)
                guard let image = bd_create_screen_image(cgRect)?.takeRetainedValue() else {
                    Log.warn("status icon capture failed")
                    return
                }
                Self.writePNG(image, to: out, label: "status icon")
            }
        }
        if let out = env["BARDESK_PREFS_CAPTURE"] {
            let scrollBeforeCapture = env["BARDESK_PREFS_SCROLL"] == "bottom"
            let tab = env["BARDESK_PREFS_TAB"].flatMap { name in
                name == "background" ? .canvas : PrefsState.Tab(rawValue: name)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                if let tab { self?.showPreferences(initialTab: tab) } else { self?.openPreferences() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let parent = self?.prefsWindow else { return }
                    let window = parent.attachedSheet ?? parent
                    // BARDESK_PREFS_SCROLL=bottom：先把页面滚到底再截，用来核对页面下半部分
                    if scrollBeforeCapture, let contentView = window.contentView,
                       let scrollView = Self.firstScrollView(in: contentView) {
                        let clip = scrollView.contentView
                        // 文档视图原点在左上（flipped）时滚到最底下；否则原点就在顶上，不动
                        let bottom = clip.isFlipped ? max(0, (scrollView.documentView?.bounds.height ?? 0) - scrollView.contentSize.height) : 0
                        clip.scroll(to: CGPoint(x: 0, y: bottom))
                        scrollView.reflectScrolledClipView(clip)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + (scrollBeforeCapture ? 0.6 : 0)) {
                        Self.capture(window: window, to: out)
                        // 截完先收起测试表单，否则 AppKit 会推迟自动退出。
                        if env["BARDESK_AWAY_SHEET"] != nil, AwayFixture.displays != nil {
                            self?.prefsState.away.edit = nil
                        }
                    }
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
                self.selectLanguageFromMenu(.en)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                guard let self else { return }
                self.logMenuTitles(phase: "after-switch-to-en")
                Self.capture(window: self.window, to: directory + "/l10n-en.png")
                self.selectLanguageFromMenu(.zhHans)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                guard let self else { return }
                self.logMenuTitles(phase: "after-switch-to-zh")
                Self.capture(window: self.window, to: directory + "/l10n-zh.png")
            }
        }
        // BARDESK_THEME_SWITCH_AT=2,4：到点切到轮播序列的下一张，用于自截交叉淡化的中间态
        for seconds in overrides.themeSwitchAt {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
                self?.advanceBackground(reason: "debug-timer")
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
        let titles = statusMenu?.items.map { $0.title.isEmpty ? "-" : $0.title } ?? []
        Log.info("menu titles [\(phase)] lang=\(settings.resolvedLanguage == .zhHans ? "zh-Hans" : "en"): \(titles.joined(separator: " | "))")
    }

    /// 语言回归经过用户实际点击的菜单 action，避免只验证设置赋值。
    private func selectLanguageFromMenu(_ language: AppLanguage) {
        for item in statusMenu?.items ?? [] {
            guard let submenu = item.submenu,
                  let index = submenu.items.firstIndex(where: {
                      $0.action == #selector(switchLanguage(_:)) && ($0.representedObject as? String) == language.rawValue
                  }) else { continue }
            submenu.performActionForItem(at: index)
            Log.info("language menu action exercised -> \(language.rawValue)")
            return
        }
        Log.error("language menu action missing -> \(language.rawValue)")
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

    /// 截取状态栏菜单本身：菜单是本进程的弹出窗口，按窗口编号截取，不带上菜单栏上的其它内容
    private func captureMenuRegion(to path: String) {
        guard let image = Self.captureOwnWindow(matching: { $0 == Self.menuWindowLevel }) else {
            Log.warn("menu capture failed: popup menu window not found")
            return
        }
        Self.writePNG(image, to: path, label: "menu")
    }

    /// 将菜单与图标放在同一张真实屏幕截图里，核对实际点击后的锚点。
    private func captureStatusMenuAlignment(buttonFrame: NSRect, to path: String) {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let entry = list.first(where: {
                  ($0[kCGWindowOwnerPID as String] as? Int) == Int(ProcessInfo.processInfo.processIdentifier)
                      && ($0[kCGWindowLayer as String] as? Int) == Self.menuWindowLevel
              }), let bounds = entry[kCGWindowBounds as String] as? [String: CGFloat],
              let x = bounds["X"], let y = bounds["Y"], let width = bounds["Width"], let height = bounds["Height"],
              let primary = NSScreen.screens.first else { return }
        let menuFrame = CGRect(x: x, y: y, width: width, height: height)
        let iconFrame = CGRect(x: buttonFrame.minX, y: primary.frame.maxY - buttonFrame.maxY,
                               width: buttonFrame.width, height: buttonFrame.height)
        let region = menuFrame.union(iconFrame).insetBy(dx: -6, dy: -6)
        Log.info("status menu captured bounds=\(NSStringFromRect(menuFrame)) icon=\(NSStringFromRect(iconFrame))")
        guard let image = bd_create_screen_image(region)?.takeRetainedValue() else { return }
        Self.writePNG(image, to: path, label: "status menu alignment")
    }

    /// 弹出菜单的窗口层级（NSPopUpMenuWindowLevel）
    private static let menuWindowLevel: Int = 101

    /// 按层级截取本进程的某个在屏窗口
    private static func captureOwnWindow(matching level: (Int) -> Bool) -> CGImage? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let pid = ProcessInfo.processInfo.processIdentifier
        let candidates = list.filter {
            ($0[kCGWindowOwnerPID as String] as? Int) == Int(pid) && level($0[kCGWindowLayer as String] as? Int ?? 0)
        }
        guard let window = candidates.max(by: {
            ($0[kCGWindowBounds as String] as? [String: Any])?["Height"] as? Double ?? 0
                < ($1[kCGWindowBounds as String] as? [String: Any])?["Height"] as? Double ?? 0
        }), let number = window[kCGWindowNumber as String] as? UInt32 else { return nil }
        return bd_create_window_image(number)?.takeRetainedValue()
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

    /// 原生窗口回归：仅注入当前进程的屏幕清单，禁止改动真实登录项和用户设置域。
    private func scheduleScreenLifecycleProbeIfRequested() {
        let env = ProcessInfo.processInfo.environment
        if let path = env["BARDESK_MISSING_SCREEN_PROBE_DIR"],
           let suite = env["BARDESK_DEFAULTS_SUITE"], !suite.isEmpty {
            let directory = URL(fileURLWithPath: path)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self else { return }
                self.recordScreenProbe("startup-missing", directory: directory, target: nil, visible: false, pickerVisible: false)
                if env["BARDESK_PROBE_MANUAL_SHOW"] == "1", let primary = NSScreen.screens.first,
                   let menu = self.statusMenu, let index = menu.items.firstIndex(where: { $0.action == #selector(AppDelegate.toggleVisible) }) {
                    menu.performActionForItem(at: index)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                        self?.recordScreenProbe("fallback-show", directory: directory, target: primary.displayID,
                                                 visible: true, pickerVisible: false)
                    }
                }
            }
        }
        guard let path = env["BARDESK_SCREEN_LIFECYCLE_PROBE_DIR"] else { return }
        guard let suite = env["BARDESK_DEFAULTS_SUITE"], !suite.isEmpty else {
            Log.error("screen lifecycle probe requires an isolated defaults suite")
            return
        }
        let directory = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, let screen = self.binder.target else { return }
            self.debugLoginInitial = self.settings.launchAtLogin
            self.presentation.userSelectedTarget()
            self.binder.bind(to: screen)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.recordScreenProbe("selected", directory: directory, target: screen.displayID, visible: true, pickerVisible: false)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.showPicker() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.3) { [weak self] in
                guard let self else { return }
                self.recordScreenProbe("picker", directory: directory, target: screen.displayID, visible: true, pickerVisible: true)
                if let panel = self.picker?.presentedWindow { Self.capture(window: panel, to: directory.appendingPathComponent("picker.png").path) }
                let primaryTop = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
                let area = CGRect(x: screen.frame.minX, y: primaryTop - screen.frame.maxY,
                                  width: screen.frame.width, height: screen.frame.height)
                if env["BARDESK_PROBE_SKIP_SCREEN_CAPTURE"] != "1", let image = bd_create_screen_image(area)?.takeRetainedValue() {
                    Self.writePNG(image, to: directory.appendingPathComponent("picker-on-dashboard.png").path, label: "picker screen")
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self else { return }
                self.picker?.hide()
                self.debugScreensOverride = []
                self.binder.rebind()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    self?.recordScreenProbe("disconnected", directory: directory, target: nil, visible: false, pickerVisible: false)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                guard let self else { return }
                self.debugScreensOverride = NSScreen.screens
                self.binder.rebind()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    self?.recordScreenProbe("reconnected", directory: directory, target: screen.displayID, visible: false, pickerVisible: false)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                self?.toggleVisible()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    guard let self else { return }
                    self.recordScreenProbe("manual-show", directory: directory, target: screen.displayID, visible: true, pickerVisible: false)
                    self.settings.refreshLaunchAtLogin()
                    let passed = self.debugScreenProbeResults.count == 5
                        && self.debugScreenProbeResults.allSatisfy { $0["passed"] as? Bool == true }
                        && self.debugLoginInitial == self.settings.launchAtLogin
                    let report: [String: Any] = ["passed": passed, "source": "native windows with injected inventory; no physical display reconfiguration",
                                                  "loginStateUnchanged": self.debugLoginInitial == self.settings.launchAtLogin,
                                                  "states": self.debugScreenProbeResults]
                    if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
                        try? data.write(to: directory.appendingPathComponent("verification.json"), options: .atomic)
                    }
                    Log.info("screen lifecycle native probe finished passed=\(passed)")
                }
            }
        }
    }

    private func recordScreenProbe(_ stage: String, directory: URL, target: CGDirectDisplayID?, visible: Bool, pickerVisible: Bool) {
        let panel = picker?.presentedWindow
        let actualPickerVisible = panel?.isVisible == true
        let above = !actualPickerVisible || (panel!.level.rawValue > window.level.rawValue)
        let screenActionsNested = statusMenu?.items.contains {
            $0.title == l10n.t(.menuReselectScreen) || $0.title == l10n.t(.menuAllScreens)
        } == false
        let submenu = statusMenu?.items.first(where: { $0.title == l10n.t(.menuScreens) })?.submenu
        let topReselect = submenu?.items.first?.title == l10n.t(.menuReselectScreen)
        let separated = binder.screens.isEmpty || submenu?.items.dropFirst().first?.isSeparatorItem == true
        let showEnabled = statusMenu?.items.first(where: { $0.action == #selector(AppDelegate.toggleVisible) })?.isEnabled == true
        let frameMatches = binder.target.map { screen in
            window.frame == DashboardWindow.resolveFrame(for: screen, canvas: activeProfile()?.canvas ?? CanvasConfig())
        } ?? false
        let record: [String: Any] = ["showEnabled": showEnabled, "frameMatches": frameMatches,
                                     "customLayout": activeProfile()?.customLayout == true,
                                     "stage": stage, "target": binder.target.map { Int($0.displayID) } as Any? ?? NSNull(),
                                     "savedTarget": DisplayProfileStore.shared.boundDisplayID.map { Int($0) } as Any? ?? NSNull(),
                                     "dashboardVisible": window.isVisible, "visibleIntent": presentation.isVisible,
                                     "pickerVisible": actualPickerVisible, "pickerAboveDashboard": above,
                                     "screensMenu": submenu?.items.map { $0.isSeparatorItem ? "---" : $0.title } ?? [],
                                     "passed": binder.target?.displayID == target && window.isVisible == visible
                                         && actualPickerVisible == pickerVisible && above && screenActionsNested && topReselect && separated]
        debugScreenProbeResults.append(record)
        if let data = try? JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent(stage + ".json"), options: .atomic)
        }
    }

    // MARK: - 动作

    @objc private func pageQuota(_ sender: NSMenuItem) {
        NotificationCenter.default.post(name: .quotaTurnPage, object: sender.tag)
    }

    @objc private func refreshQuota() {
        NotificationCenter.default.post(name: .quotaRefreshRequested, object: nil)
    }

    @objc private func toggleAway() {
        if away.active { verifyReturn { _ in } }
        else { enterAway() }
    }

    private func enterAway() {
        guard !away.active, AwayFixture.displays == nil else { return }
        binder.rebind()
        guard let first = binder.awayDisplays.first, away.begin() else { return }
        awayOrigin = binder.target?.selectionIdentity ?? first.identity
        coveredPanels = [prefsWindow, updateWindow, tipsWindow, aboutWindow, picker?.presentedWindow]
            .compactMap { $0 }.filter { $0.isVisible }
        for panel in coveredPanels { panel.orderOut(nil) }
        syncDashboards()
        Log.info("away entered displays=\(companions.windows.count) verified=\(away.requiresVerification)")
    }

    /// 右键、两个快捷键与菜单调用同一返回路径。取消或验证失败不会执行原操作。
    private func verifyReturn(_ reason: L10nKey = .verifyReturnReason, action: @escaping (AppDelegate) -> Void) {
        guard away.active else { action(self); return }
        away.requestReturn(reason: l10n.t(reason), failure: { [weak self] in
            guard let self else { return }
            let alert = NSAlert()
            alert.messageText = self.l10n.t(.verifyReturnFailed)
            alert.window.level = ScreenPickerCoordinator.presentationLevel
            alert.runModal()
        }) { [weak self] in
            guard let self else { return }
            self.awayOrigin = nil
            self.syncDashboards()
            for panel in self.coveredPanels {
                if panel === self.picker?.presentedWindow { self.showPicker() }
                else { panel.orderFrontRegardless() }
            }
            self.coveredPanels.removeAll()
            Log.info("away returned dailyVisible=\(self.visible)")
            action(self)
        }
    }

    private func hideDashboards() {
        visible = false
        syncDashboards()
        Log.info("toggle visible=false display=\(binder.target?.displayID.description ?? "none")")
    }

    @objc private func toggleVisible() {
        if away.active { toggleAway(); return }
        if visible && binder.target != nil {
            verifyReturn { $0.hideDashboards() }
            return
        }
        if binder.prepareForShow() {
            presentation.userSelectedTarget()
            picker?.hide()
            appliedCanvas = nil
        } else {
            presentation.targetChanged(available: false)
            if !binder.hasRememberedSelection { showPicker() }
        }
        syncDashboards()
        Log.info("toggle visible=\(visible) display=\(binder.target?.displayID.description ?? "none")")
    }

    /// 常驻进程被用户从访达再次打开时也视作主动显示，已显示时不反向隐藏。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !away.active && !visible { toggleVisible() }
        return false
    }

    @objc private func togglePinned() {
        settings.pinned.toggle()
    }

    @objc private func toggleLaunchAtLogin() {
        settings.setLaunchAtLogin(!settings.launchAtLogin)
        rebuildMenu()
        if settings.launchAtLoginMessage != nil { showPreferences(initialTab: .general) }
    }

    @objc private func switchScreen(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? CGDirectDisplayID else { return }
        selectScreen(id)
    }

    private func selectScreen(_ id: CGDirectDisplayID) {
        guard let identity = binder.screens.first(where: { $0.displayID == id })?.selectionIdentity else { return }
        picker?.hide()
        verifyReturn { owner in
            // 验证期间屏幕可能被换走，数字编号也可能被系统复用。
            guard let screen = owner.binder.screens.first(where: { $0.selectionIdentity == identity }) else { return }
            owner.binder.bind(to: screen)
            owner.presentation.userSelectedTarget()
            owner.syncDashboards(bringForward: true)
        }
    }

    @objc private func switchSkin(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let skin = Skin(rawValue: raw), let id = binder.target?.displayID else { return }
        profiles.setSkin(skin, for: id)
        Log.info("skin -> \(skin.rawValue) for display \(id)")
    }

    @objc private func switchBackground(_ sender: NSMenuItem) {
        guard let theme = (sender.representedObject as? String).flatMap(BackgroundTheme.init(rawValue:)),
              let id = binder.target?.displayID else { return }
        profiles.update(for: id) { $0.selectStillWallpaper(theme) }
        Log.info("background -> \(theme.rawValue) for display \(id)")
    }

    @objc private func switchDynamicWallpaper(_ sender: NSMenuItem) {
        guard let scene = (sender.representedObject as? String).flatMap(DynamicWallpaper.resolve),
              let id = binder.target?.displayID else { return }
        profiles.update(for: id) { $0.selectDynamicWallpaper(scene) }
        Log.info("dynamic wallpaper -> \(scene.rawValue) for display \(id)")
    }

    @objc private func toggleBackgroundAutoSwitch(_ sender: NSMenuItem) {
        guard let kind = (sender.representedObject as? String).flatMap(WallpaperKind.init(rawValue:)),
              let id = binder.target?.displayID else { return }
        profiles.update(for: id) { $0.toggleAutoSwitch(kind) }
        Log.info("background auto-switch toggled kind=\(kind.rawValue) for display \(id)")
    }

    @objc private func applyPreset(_ sender: NSMenuItem) {
        guard let preset = (sender.representedObject as? String).flatMap(LayoutPreset.init(rawValue:)),
              let id = binder.target?.displayID else { return }
        profiles.applyPreset(preset, for: id)
        Log.info("layout preset -> \(preset.rawValue) for display \(id)")
    }

    @objc private func showPickerAction() { showPicker() }

    @objc private func switchLanguage(_ sender: NSMenuItem) {
        guard let language = (sender.representedObject as? String).flatMap(AppLanguage.init(rawValue:)) else { return }
        settings.language = language
        // 即使两种偏好解析成同一种语言，也立即刷新勾选项。
        rebuildMenu()
        Log.info("language preference -> \(language.rawValue)")
    }

    @objc private func openCustomLayout() {
        if let screen = binder.target {
            let layout = effectiveProfile(for: screen).resolveLayout(for: screen)
            profiles.update(for: screen.displayID) { $0.useCustomLayout(layout: layout) }
        }
        showPreferences(initialTab: .widgets)
    }

    @objc private func openTips() {
        if tipsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 778, height: 482),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
            )
            window.contentView = NSHostingView(rootView: TipsView(state: tipsState, settings: settings))
            window.contentMinSize = NSSize(width: 690, height: 320)
            window.center()
            window.isReleasedWhenClosed = false
            tipsWindow = window
        }
        tipsWindow?.title = l10n.t(.tipsTitle)
        tipsWindow?.level = ScreenPickerCoordinator.presentationLevel
        NSApp.activate(ignoringOtherApps: true)
        tipsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func openAbout() {
        if aboutWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 380, height: 380),
                styleMask: [.titled, .closable], backing: .buffered, defer: false
            )
            window.contentView = NSHostingView(rootView: AboutView())
            window.center()
            window.isReleasedWhenClosed = false
            aboutWindow = window
        }
        aboutWindow?.title = l10n.t(.menuAbout)
        NSApp.activate(ignoringOtherApps: true)
        aboutWindow?.makeKeyAndOrderFront(nil)
    }

    private func showPicker() {
        Log.info("screen picker shown")
        picker?.show(screens: binder.screens, recommended: binder.autoCandidate(), coveredDisplayID: visible ? binder.target?.displayID : nil)
    }

    @objc func openPreferences() {
        showPreferences(initialTab: .general)
    }

    private func showPreferences(initialTab: PrefsState.Tab) {
        guard !away.active else { return }
        prefsState.tab = initialTab
        if prefsWindow == nil {
            let view = PreferencesView(
                binder: binder,
                metrics: metrics,
                initialTab: initialTab,
                editing: editing,
                onUnlock: { [weak self] in self?.unlockWindow() },
                onShowUpdate: { [weak self] in self?.showUpdateWindow() },
                prefsState: prefsState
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
        prefsWindow?.level = ScreenPickerCoordinator.presentationLevel
        NSApp.activate(ignoringOtherApps: true)
        prefsWindow?.makeKeyAndOrderFront(nil)
    }


    @objc private func quit() {
        verifyReturn(.verifyQuitReason) { _ in
            Log.info("quit")
            NSApp.terminate(nil)
        }
    }
}

/// 窗口根视图：根据目标屏、适配档与自由网格渲染指标页。
/// 不直接订阅 metrics 快照，避免每秒刷新触发根级 UserDefaults 解码与网格重算；只跟随适配档与硬件能力变化。
struct DashboardRoot: View {
    let metrics: MetricsService
    @ObservedObject var binder: DisplayBinder
    @ObservedObject var editing: WindowEditingController
    var fixedDisplay: DisplaySelectionIdentity? = nil
    var refreshOrigin: DisplaySelectionIdentity? = nil
    @ObservedObject private var away = AwayActions.shared
    @ObservedObject private var store = AwayStore.shared
    @ObservedObject private var rotation = AwayRotation.shared
    @ObservedObject private var profiles = ProfileStoreModel.shared
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.bardeskOpenPrefs) private var openPrefs

    private static let overrides = LaunchOverrides.current

    /// 目标屏适配档叠加调试覆盖；轮播切换过之后，背景以写回适配档的值为准（调试覆盖只决定起始主题）
    @MainActor
    static func resolvedProfile(id: CGDirectDisplayID) -> DisplayProfile {
        var profile = ProfileStoreModel.shared.profile(for: id).applying(overrides)
        if BackgroundCarousel.shared.hasAdvanced {
            profile.background = ProfileStoreModel.shared.profile(for: id).background
            profile.dynamicWallpaper = ProfileStoreModel.shared.profile(for: id).dynamicWallpaper
        }
        return profile
    }

    var body: some View {
        let table = L10nTable(lang: settings.resolvedLanguage)
        if fixedDisplay != nil || !away.active {
            dashboard(table)
        }
    }

    private func dashboard(_ table: L10nTable) -> some View {
        GeometryReader { geo in
            let _ = profiles.revision
            let identity = fixedDisplay ?? binder.dashboardScreen?.selectionIdentity
            let id = identity?.displayID ?? 0
            let config = fixedDisplay.map { store.configuration(for: $0) }
            let profile = fixedDisplay.map { rotation.profile(for: $0, store: store) } ?? Self.resolvedProfile(id: id)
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
            let radius: CGFloat = !binder.allDisplays && profile.canvas.mode == .custom ? CGFloat(profile.canvas.clamped().cornerRadius) : 0

            MetricsPage(
                metrics: metrics,
                layout: layout,
                unit: unit,
                scale: CGFloat(profile.scale),
                size: geo.size,
                background: profile.background,
                skin: profile.skin,
                networkPreference: netPref,
                grid: grid,
                backdropMotion: profile.backgroundMotion,
                wallpaperKind: profile.wallpaperKind,
                dynamicWallpaper: profile.dynamicWallpaper,
                backdropSpeed: profile.motionSpeed,
                backdropDimming: profile.backgroundDimming,
                backdropTransition: profile.slideshow.transitionSeconds,
                videoSource: profile.videoSource,
                customImage: profile.customImage,
                presetTitle: profile.preset?.title(table)
            )
            .id(identity)
            .environment(\.quotaContext, QuotaPreview.context() ?? QuotaContext(
                display: id, displayUUID: identity?.uuid, preferences: profile.quota,
                sharedRefreshIdentity: refreshOrigin))
            .environment(\.quotaClickEnabled, binder.unlockedDisplayID == nil)
            .overlay {
                if let config, config.mode == .clock {
                    AwayClock(size: geo.size, date: config.showDate, seconds: config.showSeconds)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                if radius > 0 {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) {
                if fixedDisplay == nil && binder.unlockedDisplayID != nil {
                    WindowLockBar()
                        .padding(.top, max(10, geo.size.height * 0.02))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if fixedDisplay == nil && binder.unlockedDisplayID != nil {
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
