import AppKit
import SwiftUI

@MainActor
final class AwayTabState: ObservableObject {
    enum Sheet: String { case widgets, background }

    /// 弹出编辑器后编号或排列可能改变。把目标和当时的清单一起保存，不能按新编号写回。
    struct Edit: Identifiable {
        let id = UUID()
        let sheet: Sheet
        let displays: [DashboardDisplay]
        let index: Int
        var display: DashboardDisplay { displays[index] }
    }

    @Published var selection: DisplaySelectionIdentity?
    @Published var edit: Edit?
    let numbers = AwayDisplayNumbers()
}

struct AwayPreferences: View {
    @ObservedObject var binder: DisplayBinder
    @ObservedObject var state: AwayTabState
    @ObservedObject private var store = AwayStore.shared
    @ObservedObject private var actions = AwayActions.shared
    @Environment(\.l10n) private var table

    private var en: Bool { table.lang == .en }
    private var displays: [DashboardDisplay] { binder.awayDisplays }

    var body: some View {
        let screens = displays
        let index = screens.firstIndex { $0.identity == state.selection } ?? 0
        Form {
            if screens.indices.contains(index) {
                let selected = screens[index]
                let value = store.configuration(for: selected.identity)
                arrangement(screens, index: index, value: value)
                content(screens, index: index, value: value)
            } else {
                ContentUnavailableView(table.t(.screenUnavailable), systemImage: "display")
            }
            controls
        }
        .formStyle(.grouped)
        .disabled(actions.active)
        .sheet(item: $state.edit) { edit in
            editor(edit).environment(\.l10n, table)
        }
        .onChange(of: screens, initial: true) { _, current in
            state.numbers.hide()
            if state.edit?.displays != current { state.edit = nil }
            state.selection = state.selection?.resolve(in: current.map(\.identity)) ?? current.first?.identity
        }
        .onChange(of: actions.active) { _, active in
            if active {
                state.numbers.hide()
                state.edit = nil
            }
        }
        .onDisappear { state.numbers.hide() }
        .task { await openPreviewIfRequested() }
    }

    private func arrangement(_ screens: [DashboardDisplay], index: Int, value: AwayConfiguration) -> some View {
        Section {
            AwayDisplayMap(displays: screens, selection: screens[index].identity, configuration: {
                store.configuration(for: $0)
            }, select: { state.selection = $0 })
            .frame(height: screens.count > 1 ? 274 : 228)
            HStack {
                Text(en ? "Away background" : "离席背景")
                Spacer()
                AwayWallpaperThumbnail(profile: value.profile)
                    .frame(width: 44, height: 24)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                Text(backgroundTitle(value.profile))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Button(en ? "Change…" : "更换…") {
                    state.edit = .init(sheet: .background, displays: screens, index: index)
                }
            }
        } header: {
            HStack {
                Text(en ? "Display arrangement" : "屏幕排列").font(.headline)
                Text(en ? "As arranged in macOS" : "与系统设置一致").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(en ? "Identify" : "识别屏幕") { state.numbers.identify(screens) }
                Button(en ? "Preview…" : "预览…") {
                    state.numbers.hide()
                    actions.preview()
                }
            }
            .controlSize(.small)
        } footer: {
            note(en ? "Away Mode covers all displays. Select a display to edit it, or click Identify to see its number."
                 : "离席时遮挡所有屏幕。点选缩略图编辑内容，点「识别屏幕」在各屏上查看编号。")
        }
    }

    private func backgroundTitle(_ profile: DisplayProfile) -> String {
        if profile.isAutoSwitching(profile.wallpaperKind) {
            let config = profile.activeSlideshow
            let interval = config.interval == .custom
                ? (en ? "Every \(Int(config.customSeconds))s" : "每 \(Int(config.customSeconds)) 秒")
                : config.interval.title(table)
            return [profile.wallpaperKind.title(table), table.t(.menuAutoSwitch), interval].joined(separator: " · ")
        }
        if profile.usesVideoWallpaper { return profile.videoSource?.fileName ?? table.t(.customVideoTitle) }
        if profile.wallpaperKind == .dynamic { return profile.dynamicWallpaper.title(table) }
        let theme = BackgroundTheme(rawValue: profile.background) ?? .solid
        if theme == .customImage, let name = profile.customImage?.fileName { return name }
        return theme.title(table)
    }

    private func displayTitle(_ display: DashboardDisplay, number: Int) -> String {
        let size = display.frame.size
        let kind: String
        if size.width >= size.height * 3 {
            kind = en ? "Ultrawide" : "条屏"
        } else if size.width < size.height {
            kind = en ? "Portrait" : "竖屏"
        } else {
            kind = en ? "Landscape" : "横屏"
        }
        return (en ? "Display " : "显示器 ") + String(number) + " · " + kind
    }

