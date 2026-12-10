import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 偏好设置窗口的界面状态（CLT SDK 缺少 @State 宏插件，统一由 ObservableObject 持有）
@MainActor
final class PrefsState: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case widgets
        case canvas
        case general
        var id: String { rawValue }
    }

    @Published var tab: Tab
    @Published var hotkeyError: String?

    init(initialTab: Tab = .widgets) {
        tab = initialTab
    }
}

/// 解锁态下窗口拖动 / 缩放的状态持有者：记录手势起点的窗口矩形，按位移平移或缩放
@MainActor
final class WindowEditingController: ObservableObject {
    private var dragBase: NSPoint?
    private var resizeBase: NSRect?
    weak var window: NSWindow?
    /// 用户点击「重新锁定」后的回调
    var onLock: (() -> Void)?

    func beginDrag() {
        guard dragBase == nil else { return }
        dragBase = window?.frame.origin
    }

    func drag(translation: CGSize) {
        guard let base = dragBase, let window else { return }
        var origin = base
        origin.x += translation.width
        origin.y -= translation.height   // SwiftUI 位移向下为正，AppKit 原点向上为正
        window.setFrameOrigin(origin)
    }

    func endDrag() {
        dragBase = nil
    }

    func beginResize() {
        guard resizeBase == nil else { return }
        resizeBase = window?.frame
    }

    /// 拉右下角缩放：窗口左上角保持不动，宽高跟随手势，并限制在所在屏幕内
    func resize(translation: CGSize) {
        guard let base = resizeBase, let window else { return }
        let limit = window.screen?.visibleFrame ?? base
        let width = min(max(base.width + translation.width, 320), limit.width)
        let height = min(max(base.height - translation.height, 120), limit.height)
        var origin = base.origin
        origin.y = base.maxY - height
        window.setFrame(NSRect(origin: origin, size: CGSize(width: width, height: height)), display: true)
    }

    func endResize() {
        resizeBase = nil
    }
}

/// 设置分为组件布局 / 背景与屏幕 / 通用；布局入口直接聚焦组件的选择与排布。
struct PreferencesView: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var binder: DisplayBinder
    @StateObject private var state: PrefsState

    init(binder: DisplayBinder, metrics: MetricsService, initialTab: PrefsState.Tab, editing: WindowEditingController,
         onUnlock: @escaping () -> Void, onShowUpdate: @escaping () -> Void = {},
         prefsState: PrefsState? = nil) {
        self.binder = binder
        _state = StateObject(wrappedValue: prefsState ?? PrefsState(initialTab: initialTab))
        self.editing = editing
        self.onUnlock = onUnlock
        self.onShowUpdate = onShowUpdate
    }

    private let editing: WindowEditingController
    private let onUnlock: () -> Void
    private let onShowUpdate: () -> Void

    var body: some View {
        let table = L10nTable(lang: settings.resolvedLanguage)
        TabView(selection: $state.tab) {
            WidgetsTab(binder: binder, state: state, hasBattery: binder.hasBattery)
                .tabItem { Label(table.t(.tabWidgets), systemImage: "square.grid.3x3.square") }
                .tag(PrefsState.Tab.widgets)
            CanvasBackgroundTab(
                binder: binder,
                onUnlock: onUnlock,
                onLock: { editing.onLock?() }
            )
                .tabItem { Label(table.t(.tabCanvas), systemImage: "rectangle.inset.filled") }
                .tag(PrefsState.Tab.canvas)
            GeneralTab(binder: binder, settings: settings, state: state, onShowUpdate: onShowUpdate)
                .tabItem { Label(table.t(.tabGeneral), systemImage: "gearshape") }
                .tag(PrefsState.Tab.general)
        }
        .environment(\.l10n, table)
        .frame(minWidth: 640, idealWidth: 720, minHeight: 640, idealHeight: 860)
    }
}

// MARK: - 组件与排版

private struct WidgetsTab: View {
    @ObservedObject var binder: DisplayBinder
    @ObservedObject var state: PrefsState
    @ObservedObject private var profiles = ProfileStoreModel.shared
    let hasBattery: Bool?

    @Environment(\.l10n) private var l10n

    private var targetID: CGDirectDisplayID { binder.target?.displayID ?? 0 }
    private var profile: DisplayProfile { profiles.profile(for: targetID) }
    private var layout: LayoutMode {
        binder.target.map { profile.resolveLayout(for: $0) } ?? .compact
    }
    private var effective: [WidgetID] { profile.effectiveWidgets(layout: layout, hasBattery: hasBattery) }

