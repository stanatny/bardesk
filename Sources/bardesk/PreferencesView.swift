import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 偏好设置窗口的界面状态（CLT SDK 缺少 @State 宏插件，统一由 ObservableObject 持有）
@MainActor
final class PrefsState: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case general
        case widgets
        case canvas
        case away
        var id: String { rawValue }

        var titleKey: L10nKey {
            switch self {
            case .general: .tabGeneral
            case .widgets: .tabWidgets
            case .canvas: .tabCanvas
            case .away: .tabAway
            }
        }
    }

    // 仅挂载当前页，图库草稿和筛选条件随设置窗口保留。
    let canvas = CanvasTabState()
    let away = AwayTabState()
    @Published var tab: Tab
    @Published var hotkeyConflict = false
    @Published var showQuotaSettings = false
    var proposedQuotaSpan: Int?

    init(initialTab: Tab = .general) {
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
    /// 手势结束时保存位置，窗口仍保持解锁。
    var onEditEnded: (() -> Void)?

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
        defer { dragBase = nil }
        guard let dragBase, let window, window.frame.origin != dragBase else { return }
        onEditEnded?()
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
        defer { resizeBase = nil }
        guard let resizeBase, let window, window.frame != resizeBase else { return }
        onEditEnded?()
    }
}

/// 设置默认进入最左侧的通用页，布局菜单中的自定义入口直达组件布局。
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
        VStack(spacing: 0) {
            Picker(table.t(.prefsWindowTitle), selection: $state.tab) {
                ForEach(PrefsState.Tab.allCases) { tab in
                    Text(table.t(tab.titleKey)).tag(tab)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.large)
            .frame(maxWidth: table.lang == .en ? 570 : 432)
            .padding(.vertical, 14)

            Divider()

            switch state.tab {
            case .general:
                GeneralTab(binder: binder, settings: settings, state: state, onShowUpdate: onShowUpdate)
            case .widgets:
                WidgetsTab(binder: binder, state: state, hasBattery: binder.hasBattery)
            case .away:
                AwayPreferences(binder: binder, state: state.away)
            case .canvas:
                if binder.target == nil {
                    ContentUnavailableView(table.t(.screenUnavailable), systemImage: "display")
                } else {
                    CanvasBackgroundTab(
                        binder: binder,
                        ui: state.canvas,
                        onUnlock: onUnlock,
                        onLock: { editing.onLock?() }
                    )
                }
            }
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
    private var profile: DisplayProfile { profiles.profile(for: targetID).forDashboard(allDisplays: binder.allDisplays) }
    private var layout: LayoutMode {
        binder.target.map { profile.resolveLayout(for: $0) } ?? .compact
    }
    private var effective: [WidgetID] { profile.effectiveWidgets(layout: layout, hasBattery: hasBattery) }

    var body: some View {
        Form {
            Section(l10n.t(.targetScreen)) {
                Picker(l10n.t(.targetScreen), selection: Binding(
                    get: { binder.target?.displayID ?? 0 },
                    set: { id in
                        if let screen = binder.screens.first(where: { $0.displayID == id }) {
                            binder.selectForEditing(screen)
                        }
                    }
                )) {
                    if binder.target == nil {
                        Text(l10n.t(.screenUnavailable)).tag(CGDirectDisplayID(0))
                    }
                    ForEach(binder.screens, id: \.displayID) { screen in
                        Text(verbatim: "\(screen.displayName(l10n))  ·  \(Int(screen.frame.width)) × \(Int(screen.frame.height))").tag(screen.displayID)
                    }
                }
                .labelsHidden()
                if binder.allDisplays {
                    Text(l10n.t(.allDisplaysEditingHint)).font(.caption).foregroundStyle(.secondary)
                }
            }

            if binder.target != nil { widgetControls }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $state.showQuotaSettings, onDismiss: { state.proposedQuotaSpan = nil }) {
            if let screen = binder.target {
                QuotaSettings(binder: binder, screen: screen, profile: profile, proposedSpan: state.proposedQuotaSpan)
            }
        }
        .onChange(of: binder.target?.selectionIdentity) { _, _ in
            state.showQuotaSettings = false
        }
    }

    private func configureQuota(span: Int? = nil) {
        state.proposedQuotaSpan = span
        state.showQuotaSettings = true
    }

    private var widgetControls: some View {
        let enabledOrder = profile.orderedWidgets(layout: layout)
        let ordered = profile.editableWidgets(layout: layout)
        let grid = GridLayoutEngine.resolve(widgets: effective, layout: layout, columns: profile.gridColumns,
                                            rows: profile.gridRows, spans: profile.widgetSpans,
                                            canvas: binder.target.map { profile.canvasSize(of: $0) } ?? CGSize(width: 1920, height: 480))
        return Group {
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
                            span: profile.widgetSpans[id] ?? WidgetRegistry.descriptor(id).defaultSpan,
                            spanAvailable: grid.columns > 1,
                            canMoveUp: index.map { $0 > 0 } ?? false,
                            canMoveDown: index.map { $0 < enabledOrder.count - 1 } ?? false,
                            onConfigure: id == .aiQuota ? { configureQuota() } : nil,
                            onToggle: { enabled in
                                if id == .aiQuota && enabled { configureQuota() }
                                else { setEnabled(id, enabled) }
                            },
                            onSpan: { span in
                                if id == .aiQuota {
                                    configureQuota(span: span)
                                    return
                                }
                                profiles.update(for: targetID) {
                                    $0.useCustomLayout(layout: layout)
                                    $0.widgetSpans[id] = span == 2 ? 2 : 1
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
    let onConfigure: (() -> Void)?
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
        .aiQuota: Color(red: 0.525, green: 0.788, blue: 1.000),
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
            if let onConfigure {
                Button(l10n.lang == .zhHans ? "配置…" : "Configure…", action: onConfigure)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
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
                .onAppear { settings.refreshLaunchAtLogin() }
                if let message = settings.launchAtLoginMessage {
                    Text(message).font(.caption).foregroundColor(.orange)
                    Button(l10n.t(.launchAtLoginOpenSettings)) {
                        settings.openLoginItemSettings()
                    }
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
                        state.hotkeyConflict = !ok
                    }
                )) {
                    ForEach(Array(HotkeyService.presets.enumerated()), id: \.offset) { index, hotkey in
                        Text(hotkey.label).tag(index)
                    }
                }
                if state.hotkeyConflict {
                    Text(l10n.t(.hotkeyTaken)).foregroundColor(.red).font(.caption)
                }
                Text(l10n.t(.hotkeyHint))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            // 软件更新：自动检查可关；手动检查在这里和菜单栏都有入口，全程不发系统通知
            Section(l10n.t(.updateSection)) {
                Toggle(l10n.t(.autoCheckUpdates), isOn: $settings.autoCheckUpdates)
                AlphaUpdatesToggle(updater: updater, l10n: l10n)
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
        let when = l10n.lastCheckDate(updater.lastChecked)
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
    // 返回同一屏幕时保留浏览位置，切屏或外部切换壁纸类型时才重新同步。
    var displayID: CGDirectDisplayID?
    var appliedKind: WallpaperKind?
    /// 是否正在选择自定义背景文件（图片或视频由所选文件的类型决定）
    @Published var pickingCustomMedia = false
    @Published var gallery = WallpaperGallery(kind: .still, current: "")
    /// 数值输入先保存草稿，提交或失焦时才校验，避免输入首位数字时被最小值改写。
    @Published var customDurationText = "300"
    @Published var editingCustomDuration = false
    var customDurationKind: WallpaperKind?
}

/// 按屏调整画布尺寸与停靠锚点、动态主题背景、定时轮播和皮肤。
/// 目标屏与适配档按显示器独立记忆；解锁拖动期间画布数值以窗口实际位置为准，重新锁定后才可编辑。
private struct CanvasBackgroundTab: View {
    @ObservedObject var binder: DisplayBinder
    @ObservedObject var ui: CanvasTabState
    let onUnlock: () -> Void
    let onLock: () -> Void
    @ObservedObject private var profiles = ProfileStoreModel.shared
    @ObservedObject private var environment = MotionEnvironment.shared
    @ObservedObject private var engineStatus = BackgroundEngineStatus.shared

    @Environment(\.l10n) private var l10n

    private var targetID: CGDirectDisplayID { binder.target?.displayID ?? 0 }
    private var profile: DisplayProfile { profiles.profile(for: targetID).forDashboard(allDisplays: binder.allDisplays) }
    private var unlocked: Bool { binder.unlockedDisplayID != nil }

    var body: some View {
        Form {
            wallpaperSection
            if ui.gallery.kind == profile.wallpaperKind { slideshow }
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
            allowedContentTypes: ui.gallery.kind == .still ? [.image] : [.movie],
            allowsMultipleSelection: false
        ) { result in
            handleCustomMedia(result)
        }
    }

    private var wallpaperSection: some View {
        Section {
            Picker(l10n.t(.backgroundType), selection: Binding(
                get: { ui.gallery.kind },
                set: { kind in
                    if ui.editingCustomDuration { commitCustomDuration() }
                    ui.editingCustomDuration = false
                    browse(kind)
                }
            )) {
                Text(WallpaperKind.dynamic.title(l10n)).tag(WallpaperKind.dynamic)
                Text(WallpaperKind.still.title(l10n)).tag(WallpaperKind.still)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            .disabled(ui.gallery.draft != nil)

            WallpaperGalleryView(
                gallery: $ui.gallery, profile: profile, regular: regularCanvas, canvasSize: canvasSize,
                showCurrent: { browse(profile.wallpaperKind) },
                startRotation: {
                    profiles.update(for: targetID) { $0.toggleAutoSwitch(ui.gallery.kind) }
                },
                apply: {
                    let gallery = ui.gallery
                    profiles.update(for: targetID) { gallery.applyPreview(to: &$0) }
                    if gallery.pendingImage != nil { ui.gallery.reveal(BackgroundTheme.customImage.id) }
                },
                saveRotation: { ids in
                    profiles.update(for: targetID) { profile in
                        profile.saveRotation(ids, for: ui.gallery.kind)
                    }
                },
                importMedia: { ui.pickingCustomMedia = true },
                useVideo: {
                    profiles.update(for: targetID) { profile in
                        profile.wallpaperKind = .dynamic
                        profile.backgroundMotion = .video
                        profile.dynamicSlideshow.interval = .off
                    }
                }
            )
            .onChange(of: targetID, initial: true) { _, id in
                guard ui.displayID != id else { return }
                ui.displayID = id
                browse(profile.wallpaperKind)
            }
            .onChange(of: profile.wallpaperKind, initial: true) { _, kind in
                guard ui.appliedKind != kind else { return }
                ui.appliedKind = kind
                if ui.gallery.kind != kind { browse(kind) }
            }
            if ui.gallery.kind == .dynamic && profile.wallpaperKind == .dynamic { motionControls }
            if ui.gallery.draft == nil { customMediaRows }
        } header: {
            HStack {
                Text(l10n.t(.menuBackground))
                Spacer()
                if profile.wallpaperKind == .dynamic && ui.gallery.kind == .dynamic { motionStatus }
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
            if binder.allDisplays {
                Text(l10n.t(.allDisplaysCanvasHint)).foregroundStyle(.secondary)
            } else {
                canvasModePicker
                if profile.canvas.mode == .custom {
                    // 解锁拖动期间以窗口实际位置为准，重新锁定后才可编辑数值。
                    canvasFields
                }
                unlockRow
            }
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

    /// 切换图库只改变浏览状态。选定壁纸、使用本地媒体或启动轮播时才切换桌面。
    private func browse(_ kind: WallpaperKind) {
        let choice = kind == .dynamic ? profile.dynamicWallpaper.id : profile.background
        ui.gallery = WallpaperGallery(kind: kind, current: choice)
        if !ui.editingCustomDuration { syncCustomDuration(profile.activeSlideshow.customSeconds) }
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

    private var canvasSize: CGSize {
        binder.target.map { profile.canvasSize(of: $0) } ?? CGSize(width: 1920, height: 480)
    }

    private var regularCanvas: Bool {
        profile.resolveLayout(for: canvasSize) == .regular
    }

    private var dimCenterOpacity: Double {
        BackdropView.dimCenterOpacity(regular: regularCanvas, dimming: profile.backgroundDimming)
    }

    @ViewBuilder
    private var customMediaRows: some View {
        if ui.gallery.kind == .still, let image = profile.customImage {
            HStack {
                if BackdropImage.customImageURL(theme: BackgroundTheme.customImage.rawValue, source: image) != nil {
                    BackdropImage(theme: BackgroundTheme.customImage.rawValue, regular: false, customImage: image)
                        .frame(width: 50, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "photo").foregroundColor(.secondary)
                }
                Text(image.fileName).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Button(l10n.t(.galleryReplace)) { ui.pickingCustomMedia = true }
                Button(l10n.t(.clearCustomImage)) { clearCustomImage() }
            }
        }
        if ui.gallery.kind == .dynamic && profile.wallpaperKind == .dynamic {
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
                if let source = profile.videoSource, let failure = engineStatus.videoFailure(for: source) {
                    Label(l10n.f(.videoUnplayable, failure.reason), systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: 当前类型内的轮播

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
                Picker(l10n.t(.slideshowSection), selection: Binding(
                    get: { profile.activeSlideshow.interval },
                    set: { interval in
                        profiles.update(for: targetID) { profile in
                            profile.activeSlideshow.interval = interval
                            profile.alignWallpaperToRotation()
                        }
                    }
                )) {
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
        if ui.gallery.kind == .still {
            ui.gallery.previewImage(reference)
            return
        }
        guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true else { return }
        engineStatus.clearVideoFailure(for: reference)
        profiles.update(for: targetID) { profile in
            profile.wallpaperKind = .dynamic
            profile.videoSource = reference
            profile.backgroundMotion = .video
            profile.dynamicSlideshow.interval = .off
        }
        Log.info("custom background set kind=video file=\(reference.fileName)")
    }

    private func clearCustomImage() {
        if ui.gallery.preview == .still(.customImage) { ui.gallery.reveal(BackgroundTheme.nebula.id) }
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