    private func content(_ screens: [DashboardDisplay], index: Int, value: AwayConfiguration) -> some View {
        let id = screens[index].identity
        return Section(en ? "Selected display" : "此屏内容") {
            HStack {
                Image(systemName: "display")
                Picker(en ? "Display" : "显示器", selection: Binding(
                    get: { id }, set: { state.selection = $0 }
                )) {
                    ForEach(Array(screens.enumerated()), id: \.element.identity) { offset, display in
                        Text(displayTitle(display, number: offset + 1)).tag(display.identity)
                    }
                }
                .labelsHidden()
                .fixedSize()
                Spacer()
                Picker(en ? "Content" : "显示内容", selection: Binding(
                    get: { value.mode },
                    set: { mode in
                        guard !actions.active else { return }
                        if mode == .widgets && value.profile.enabledWidgets.isEmpty {
                            state.edit = .init(sheet: .widgets, displays: screens, index: index)
                        } else {
                            var next = store.configuration(for: id)
                            next.mode = mode
                            store.save(next, for: id)
                        }
                    }
                )) {
                    Text(en ? "Background only" : "仅背景").tag(AwayMode.background)
                    Text(en ? "Clock" : "时钟").tag(AwayMode.clock)
                    Text(en ? "Widgets" : "自选组件").tag(AwayMode.widgets)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: en ? 320 : 298)
            }
            switch value.mode {
            case .clock:
                HStack {
                    Text(en ? "Clock options" : "时钟选项")
                    Spacer()
                    Toggle(en ? "Show date" : "显示日期", isOn: option(\.showDate, for: id))
                    Toggle(en ? "Show seconds" : "显示秒数", isOn: option(\.showSeconds, for: id)).padding(.leading, 10)
                }
                .toggleStyle(.checkbox)
                .frame(minHeight: 25)
            case .widgets:
                HStack {
                    Text(en ? "Order" : "显示顺序")
                    Spacer()
                    Text(value.profile.enabledWidgets.map { table.t(WidgetRegistry.descriptor($0).title) }
                        .joined(separator: " · "))
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                    Button(en ? "Choose widgets…" : "选择组件…") {
                        state.edit = .init(sheet: .widgets, displays: screens, index: index)
                    }
                    .fixedSize()
                }
            case .background:
                EmptyView()
            }
        }
    }

    private func option(_ path: WritableKeyPath<AwayConfiguration, Bool>, for id: DisplaySelectionIdentity) -> Binding<Bool> {
        Binding(get: { store.configuration(for: id)[keyPath: path] }, set: { enabled in
            guard !actions.active else { return }
            var next = store.configuration(for: id)
            next[keyPath: path] = enabled
            store.save(next, for: id)
        })
    }

    private var controls: some View {
        let status = actions.gate.status
        return Section {
            Picker(en ? "Away shortcut" : "离席快捷键", selection: $actions.shortcutIndex) {
                ForEach(actions.shortcuts.indices, id: \.self) { index in
                    Text(actions.shortcuts[index]).tag(index)
                }
            }
            if actions.shortcutFailed {
                Text(table.t(.hotkeyTaken)).font(.callout).foregroundStyle(.red)
            }
            HStack {
                Text(en ? "Return to desktop" : "回桌方式")
                Spacer()
                Picker(en ? "Return to desktop" : "回桌方式", selection: Binding(
                    get: { actions.gate.isEnabled }, set: { actions.setVerified($0) }
                )) {
                    Text(table.t(.returnDirectly)).tag(false)
                    Text(table.t(.verifyReturn)).tag(true).disabled(status != .configured)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
        } header: {
            Text(en ? "Entering and leaving" : "进入与返回")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if status != .configured {
                    note(table.t(status == .notSet ? .verifyReturnNeedsPassword : .verifyReturnUnavailable))
                }
                if actions.gate.isEnabled {
                    note(en ? "Use your Mac login password or another available system authentication method."
                         : "回桌时由 macOS 验证，可使用 Mac 登录密码等系统验证方式。")
                } else {
                    note(en ? "Return directly without a password." : "直接回桌无需输入密码。")
                }
                note(en ? "Returning restores your previous view. Away Mode does not lock your Mac."
                     : "回桌后恢复之前的显示状态。离席模式不能代替 macOS 锁屏。")
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func editor(_ edit: AwayTabState.Edit) -> some View {
        let id = edit.display.identity
        let value = store.configuration(for: id)
        let size = edit.display.frame.size
        switch edit.sheet {
        case .widgets:
            AwayWidgetSheet(configuration: value, number: edit.index + 1, size: size) { result in
                guard !actions.active, state.edit?.id == edit.id, displays == edit.displays else { return }
                store.save(result, for: id)
            }
        case .background:
            AwayBackgroundSheet(configuration: value, number: edit.index + 1, size: size, displays: edit.displays) { profile, all in
                guard !actions.active, state.edit?.id == edit.id, displays == edit.displays else { return }
                store.applyBackground(profile, to: all ? nil : id)
            }
        }
    }

    /// 仅供隔离环境自截设置页，不写入离席配置。
    private func openPreviewIfRequested() async {
        let env = ProcessInfo.processInfo.environment
        guard LaunchOverrides.current.previewData, LaunchOverrides.current.screen != nil,
              env["BARDESK_DEFAULTS_SUITE"]?.isEmpty == false, env["BARDESK_PREFS_CAPTURE"] != nil,
              env["BARDESK_PREFS_TAB"] == "away", !actions.active else { return }
        let number = env["BARDESK_AWAY_DISPLAY"].flatMap(Int.init) ?? 1
        guard number > 0, number <= displays.count else { return }
        state.selection = displays[number - 1].identity
        guard let sheet = env["BARDESK_AWAY_SHEET"].flatMap(AwayTabState.Sheet.init(rawValue:)) else { return }
        state.edit = .init(sheet: sheet, displays: displays, index: number - 1)
    }
}
