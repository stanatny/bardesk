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

/// 偏好设置：组件与排版 / 屏幕尺寸 · 动态背景 · 语言 / 通用，三个页面直接绑定 AppSettings 与 ProfileStoreModel，改动即时生效
struct PreferencesView: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var binder: DisplayBinder
    @StateObject private var state: PrefsState

    init(binder: DisplayBinder, metrics: MetricsService, initialTab: PrefsState.Tab, editing: WindowEditingController,
         onUnlock: @escaping () -> Void, onNextBackground: @escaping () -> Void = {}, onShowUpdate: @escaping () -> Void = {}) {
        self.binder = binder
        _state = StateObject(wrappedValue: PrefsState(initialTab: initialTab))
        self.editing = editing
        self.onUnlock = onUnlock
        self.onNextBackground = onNextBackground
        self.onShowUpdate = onShowUpdate
    }

    private let editing: WindowEditingController
    private let onUnlock: () -> Void
    private let onNextBackground: () -> Void
    private let onShowUpdate: () -> Void

    var body: some View {
        let table = L10nTable(lang: settings.resolvedLanguage)
        TabView(selection: $state.tab) {
            WidgetsTab(binder: binder, state: state, hasBattery: binder.hasBattery)
                .tabItem { Label(table.t(.tabWidgets), systemImage: "square.grid.3x3.square") }
                .tag(PrefsState.Tab.widgets)
            CanvasBackgroundTab(
                binder: binder,
                settings: settings,
                onUnlock: onUnlock,
                onLock: { editing.onLock?() },
                onNextBackground: onNextBackground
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
        let ordered = profile.orderedWidgets(layout: layout)
        let grid = GridLayoutEngine.resolve(widgets: effective, layout: layout, columns: profile.gridColumns,
                                            rows: profile.gridRows, spans: profile.widgetSpans,
                                            canvas: binder.target?.frame.size ?? CGSize(width: 1920, height: 480))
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
            } header: {
                Text(l10n.t(.layoutPresets))
            }

            Section {
                List {
                    ForEach(Array(ordered.enumerated()), id: \.element) { index, id in
                        WidgetRow(
                            id: id,
                            enabled: effective.contains(id),
                            span: profile.widgetSpans[id] ?? 1,
                            spanAvailable: grid.columns > 1,
                            canMoveUp: index > 0,
                            canMoveDown: index < ordered.count - 1,
                            onToggle: { setEnabled(id, $0) },
                            onSpan: { span in profiles.update(for: targetID) { $0.widgetSpans[id] = span == 2 ? 2 : nil; $0.preset = nil } },
                            onMoveUp: { profiles.update(for: targetID) { $0.swapWidgets(index, index - 1, layout: layout) } },
                            onMoveDown: { profiles.update(for: targetID) { $0.swapWidgets(index, index + 1, layout: layout) } },
                            badge: rowBadge(id, enabled: effective.contains(id))
                        )
                    }
                    // macOS 上 List 直接支持拖拽排序（onMove），无需编辑态；方向箭头是等价的无障碍入口
                    .onMove { source, destination in
                        profiles.update(for: targetID) { $0.moveWidgets(from: source, to: destination, layout: layout) }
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
                            profiles.update(for: targetID) { $0.forcedWidgets.insert(.battery) }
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
            // 未手动改动过（preset 为 nil）时，高亮与当前默认组件一致的那套预设
            let effectivePreset = profile.preset ?? (layout == .regular ? LayoutPreset.wide4x2 : .classic5)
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
            Spacer(minLength: 0)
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

    /// 组件行标题旁的小标签（设计板 05 左下）：合并、未启用。不标「新增」——单硕确认页面上只保留版本号
    private func rowBadge(_ id: WidgetID, enabled: Bool) -> String? {
        if id == .battery, !enabled, hasBattery == false, !profile.forcedWidgets.contains(.battery) {
            return l10n.t(.badgeBatteryOff)
        }
        if id == .thermalPower { return l10n.t(.badgeMerged) }
        return nil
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
    /// 标题旁的小标签（合并 / 未启用）
    var badge: String? = nil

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
                HStack(spacing: 6) {
                    Text(l10n.t(descriptor.title))
                        .font(.system(size: 13, weight: .semibold))
                    if let badge {
                        Text(badge)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color.primary.opacity(0.08))
                            )
                    }
                }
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

// MARK: - 屏幕尺寸 · 动态背景 · 语言

/// 「屏幕尺寸 · 动态背景 · 语言」页的纯界面状态
@MainActor
final class CanvasTabState: ObservableObject {
    /// 是否正在选择自定义背景文件（图片或视频由所选文件的类型决定）
    @Published var pickingCustomMedia = false
}

/// 按设计板 05 的中下窗口排布：画布尺寸与停靠锚点 → 动态主题背景 → 定时轮播 → 皮肤与布局 → 界面语言与动态节能护栏。
/// 目标屏与适配档按显示器独立记忆；解锁拖动期间画布数值以窗口实际位置为准，重新锁定后才可编辑。
private struct CanvasBackgroundTab: View {
    @ObservedObject var binder: DisplayBinder
    @ObservedObject var settings: AppSettings
    let onUnlock: () -> Void
    let onLock: () -> Void
    let onNextBackground: () -> Void
    @ObservedObject private var profiles = ProfileStoreModel.shared
    @ObservedObject private var environment = MotionEnvironment.shared
    @ObservedObject private var engineStatus = BackgroundEngineStatus.shared
    @StateObject private var ui = CanvasTabState()

    @Environment(\.l10n) private var l10n

    private var targetID: CGDirectDisplayID { binder.target?.displayID ?? 0 }
    private var profile: DisplayProfile { profiles.profile(for: targetID) }
    private var unlocked: Bool { binder.unlockedDisplayID != nil }

    var body: some View {
        let screen = binder.target
        let screenLabel = screen.map { "\($0.displayName(l10n)) · \(Int($0.frame.width)) × \(Int($0.frame.height))" } ?? "—"
        Form {
            Section {
                canvasModePicker
                gridPickers
                if profile.canvas.mode == .custom {
                    // 解锁拖动期间以窗口实际位置为准，重新锁定后才可编辑数值
                    canvasFields
                }
                unlockRow
            } header: {
                // 设计板：分组标题的右侧用强调色写当前屏
                HStack {
                    Text(l10n.t(.prefsCanvasSection))
                    Spacer()
                    Text(screenLabel).foregroundColor(Color.accentColor)
                }
            } footer: {
                // 设计板把这句话写在窗口标题栏右侧；这里作为第一组的脚注
                Text(l10n.t(.prefsPerDisplayNote))
            }

            Section {
                themeCards
                motionControls
                customMediaRows
            } header: {
                HStack {
                    Text(l10n.t(.motionThemeSection))
                    Spacer()
                    motionStatus
                }
            }

            slideshow

            Section(l10n.t(.menuSkin)) {
                Picker(l10n.t(.menuSkin), selection: Binding(
                    get: { profile.skin },
                    set: { profiles.setSkin($0, for: targetID) }
                )) {
                    ForEach(Skin.allCases) { Text($0.title(l10n)).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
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
                // 设计板底部并排的两张说明卡
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(l10n.t(.languageLabel))
                            .font(.callout.weight(.semibold))
                        Picker(l10n.t(.languageLabel), selection: $settings.language) {
                            ForEach(AppLanguage.allCases) { language in
                                Text(language.title(l10n)).tag(language)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(l10n.t(.guardSection))
                                .font(.callout.weight(.semibold))
                            Spacer(minLength: 8)
                            Text("CPU ≤ 1.0%")
                                .font(.callout.weight(.semibold))
                                .monospacedDigit()
                                .foregroundColor(Color(red: 0.451, green: 0.894, blue: 0.725))
                        }
                        Text(l10n.t(.guardBody))
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 2)
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $ui.pickingCustomMedia, allowedContentTypes: [.image, .movie], allowsMultipleSelection: false) { result in
            handleCustomMedia(result)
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

    /// 网格排布：列 × 行，各自可留「自动」
    private var gridPickers: some View {
        HStack(spacing: 8) {
            Text(l10n.t(.gridLayoutLabel))
            Spacer()
            Picker(l10n.t(.gridColumns), selection: Binding(
                get: { profile.gridColumns },
                set: { value in profiles.update(for: targetID) { $0.gridColumns = value; $0.preset = nil } }
            )) {
                Text(l10n.t(.autoValue)).tag(0)
                ForEach(1...8, id: \.self) { Text("\($0)").tag($0) }
            }
            .labelsHidden()
            .frame(width: 92)
            Text("×").foregroundColor(.secondary)
            Picker(l10n.t(.gridRows), selection: Binding(
                get: { profile.gridRows },
                set: { value in profiles.update(for: targetID) { $0.gridRows = value; $0.preset = nil } }
            )) {
                Text(l10n.t(.autoValue)).tag(0)
                ForEach(1...6, id: \.self) { Text("\($0)").tag($0) }
            }
            .labelsHidden()
            .frame(width: 92)
        }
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

    // MARK: 动态主题背景

    /// 主题卡片：素色、12 套内置主题，最后一张是「自定义图 / 视频」
    private var themeCards: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
            ForEach([BackgroundTheme.solid] + BackgroundTheme.imageThemes, id: \.self) { theme in
                ThemeCard(title: theme.title(l10n), selected: profile.background == theme.rawValue, dashed: false) {
                    profiles.setBackground(theme, for: targetID)
                } content: {
                    cardArt(for: theme)
                }
            }
            ThemeCard(
                title: customMediaTitle,
                selected: profile.background == BackgroundTheme.customImage.rawValue
                    || (profile.backgroundMotion == .video && profile.videoSource != nil),
                dashed: profile.customImage == nil && profile.videoSource == nil
            ) {
                // 一个入口选图片或视频：由所选文件的类型决定是自定义图片背景还是视频背景
                ui.pickingCustomMedia = true
            } content: {
                if let customImageURL,
                   let image = BackdropImageStore.image(theme: BackgroundTheme.customImage.rawValue,
                                                        viewport: CGSize(width: 150, height: 62), scale: 2, regular: false,
                                                        fileURL: customImageURL) {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else {
                    ZStack {
                        BackdropView.solidBackground
                        Image(systemName: profile.videoSource == nil ? "plus" : "film")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white.opacity(0.85))
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var customMediaTitle: String {
        if profile.customImage != nil { return l10n.t(.themeCustomImage) }
        if profile.videoSource != nil { return l10n.t(.customVideoTitle) }
        return l10n.t(.customMediaCard)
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

    /// 分组标题右侧的状态：实际生效的档位；被环境临时改变时换成提示色
    private var motionStatus: some View {
        let effective = effectiveMotion
        let demoted = effective != profile.backgroundMotion
        return HStack(spacing: 5) {
            Image(systemName: "circle.fill")
                .font(.system(size: 7))
            Text(l10n.f(.motionStatusFormat, effective.title(l10n)))
        }
        .font(.caption)
        .foregroundColor(demoted ? Color.orange : Color(red: 0.451, green: 0.894, blue: 0.725))
    }

    @ViewBuilder
    private var motionControls: some View {
        Picker(l10n.t(.motionSection), selection: profileBinding(\.backgroundMotion)) {
            ForEach(BackgroundMotion.allCases) { Text($0.title(l10n)).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()

        if let hint = demotionHint {
            Label(hint, systemImage: "info.circle")
                .font(.caption)
                .foregroundColor(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }

        // 设计板：动态流速与渲染档（右端标出当前档位的渲染方式）
        HStack {
            Text(l10n.t(.motionSpeed))
            if profile.backgroundMotion != .still {
                Slider(value: profileBinding(\.motionSpeed), in: 0.25...3.0, step: 0.05)
            }
            Text(motionLevelNote)
                .monospacedDigit()
                .foregroundColor(Color(red: 0.451, green: 0.894, blue: 0.725))
                .frame(width: 108, alignment: .trailing)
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

    /// 当前档位的渲染方式标注
    private var motionLevelNote: String {
        switch effectiveMotion {
        case .still: return l10n.t(.motionLevelStill)
        case .subtle: return l10n.t(.motionLevelSubtle)
        case .shader: return l10n.t(.motionLevelShader)
        case .video: return l10n.t(.videoLoopNote)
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
        if let image = profile.customImage {
            HStack {
                Image(systemName: "photo")
                    .foregroundColor(.secondary)
                Text(image.fileName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Button(l10n.t(.clearCustomImage)) { clearCustomImage() }
            }
        }
        if profile.backgroundMotion == .video {
            if let video = profile.videoSource {
                HStack {
                    Image(systemName: "film")
                        .foregroundColor(.secondary)
                    Text(video.fileName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    Button(l10n.t(.videoClear)) {
                        profiles.update(for: targetID) { $0.videoSource = nil }
                    }
                }
            } else {
                Text(l10n.t(.videoNone))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Button(l10n.t(.videoChoose)) { ui.pickingCustomMedia = true }
            Text(l10n.t(.videoHint))
                .font(.caption)
                .foregroundColor(.secondary)
            if let failure = engineStatus.videoFailure {
                Label(l10n.f(.videoUnplayable, failure.reason), systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: 轮播

    private var slideshow: some View {
        Section {
            let picked = profile.slideshow.themes
            Picker(l10n.t(.slideshowSection), selection: profileBinding(\.slideshow.interval)) {
                ForEach(SlideshowInterval.allCases) { Text($0.title(l10n)).tag($0) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), alignment: .leading, spacing: 6) {
                ForEach(BackgroundTheme.imageThemes) { theme in
                    Toggle(
                        theme.title(l10n),
                        isOn: Binding(
                            get: { picked.contains(theme.rawValue) },
                            set: { on in
                                profiles.update(for: targetID) { profile in
                                    if on {
                                        if !profile.slideshow.themes.contains(theme.rawValue) {
                                            profile.slideshow.themes.append(theme.rawValue)
                                        }
                                    } else {
                                        profile.slideshow.themes.removeAll { $0 == theme.rawValue }
                                    }
                                }
                            }
                        )
                    )
                    .toggleStyle(.checkbox)
                }
            }
            Text(l10n.t(.slideshowAllHint))
                .font(.caption)
                .foregroundColor(.secondary)
            Button(l10n.t(.menuNextBackground)) { onNextBackground() }
                .disabled(binder.target == nil)
        } header: {
            Text(l10n.t(.slideshowSection))
        }
    }

    // MARK: 动效档位

    /// 实际生效的档位：先按着色器可用性修正，再套环境降级
    private var effectiveMotion: BackgroundMotion {
        var requested = profile.backgroundMotion
        if requested == .shader && engineStatus.shaderUnavailable { requested = .subtle }
        return BackgroundPolicy.effectiveMotion(
            requested: requested, lowPower: environment.lowPower, reduceMotion: environment.reduceMotion
        )
    }

    /// 所选档位被临时改变时，说明原因
    private var demotionHint: String? {
        let requested = profile.backgroundMotion
        if requested == .shader && engineStatus.shaderUnavailable {
            return l10n.f(.demotedNoShader, BackgroundMotion.subtle.title(l10n))
        }
        let effective = effectiveMotion
        guard effective != requested else { return nil }
        if environment.reduceMotion && requested != .video {
            return l10n.f(.demotedReduceMotion, effective.title(l10n))
        }
        return l10n.f(.demotedLowPower, effective.title(l10n))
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
                profile.videoSource = reference
                profile.backgroundMotion = .video
            } else {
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
