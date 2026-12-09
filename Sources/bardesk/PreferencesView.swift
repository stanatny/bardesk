import AppKit
import SwiftUI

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

/// 解锁态下窗口拖动的状态持有者：记录手势起点的窗口原点，按位移平移窗口
@MainActor
final class WindowEditingController: ObservableObject {
    private var dragBase: NSPoint?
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
}

/// 偏好设置：组件与排版 / 画布与背景 / 通用，三个页面直接绑定 AppSettings 与 ProfileStoreModel，改动即时生效
struct PreferencesView: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var binder: DisplayBinder
    @StateObject private var state: PrefsState

    init(binder: DisplayBinder, metrics: MetricsService, initialTab: PrefsState.Tab, editing: WindowEditingController, onUnlock: @escaping () -> Void) {
        self.binder = binder
        _state = StateObject(wrappedValue: PrefsState(initialTab: initialTab))
        self.editing = editing
        self.onUnlock = onUnlock
    }

    private let editing: WindowEditingController
    private let onUnlock: () -> Void

    var body: some View {
        let table = L10nTable(lang: settings.resolvedLanguage)
        TabView(selection: $state.tab) {
            WidgetsTab(binder: binder, state: state, hasBattery: binder.hasBattery)
                .tabItem { Label(table.t(.tabWidgets), systemImage: "square.grid.3x3.square") }
                .tag(PrefsState.Tab.widgets)
            CanvasTab(binder: binder, settings: settings, onUnlock: onUnlock, onLock: { editing.onLock?() })
                .tabItem { Label(table.t(.tabCanvas), systemImage: "rectangle.inset.filled") }
                .tag(PrefsState.Tab.canvas)
            GeneralTab(binder: binder, settings: settings, state: state)
                .tabItem { Label(table.t(.tabGeneral), systemImage: "gearshape") }
                .tag(PrefsState.Tab.general)
        }
        .environment(\.l10n, table)
        .frame(minWidth: 640, idealWidth: 720, minHeight: 640, idealHeight: 800)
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
                        Text("\(screen.localizedName)  ·  \(Int(screen.frame.width))×\(Int(screen.frame.height))").tag(screen.displayID)
                    }
                }
                .labelsHidden()
            }

            Section {
                presetChips
                HStack {
                    Picker(l10n.t(.gridColumns), selection: Binding(
                        get: { profile.gridColumns },
                        set: { value in profiles.update(for: targetID) { $0.gridColumns = value; $0.preset = nil } }
                    )) {
                        Text(l10n.t(.autoValue)).tag(0)
                        ForEach(1...8, id: \.self) { Text("\($0)").tag($0) }
                    }
                    Picker(l10n.t(.gridRows), selection: Binding(
                        get: { profile.gridRows },
                        set: { value in profiles.update(for: targetID) { $0.gridRows = value; $0.preset = nil } }
                    )) {
                        Text(l10n.t(.autoValue)).tag(0)
                        ForEach(1...6, id: \.self) { Text("\($0)").tag($0) }
                    }
                }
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
                            onMoveUp: { move(from: index, to: index - 1, list: ordered) },
                            onMoveDown: { move(from: index, to: index + 1, list: ordered) }
                        )
                    }
                    // macOS 上 List 直接支持拖拽排序（onMove），无需编辑态；方向箭头是等价的无障碍入口
                    .onMove { source, destination in
                        move(source: source, destination: destination, list: ordered)
                    }
                    .deleteDisabled(true)
                }
                .listStyle(.inset)
                .frame(height: max(64, CGFloat(ordered.count) * 54 + 14))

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
            ForEach(LayoutPreset.allCases) { preset in
                let selected = profile.preset == preset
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

    /// 开关组件：开启时按默认顺序插回原位，并视为用户明确要求显示；关闭时停止对应数据源采样
    private func setEnabled(_ id: WidgetID, _ on: Bool) {
        profiles.update(for: targetID) { profile in
            var list = profile.enabledWidgets.isEmpty ? DisplayProfile.defaultWidgets(for: layout) : profile.enabledWidgets
            if on {
                if !list.contains(id) {
                    let canonical = DisplayProfile.defaultWidgets(for: .regular)
                    let rank = canonical.firstIndex(of: id) ?? canonical.count
                    if let insertAt = list.firstIndex(where: { (canonical.firstIndex(of: $0) ?? Int.max) > rank }) {
                        list.insert(id, at: insertAt)
                    } else {
                        list.append(id)
                    }
                }
                if id == .battery {
                    profile.forcedWidgets.insert(.battery)
                }
            } else if list.count > 1 {
                // 至少保留一个组件：空列表表示「使用默认组件」
                list.removeAll { $0 == id }
                profile.forcedWidgets.remove(id)
                profile.widgetSpans[id] = nil
            }
            profile.enabledWidgets = list
            profile.preset = nil
        }
    }

    /// 拖拽排序回调（List.onMove 的目标下标遵循「插入到该下标之前」的约定）
    private func move(source: IndexSet, destination: Int, list current: [WidgetID]) {
        var list = current
        list.move(fromOffsets: source, toOffset: destination)
        profiles.update(for: targetID) { profile in
            profile.enabledWidgets = list
            profile.preset = nil
        }
    }

    /// 方向箭头：与直接相邻的一项交换位置
    private func move(from index: Int, to other: Int, list current: [WidgetID]) {
        guard current.indices.contains(index), current.indices.contains(other) else { return }
        var list = current
        list.swapAt(index, other)
        profiles.update(for: targetID) { profile in
            profile.enabledWidgets = list
            profile.preset = nil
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
        }
        .opacity(enabled ? 1 : 0.55)
        .padding(.vertical, 2)
    }
}