    var body: some View {
        let enabledOrder = profile.orderedWidgets(layout: layout)
        let ordered = profile.editableWidgets(layout: layout)
        let grid = GridLayoutEngine.resolve(widgets: effective, layout: layout, columns: profile.gridColumns,
                                            rows: profile.gridRows, spans: profile.widgetSpans,
                                            canvas: binder.target.map { profile.canvasSize(of: $0) } ?? CGSize(width: 1920, height: 480))
        Form {
            Section(l10n.t(.targetScreen)) {
                Picker(l10n.t(.targetScreen), selection: Binding(
                    get: { binder.target?.displayID ?? 0 },
                    set: { id in
                        if let screen = binder.screens.first(where: { $0.displayID == id }) {
                            binder.bind(to: screen)
                        }
                    }
                )) {
                    ForEach(binder.screens, id: \.displayID) { screen in
                        Text("\(screen.displayName(l10n))  ·  \(Int(screen.frame.width))×\(Int(screen.frame.height))").tag(screen.displayID)
                    }
                }
                .labelsHidden()
            }

            Section {
                presetChips
                Text(l10n.t(.customLayoutHint))
                    .font(.caption)
                    .foregroundColor(.secondary)
            } header: {
                Text(l10n.t(.layoutPresets))
            }

            Section(l10n.t(.gridLayoutLabel)) {
                gridPickers
                Picker(l10n.t(.layoutLabel), selection: Binding(
                    get: { profile.layout },
                    set: { profiles.setLayout($0, for: targetID) }
                )) {
                    ForEach(LayoutMode.allCases) { Text($0.title(l10n)).tag($0) }
                }
                Picker(l10n.t(.scaleLabel), selection: Binding(
                    get: { profile.scale },
                    set: { profiles.setScale($0, for: targetID) }
                )) {
                    Text(l10n.t(.autoScale)).tag(1.0)
                    Text("75%").tag(0.75)
                    Text("125%").tag(1.25)
                    Text("150%").tag(1.5)
                    Text("200%").tag(2.0)
                }
            }

            Section {
                List {
                    ForEach(ordered) { id in
                        let index = enabledOrder.firstIndex(of: id)
                        WidgetRow(
                            id: id,
                            enabled: effective.contains(id),
                            span: profile.widgetSpans[id] ?? 1,
                            spanAvailable: grid.columns > 1,
                            canMoveUp: index.map { $0 > 0 } ?? false,
                            canMoveDown: index.map { $0 < enabledOrder.count - 1 } ?? false,
                            onToggle: { setEnabled(id, $0) },
                            onSpan: { span in
                                profiles.update(for: targetID) {
                                    $0.useCustomLayout(layout: layout)
                                    $0.widgetSpans[id] = span == 2 ? 2 : nil
                                }
                            },
                            onMoveUp: {
                                guard let index else { return }
                                profiles.update(for: targetID) { $0.swapWidgets(index, index - 1, layout: layout) }
                            },
                            onMoveDown: {
                                guard let index else { return }
                                profiles.update(for: targetID) { $0.swapWidgets(index, index + 1, layout: layout) }
                            }
                        )
                        .moveDisabled(index == nil)
                    }
                    // macOS 上 List 直接支持拖拽排序（onMove），无需编辑态；方向箭头是等价的无障碍入口
                    .onMove { source, destination in
                        // 目录中可能穿插停用组件；先映射为实际布局里的启用下标，停用槽位保持不动。
                        let activeSource = IndexSet(source.compactMap { index in
                            guard ordered.indices.contains(index) else { return nil }
                            return enabledOrder.firstIndex(of: ordered[index])
                        })
                        guard !activeSource.isEmpty else { return }
                        let activeDestination = ordered.prefix(destination).filter { enabledOrder.contains($0) }.count
                        profiles.update(for: targetID) {
                            $0.moveWidgets(from: activeSource, to: activeDestination, layout: layout)
                        }
                    }
                    .deleteDisabled(true)
                }
                .listStyle(.inset)
                .frame(height: max(60, CGFloat(ordered.count) * 46 + 12))

                if hasBattery == false && !profile.forcedWidgets.contains(.battery) {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle")
                            .foregroundColor(.secondary)
                        Text(l10n.t(.batteryAutoHidden))
                            .font(.callout)
                            .foregroundColor(.secondary)
                        Spacer(minLength: 8)
                        Button(l10n.t(.showBatteryAnyway)) {
                            profiles.update(for: targetID) { $0.enableWidget(.battery, layout: layout) }
                        }
                    }
                }
                Text(l10n.t(.widgetOrderHint))
                    .font(.caption)
                    .foregroundColor(.secondary)
                if !grid.overflow.isEmpty {
                    Text(overflowText(grid.overflow))
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            } header: {
                Text(l10n.t(.tabWidgets))
            }

            Section {
                Button(l10n.t(.resetScreen)) {
                    profiles.reset(for: targetID)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var presetChips: some View {
        HStack(spacing: 8) {
            let effectivePreset = profile.selectedPreset(layout: layout)
            ForEach(LayoutPreset.allCases) { preset in
                let selected = effectivePreset == preset
                Button {
                    profiles.applyPreset(preset, for: targetID)
                } label: {
                    Text(preset.title(l10n))
                        .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(selected ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.10), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
            let customSelected = effectivePreset == nil
            Button {
                profiles.update(for: targetID) { $0.useCustomLayout(layout: layout) }
            } label: {
                Text(l10n.t(.presetCustom))
                    .font(.system(size: 12.5, weight: customSelected ? .semibold : .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        customSelected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(customSelected ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.10), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
    }

    /// 行列与组件开关放在同一页，用户无需到背景设置寻找布局选项。
    private var gridPickers: some View {
        HStack(spacing: 8) {
            Text(l10n.t(.gridLayoutLabel))
            Spacer()
            Picker(l10n.t(.gridColumns), selection: Binding(
                get: { profile.gridColumns },
                set: { value in profiles.update(for: targetID) { $0.useCustomLayout(layout: layout); $0.gridColumns = value } }
            )) {
                Text(l10n.t(.autoValue)).tag(0)
                ForEach(1...12, id: \.self) { Text("\($0)").tag($0) }
            }
            .labelsHidden()
            .frame(width: 92)
            Text("×").foregroundColor(.secondary)
            Picker(l10n.t(.gridRows), selection: Binding(
                get: { profile.gridRows },
                set: { value in profiles.update(for: targetID) { $0.useCustomLayout(layout: layout); $0.gridRows = value } }
            )) {
                Text(l10n.t(.autoValue)).tag(0)
                ForEach(1...6, id: \.self) { Text("\($0)").tag($0) }
            }
            .labelsHidden()
            .frame(width: 92)
        }
    }

    /// 开关组件（逻辑在 DisplayProfile，便于单元测试）
    private func setEnabled(_ id: WidgetID, _ on: Bool) {
        profiles.update(for: targetID) { profile in
            if on {
                profile.enableWidget(id, layout: layout)
            } else {
                profile.disableWidget(id, layout: layout)
            }
        }
    }

    private func overflowText(_ overflow: [WidgetID]) -> String {
        l10n.f(.gridOverflow, overflow.map { l10n.t(WidgetRegistry.descriptor($0).title) }.joined(separator: ", "))
    }
}

/// 组件行：色点、标题与说明、排序箭头、占用列宽、启用开关
private struct WidgetRow: View {
    let id: WidgetID
    let enabled: Bool
    let span: Int
    let spanAvailable: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onToggle: (Bool) -> Void
    let onSpan: (Int) -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void

    @Environment(\.l10n) private var l10n

    private static let accents: [WidgetID: Color] = [
        .clock: Color(red: 0.871, green: 0.937, blue: 1.000),
        .cpu: Color(red: 0.573, green: 0.945, blue: 0.804),
        .gpu: Color(red: 1.000, green: 0.808, blue: 0.447),
        .memory: Color(red: 0.843, green: 0.753, blue: 1.000),
        .thermalPower: Color(red: 0.451, green: 0.894, blue: 0.725),
        .network: Color(red: 0.420, green: 0.898, blue: 0.973),
        .disk: Color(red: 1.000, green: 0.831, blue: 0.612),
        .battery: Color(red: 0.737, green: 0.957, blue: 0.522),
        .power: Color(red: 1.000, green: 0.831, blue: 0.471),
        .thermal: Color(red: 0.494, green: 0.910, blue: 1.000),
    ]

    var body: some View {
        let descriptor = WidgetRegistry.descriptor(id)
        return HStack(spacing: 10) {
            Circle()
                .fill(Self.accents[id] ?? .secondary)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(l10n.t(descriptor.title))
                    .font(.system(size: 13, weight: .semibold))
                Text(l10n.t(descriptor.summary))
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(spacing: 0) {
                Button { onMoveUp() } label: { Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold)) }
                    .buttonStyle(.borderless)
                    .disabled(!canMoveUp)
                Button { onMoveDown() } label: { Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)) }
                    .buttonStyle(.borderless)
                    .disabled(!canMoveDown)
            }
            if spanAvailable && enabled {
                Picker(l10n.t(.widgetWidth), selection: Binding(get: { span }, set: onSpan)) {
                    Text(l10n.t(.widthOneCell)).tag(1)
                    Text(l10n.t(.widthTwoCells)).tag(2)
                }
                .labelsHidden()
                .frame(width: 92)
            }
            Toggle("", isOn: Binding(get: { enabled }, set: onToggle))
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityLabel(l10n.t(descriptor.title))
        }
        .opacity(enabled ? 1 : 0.55)
        .padding(.vertical, 2)
    }
}

// MARK: - 通用

private struct GeneralTab: View {
    @ObservedObject var binder: DisplayBinder
    @ObservedObject var settings: AppSettings
    @ObservedObject var state: PrefsState
    @ObservedObject private var updater = ReleaseUpdater.shared
    let onShowUpdate: () -> Void

    @Environment(\.l10n) private var l10n

    var body: some View {
        Form {
            Section(l10n.t(.tabGeneral)) {
                Toggle(l10n.t(.keepOnTop), isOn: $settings.pinned)
                Toggle(l10n.t(.launchAtLogin), isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { settings.setLaunchAtLogin($0) }
                ))
                if let message = settings.launchAtLoginMessage {
                    Text(message).font(.caption).foregroundColor(.orange)
                }
                Picker(l10n.t(.refreshInterval), selection: $settings.refreshInterval) {
                    Text(l10n.f(.secondsFormat, 1)).tag(1.0)
                    Text(l10n.f(.secondsFormat, 2)).tag(2.0)
                    Text(l10n.f(.secondsFormat, 5)).tag(5.0)
                }
                Picker(l10n.t(.networkTile), selection: $settings.networkDisplay) {
                    ForEach(NetworkDisplayPreference.allCases) { pref in
                        Text(pref.title(l10n)).tag(pref)
                    }
                }
            }

            Section(l10n.t(.languageLabel)) {
                Picker(l10n.t(.languageLabel), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title(l10n)).tag(language)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            Section(l10n.t(.hotkeySection)) {
                Picker(l10n.t(.hotkeyBossKey), selection: Binding(
                    get: { settings.hotkeyIndex },
                    set: { index in
                        settings.hotkeyIndex = index
                        let ok = HotkeyService.shared.register(HotkeyService.presets[index])
                        state.hotkeyError = ok ? nil : l10n.t(.hotkeyTaken)
                    }
                )) {
                    ForEach(Array(HotkeyService.presets.enumerated()), id: \.offset) { index, hotkey in
                        Text(hotkey.label).tag(index)
                    }
                }
                if let error = state.hotkeyError {
                    Text(error).foregroundColor(.red).font(.caption)
                }
                Text(l10n.t(.hotkeyHint))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            // 软件更新：自动检查可关；手动检查在这里和菜单栏都有入口，全程不发系统通知
            Section(l10n.t(.updateSection)) {
                Toggle(l10n.t(.autoCheckUpdates), isOn: $settings.autoCheckUpdates)
                HStack(alignment: .top) {
                    Text(updateStatusText)
                        .font(.callout)
                        .foregroundColor(updateStatusColor)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Button(l10n.t(.checkNow)) { updater.checkNow() }
                        .disabled(updater.state.isBusy)
                }
                if case .needsInstallableLocation = updater.state {
                    Text(l10n.t(.updateReadOnlyHint))
                        .font(.caption)
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if updater.state.available != nil {
                    HStack {
                        Button(l10n.t(.updateOpenButton)) { onShowUpdate() }
                        Spacer()
                    }
                }
                Text(lastCheckedText)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    /// 「上次检查」一行：检查没有成功时带上原因（已有更新在提示时状态行不变，靠这一行说明）
    private var lastCheckedText: String {
        let when = updater.lastChecked?.formatted(date: .abbreviated, time: .shortened) ?? l10n.t(.lastCheckedNever)
        guard let failure = updater.lastCheckFailure else { return l10n.f(.lastCheckedAt, when) }
        return l10n.f(.lastCheckedFailed, when, UpdateFailure.text(failure.failure, detail: failure.message, table: l10n))
    }

    private var updateStatusText: String {
        switch updater.state {
        case .idle: return ""
        case .checking: return l10n.t(.checkingUpdate)
        case .upToDate(let version): return l10n.f(.upToDate, version.hasPrefix("v") ? version : "v\(version)")
        case .available(let update), .needsInstallableLocation(let update): return l10n.f(.updateFoundFormat, "v\(update.version)")
        case .downloading(let received, let total):
            return l10n.f(.updateStageDownloading, "\(Int(Double(received) / Double(max(total, 1)) * 100))%")
        case .verifying: return l10n.t(.updateStageVerifying)
        case .installing: return l10n.t(.updateStageInstalling)
        case .failed(let failure, let detail): return l10n.f(.updateCheckFailed, UpdateFailure.text(failure, detail: detail, table: l10n))
        }
    }

    private var updateStatusColor: Color {
        if case .failed = updater.state { return .orange }
        if updater.state.available != nil { return .primary }
        return .secondary
    }
}

// MARK: - 背景与屏幕

/// 「背景与屏幕」页的纯界面状态
@MainActor
final class CanvasTabState: ObservableObject {
    /// 是否正在选择自定义背景文件（图片或视频由所选文件的类型决定）
    @Published var pickingCustomMedia = false
    /// 数值输入先保存草稿，提交或失焦时才校验，避免输入首位数字时被最小值改写。
    @Published var customDurationText = "300"
    @Published var editingCustomDuration = false
    var customDurationKind: WallpaperKind?
}

/// 按屏调整画布尺寸与停靠锚点、动态主题背景、定时轮播和皮肤。
/// 目标屏与适配档按显示器独立记忆；解锁拖动期间画布数值以窗口实际位置为准，重新锁定后才可编辑。
private struct CanvasBackgroundTab: View {
    @ObservedObject var binder: DisplayBinder
    let onUnlock: () -> Void
    let onLock: () -> Void
    @ObservedObject private var profiles = ProfileStoreModel.shared
    @ObservedObject private var environment = MotionEnvironment.shared
    @ObservedObject private var engineStatus = BackgroundEngineStatus.shared
    @StateObject private var ui = CanvasTabState()

    @Environment(\.l10n) private var l10n

    private var targetID: CGDirectDisplayID { binder.target?.displayID ?? 0 }
    private var profile: DisplayProfile { profiles.profile(for: targetID) }
    private var unlocked: Bool { binder.unlockedDisplayID != nil }

    var body: some View {
        Form {
            wallpaperSection
            slideshow
            canvasSection

            Section(l10n.t(.menuSkin)) {
                Picker(l10n.t(.menuSkin), selection: Binding(
                    get: { profile.skin },
                    set: { profiles.setSkin($0, for: targetID) }
                )) {
                    ForEach(Skin.allCases) { Text($0.title(l10n)).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
        }
        .formStyle(.grouped)
        .fileImporter(
            isPresented: $ui.pickingCustomMedia,
            allowedContentTypes: profile.wallpaperKind == .still ? [.image] : [.movie],
            allowsMultipleSelection: false
        ) { result in
            handleCustomMedia(result)
        }
    }

    private var wallpaperSection: some View {
        Section {
            Picker(l10n.t(.backgroundType), selection: Binding(
                get: { profile.wallpaperKind },
                set: { kind in
                    if ui.editingCustomDuration { commitCustomDuration() }
                    ui.editingCustomDuration = false
                    profiles.update(for: targetID) { $0.wallpaperKind = kind }
                    syncCustomDuration(profile.activeSlideshow.customSeconds)
                }
            )) {
                Text(WallpaperKind.dynamic.title(l10n)).tag(WallpaperKind.dynamic)
                Text(WallpaperKind.still.title(l10n)).tag(WallpaperKind.still)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if profile.wallpaperKind == .dynamic {
                dynamicThemeCards
                motionControls
            } else {
                staticThemeCards
            }
            customMediaRows
        } header: {
            HStack {
                Text(l10n.t(.menuBackground))
                Spacer()
                if profile.wallpaperKind == .dynamic { motionStatus }
            }
        } footer: {
            Text(l10n.t(.backgroundTypeSlideshowHint))
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var canvasSection: some View {
        let screenLabel = binder.target.map {
            "\($0.displayName(l10n)) · \(Int($0.frame.width)) × \(Int($0.frame.height))"
        } ?? "—"
        return Section {
            canvasModePicker
            if profile.canvas.mode == .custom {
                // 解锁拖动期间以窗口实际位置为准，重新锁定后才可编辑数值。
                canvasFields
            }
            unlockRow
        } header: {
            HStack {
                Text(l10n.t(.prefsCanvasSection))
                Spacer()
                Text(screenLabel).foregroundColor(Color.accentColor)
            }
        } footer: {
            Text(l10n.t(.prefsPerDisplayNote))
        }
    }

    // MARK: 画布

    private var canvasModePicker: some View {
        Picker(l10n.t(.canvasSize), selection: Binding(
            get: { profile.canvas.mode },
            set: { mode in
                profiles.update(for: targetID) { profile in
                    profile.canvas.mode = mode
                    // 切到自定义尺寸时，把超出当前屏幕的宽高收进屏幕范围
                    if mode == .custom, let screen = binder.target,
                       profile.canvas.width > screen.frame.width || profile.canvas.height > screen.frame.height {
                        profile.canvas.width = min(profile.canvas.width, screen.frame.width)
                        profile.canvas.height = min(profile.canvas.height, screen.frame.height)
                    }
                }
            }
        )) {
            Text(l10n.t(.canvasFullScreen)).tag(CanvasMode.fullScreen)
            Text(l10n.t(.canvasCustom)).tag(CanvasMode.custom)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(unlocked)
    }

    private var canvasFields: some View {
        Group {
            HStack(spacing: 12) {
                numberField(l10n.t(.canvasWidth), value: canvasBinding(\.width), range: CanvasConfig.widthRange, step: 20)
                numberField(l10n.t(.canvasHeight), value: canvasBinding(\.height), range: CanvasConfig.heightRange, step: 20)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(l10n.t(.canvasAnchor))
                    Text(l10n.t(.canvasAnchorHint))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 12)
                anchorGrid
            }
            HStack(spacing: 12) {
                numberField(l10n.t(.canvasOffsetX), value: canvasBinding(\.offsetX), range: CanvasConfig.offsetRange, step: 10)
                numberField(l10n.t(.canvasOffsetY), value: canvasBinding(\.offsetY), range: CanvasConfig.offsetRange, step: 10)
            }
            HStack {
                Text(l10n.t(.canvasCornerRadius))
                Slider(value: canvasBinding(\.cornerRadius), in: 0...48, step: 2)
                Text("\(Int(profile.canvas.cornerRadius)) px")
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                    .frame(width: 64, alignment: .trailing)
            }
        }
        .disabled(unlocked)
    }

    private var unlockRow: some View {
        HStack {
            if unlocked {
                Button(l10n.t(.lockWindow)) { onLock() }
            } else {
                Button(l10n.t(.unlockWindow)) { onUnlock() }
                    .disabled(binder.target == nil)
            }
            Spacer()
        }
    }

    // MARK: 壁纸图库

    /// 静态图库只列照片和图片；类型独立于动态壁纸，选择后画面始终静止。
    private var staticThemeCards: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
            ForEach([BackgroundTheme.solid] + BackgroundTheme.imageThemes, id: \.self) { theme in
                ThemeCard(title: theme.title(l10n), selected: profile.background == theme.rawValue) {
                    profiles.update(for: targetID) {
                        $0.wallpaperKind = .still
                        $0.background = theme.rawValue
                    }
                } content: {
                    cardArt(for: theme)
                }
            }
            ThemeCard(
                title: l10n.t(.themeCustomImage),
                selected: profile.background == BackgroundTheme.customImage.rawValue,
                dashed: profile.customImage == nil
            ) {
                ui.pickingCustomMedia = true
            } content: {
                if let customImageURL,
                   let image = BackdropImageStore.image(theme: BackgroundTheme.customImage.rawValue,
                                                        viewport: CGSize(width: 150, height: 62), scale: 2, regular: false,
                                                        fileURL: customImageURL) {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else {
                    mediaPlaceholder(symbol: "photo.badge.plus")
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// 动态图库是独立的程序化场景，不给静态照片叠加位移或缩放。
    private var dynamicThemeCards: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(DynamicWallpaper.allCases) { scene in
                    ThemeCard(
                        title: scene.title(l10n),
                        selected: !profile.usesVideoWallpaper && profile.dynamicWallpaper == scene
                    ) {
                        profiles.update(for: targetID) {
                            $0.wallpaperKind = .dynamic
                            $0.dynamicWallpaper = scene
                            $0.backgroundMotion = .subtle
                        }
                    } content: {
                        DynamicWallpaperPoster(scene: scene)
                    }
                }
            }
            Button {
                if profile.videoSource != nil {
                    profiles.update(for: targetID) {
                        $0.backgroundMotion = .video
                        $0.dynamicSlideshow.interval = .off
                    }
                } else {
                    ui.pickingCustomMedia = true
                }
            } label: {
                Label(l10n.t(.customVideoTitle), systemImage: "film")
            }
            .tint(profile.usesVideoWallpaper ? .accentColor : .secondary)
        }
        .padding(.vertical, 2)
    }

    private func mediaPlaceholder(symbol: String) -> some View {
        ZStack {
            BackdropView.solidBackground
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.white.opacity(0.85))
        }
    }

    private var customImageURL: URL? {
        BackdropImage.customImageURL(theme: BackgroundTheme.customImage.rawValue, source: profile.customImage)
    }

    @ViewBuilder
    private func cardArt(for theme: BackgroundTheme) -> some View {
        if theme == .solid {
            BackdropView.solidBackground
        } else if let image = BackdropImageStore.image(theme: theme.rawValue, viewport: CGSize(width: 150, height: 62), scale: 2, regular: false) {
            Image(decorative: image, scale: 1).resizable().scaledToFill()
        } else {
            BackdropView.solidBackground
        }
    }

    /// 暂停只冻结当前动态壁纸，不会切换到静态图库。
    private var frozenStatus: L10nKey? {
        if environment.lowPower { return .backgroundFrozenLowPower }
        if environment.reduceMotion { return .backgroundFrozenReduceMotion }
        if !environment.renderingAllowed { return .backgroundPausedHidden }
        if !profile.usesVideoWallpaper && engineStatus.shaderUnavailable { return .backgroundFrozenUnavailable }
        return nil
    }

    private var motionStatus: some View {
        HStack(spacing: 5) {
            Image(systemName: "circle.fill").font(.system(size: 7))
            Text(l10n.t(frozenStatus ?? .backgroundDynamicPlaying))
        }
        .font(.caption)
        .foregroundColor(frozenStatus == nil ? Color(red: 0.451, green: 0.894, blue: 0.725) : .orange)
    }

    @ViewBuilder
    private var motionControls: some View {
        if let frozenStatus {
            Label(l10n.t(frozenStatus), systemImage: "pause.circle")
                .font(.caption)
                .foregroundColor(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !profile.usesVideoWallpaper {
            HStack {
                Text(l10n.t(.motionSpeed))
                Slider(value: profileBinding(\.motionSpeed), in: 0.25...3.0, step: 0.05)
                Text(String(format: "%.2g×", profile.motionSpeed))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        }
        HStack {
            Text(l10n.t(.dimmingLabel))
            Slider(value: profileBinding(\.backgroundDimming), in: 0.5...1.6, step: 0.02)
            Text("\(Int((dimCenterOpacity * 100).rounded()))%")
                .monospacedDigit()
                .foregroundColor(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
    }

    /// 暗化遮罩在画面中心的透明度（与背景层同一个换算）
    private var dimCenterOpacity: Double {
        let canvasSize = profile.canvas.mode == .custom
            ? CGSize(width: profile.canvas.clamped().width, height: profile.canvas.clamped().height)
            : (binder.target?.frame.size ?? CGSize(width: 1920, height: 480))
        return BackdropView.dimCenterOpacity(
            regular: profile.resolveLayout(for: canvasSize) == .regular, dimming: profile.backgroundDimming
        )
    }

    @ViewBuilder
    private var customMediaRows: some View {
        if profile.wallpaperKind == .still, let image = profile.customImage {
            HStack {
                Image(systemName: "photo").foregroundColor(.secondary)
                Text(image.fileName).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Button(l10n.t(.clearCustomImage)) { clearCustomImage() }
            }
        }
        if profile.wallpaperKind == .dynamic {
            if let video = profile.videoSource {
                HStack {
                    Image(systemName: "film").foregroundColor(.secondary)
                    Text(video.fileName).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Button(l10n.t(.videoClear)) {
                        profiles.update(for: targetID) {
                            $0.videoSource = nil
                            $0.backgroundMotion = .subtle
                        }
                    }
                }
            }
            if profile.usesVideoWallpaper {
                Button(l10n.t(.videoChoose)) { ui.pickingCustomMedia = true }
                if let failure = engineStatus.videoFailure {
                    Label(l10n.f(.videoUnplayable, failure.reason), systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: 当前类型内的轮播

    private struct RotationChoice: Identifiable {
        let id: String
        let title: String
    }

    private var rotationChoices: [RotationChoice] {
        if profile.wallpaperKind == .dynamic {
            return DynamicWallpaper.allCases.map { RotationChoice(id: $0.rawValue, title: $0.title(l10n)) }
        }
        return BackgroundTheme.imageThemes.map { RotationChoice(id: $0.rawValue, title: $0.title(l10n)) }
    }

    @ViewBuilder
    private var slideshow: some View {
        if profile.usesVideoWallpaper {
            Section(l10n.t(.slideshowSection)) {
                Text(l10n.t(.videoLoopNote))
                Text(l10n.t(.videoHint))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Section {
                let config = profile.activeSlideshow
                Picker(l10n.t(.slideshowSection), selection: profileBinding(\.activeSlideshow.interval)) {
                    ForEach(SlideshowInterval.allCases) { Text($0.title(l10n)).tag($0) }
                }
                if config.interval == .custom {
                    HStack {
                        Text(l10n.t(.slideshowCustomSeconds))
                        Spacer()
                        TextField("", text: $ui.customDurationText, onEditingChanged: { editing in
                            ui.editingCustomDuration = editing
                            if !editing { commitCustomDuration() }
                        }, onCommit: commitCustomDuration)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 96)
                        .help("10–86400 s")
                        .onAppear { syncCustomDuration(profile.activeSlideshow.customSeconds) }
                        .onChange(of: profile.activeSlideshow.customSeconds) { _, value in
                            if !ui.editingCustomDuration { syncCustomDuration(value) }
                        }
                        .onChange(of: profile.wallpaperKind) { _, _ in
                            if ui.editingCustomDuration { commitCustomDuration() }
                            ui.editingCustomDuration = false
                            syncCustomDuration(profile.activeSlideshow.customSeconds)
                        }
                        Stepper("", value: profileBinding(\.activeSlideshow.customSeconds), in: 10...86400, step: 10)
                            .labelsHidden()
                    }
                }
                Picker(l10n.t(.slideshowOrder), selection: profileBinding(\.activeSlideshow.order)) {
                    ForEach(SlideshowOrder.allCases) { order in
                        Text(l10n.t(order == .sequential ? .slideshowSequential : .slideshowShuffle)).tag(order)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(config.interval == .off)
                if profile.wallpaperKind == .still {
                    HStack {
                        Text(l10n.t(.slideshowTransitionDuration))
                        Spacer()
                        Slider(value: profileBinding(\.slideshow.transitionSeconds),
                               in: SlideshowConfig.transitionSecondsRange, step: 0.1)
                            .frame(maxWidth: 220)
                        Text(l10n.f(.slideshowTransitionSecondsFormat, profile.slideshow.transitionSeconds))
                            .monospacedDigit()
                            .frame(width: 66, alignment: .trailing)
                        Stepper("", value: profileBinding(\.slideshow.transitionSeconds),
                                in: SlideshowConfig.transitionSecondsRange, step: 0.1)
                            .labelsHidden()
                    }
                    Text(l10n.t(.slideshowTransitionHint))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), alignment: .leading, spacing: 6) {
                    ForEach(rotationChoices) { choice in
                        Toggle(choice.title, isOn: Binding(
                            get: { config.themes.contains(choice.id) },
                            set: { on in
                                profiles.update(for: targetID) { profile in
                                    var slideshow = profile.activeSlideshow
                                    if on {
                                        if !slideshow.themes.contains(choice.id) { slideshow.themes.append(choice.id) }
                                    } else {
                                        slideshow.themes.removeAll { $0 == choice.id }
                                    }
                                    profile.activeSlideshow = slideshow
                                }
                            }
                        ))
                        .toggleStyle(.checkbox)
                    }
                }
                Text(l10n.t(.slideshowAllHint))
                    .font(.caption)
                    .foregroundColor(.secondary)
            } header: {
                Text(l10n.t(.slideshowSection))
            }
        }
    }

    /// 输入过程中不写配置；无效输入恢复当前值，越界输入在提交时收进合法范围。
    private func commitCustomDuration() {
        let kind = ui.customDurationKind ?? profile.wallpaperKind
        let config = kind == .still ? profile.slideshow : profile.dynamicSlideshow
        let value = DisplayProfile.clamp(
            Double(ui.customDurationText.trimmingCharacters(in: .whitespacesAndNewlines)),
            fallback: config.customSeconds,
            to: SlideshowConfig.customSecondsRange
        ).rounded()
        profiles.update(for: targetID) {
            if kind == .still { $0.slideshow.customSeconds = value }
            else { $0.dynamicSlideshow.customSeconds = value }
        }
        syncCustomDuration(value)
    }

    private func syncCustomDuration(_ value: Double) {
        ui.customDurationText = String(Int(value.rounded()))
        ui.customDurationKind = profile.wallpaperKind
    }

    // MARK: 自定义图片 / 视频

    private func handleCustomMedia(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        // 选中文件后立刻做一份安全范围书签；书签创建失败时这个文件在下次启动后将无法访问
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let reference = LocalFileReference.make(url: url) else {
            Log.warn("custom media bookmark creation failed: \(url.lastPathComponent)")
            return
        }
        let type = UTType(filenameExtension: url.pathExtension)
        let isVideo = type?.conforms(to: .movie) == true
        BackgroundEngineStatus.shared.clearVideoFailure()
        profiles.update(for: targetID) { profile in
            if isVideo {
                profile.wallpaperKind = .dynamic
                profile.videoSource = reference
                profile.backgroundMotion = .video
                profile.dynamicSlideshow.interval = .off
            } else {
                profile.wallpaperKind = .still
                profile.customImage = reference
                profile.background = BackgroundTheme.customImage.rawValue
            }
        }
        Log.info("custom background set kind=\(isVideo ? "video" : "image") file=\(reference.fileName)")
    }

    private func clearCustomImage() {
        profiles.update(for: targetID) { profile in
            profile.customImage = nil
            if profile.background == BackgroundTheme.customImage.rawValue {
                profile.background = BackgroundTheme.nebula.rawValue
            }
        }
    }

    // MARK: 绑定与通用控件

    private func profileBinding<T>(_ keyPath: WritableKeyPath<DisplayProfile, T>) -> Binding<T> {
        Binding(
            get: { profile[keyPath: keyPath] },
            set: { value in profiles.update(for: targetID) { $0[keyPath: keyPath] = value } }
        )
    }

    private func canvasBinding(_ keyPath: WritableKeyPath<CanvasConfig, Double>) -> Binding<Double> {
        Binding(
            get: { profile.canvas[keyPath: keyPath] },
            set: { value in
                profiles.update(for: targetID) { profile in
                    profile.canvas[keyPath: keyPath] = value
                    profile.canvas = profile.canvas.clamped()
                }
            }
        )
    }

    private func numberField(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .frame(width: 76, alignment: .leading)
            TextField("", value: value, format: .number.precision(.fractionLength(0)))
                .textFieldStyle(.roundedBorder)
                .frame(width: 96)
            Stepper("", value: value, in: range, step: step)
                .labelsHidden()
            Text(l10n.t(.pxUnit))
                .foregroundColor(.secondary)
        }
    }

    /// 九宫格停靠锚点
    private var anchorGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 6), count: 3), spacing: 6) {
            ForEach(CanvasAnchor.allCases) { anchor in
                let selected = anchor == profile.canvas.anchor
                Button {
                    profiles.update(for: targetID) { $0.canvas.anchor = anchor }
                } label: {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(selected ? Color.accentColor : Color.primary.opacity(0.10))
                        .frame(width: 26, height: 26)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.primary.opacity(0.14), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 主题卡片（设计板 05 的样式）：画面铺满、左下角压一行名称，选中时强调色描边；虚线卡片是「自定义图 / 视频」入口
private struct ThemeCard<Content: View>: View {
    let title: String
    let selected: Bool
    var dashed: Bool = false
    let action: () -> Void
    @ViewBuilder let content: Content

    init(title: String, selected: Bool, dashed: Bool = false, action: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.title = title
        self.selected = selected
        self.dashed = dashed
        self.action = action
        self.content = content()
    }

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .overlay(content)
                    .clipped()
                LinearGradient(
                    colors: [.black.opacity(0.75), .black.opacity(0)],
                    startPoint: .bottom,
                    endPoint: .top
                )
                .frame(height: 30)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.bottom, 5)
            }
            .frame(height: 62)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        selected ? Color.accentColor : Color.primary.opacity(0.12),
                        style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: dashed ? [5, 4] : [])
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