// MARK: - 画布与背景

private struct CanvasTab: View {
    @ObservedObject var binder: DisplayBinder
    @ObservedObject var settings: AppSettings
    let onUnlock: () -> Void
    let onLock: () -> Void
    @ObservedObject private var profiles = ProfileStoreModel.shared

    @Environment(\.l10n) private var l10n

    private var targetID: CGDirectDisplayID { binder.target?.displayID ?? 0 }
    private var profile: DisplayProfile { profiles.profile(for: targetID) }
    private var unlocked: Bool { binder.unlockedDisplayID != nil }

    var body: some View {
        let screen = binder.target
        let screenLabel = screen.map { "\($0.localizedName) · \(Int($0.frame.width)) × \(Int($0.frame.height))" } ?? "—"
        Form {
            Section {
                Group {
                    Picker(l10n.t(.canvasSize), selection: Binding(
                        get: { profile.canvas.mode },
                        set: { mode in
                            profiles.update(for: targetID) { profile in
                                profile.canvas.mode = mode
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

                    if profile.canvas.mode == .custom {
                        HStack(spacing: 12) {
                            numberField(l10n.t(.canvasWidth), value: canvasBinding(\.width), range: CanvasConfig.widthRange, step: 20)
                            numberField(l10n.t(.canvasHeight), value: canvasBinding(\.height), range: CanvasConfig.heightRange, step: 20)
                        }
                        HStack(alignment: .top, spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(l10n.t(.canvasAnchor))
                                Text(screenLabel)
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
                }
                .disabled(unlocked)   // 解锁拖动期间以窗口实际位置为准，重新锁定后才可编辑数值

                Divider()

                HStack {
                    if unlocked {
                        Button(l10n.t(.lockWindow)) { onLock() }
                    } else {
                        Button(l10n.t(.unlockWindow)) { onUnlock() }
                            .disabled(screen == nil)
                    }
                    Spacer()
                }
                Text(l10n.t(.unlockHint))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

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

            Section(l10n.t(.menuBackground)) {
                Picker(l10n.t(.menuBackground), selection: Binding(
                    get: { profile.background },
                    set: { raw in
                        if let theme = BackgroundTheme(rawValue: raw) {
                            profiles.setBackground(theme, for: targetID)
                        }
                    }
                )) {
                    ForEach(BackgroundTheme.allCases) { Text($0.title(l10n)).tag($0.rawValue) }
                }
                .labelsHidden()
            }

            Section(l10n.t(.layoutLabel)) {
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
        }
        .formStyle(.grouped)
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

// MARK: - 通用

private struct GeneralTab: View {
    @ObservedObject var binder: DisplayBinder
    @ObservedObject var settings: AppSettings
    @ObservedObject var state: PrefsState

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
                Picker(l10n.t(.languageLabel), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title(l10n)).tag(language)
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
        }
        .formStyle(.grouped)
    }
}
