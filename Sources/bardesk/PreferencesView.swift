import SwiftUI
import Combine

/// 偏好状态模型（使用 ObservableObject 而非 @State：Command Line Tools 的 SDK 缺少 SwiftUI 宏插件）
@MainActor
final class PrefsModel: ObservableObject {
    @Published var pinned: Bool { didSet { NotificationCenter.default.post(name: .bardeskPinnedChanged, object: pinned) } }
    @Published var launchAtLogin = false
    @Published var refreshInterval: Double = 1.0 { didSet { NotificationCenter.default.post(name: .bardeskRefreshChanged, object: refreshInterval) } }
    @Published var profile: DisplayProfile { didSet { save() } }
    @Published var hotkeyIndex = 0 { didSet { registerHotkey() } }
    @Published var hotkeyError: String?

    let binder: DisplayBinder
    private let store = DisplayProfileStore.shared

    init(binder: DisplayBinder, pinned: Bool) {
        self.binder = binder
        self.pinned = pinned
        self.profile = store.profile(for: binder.target?.displayID ?? 0)
    }

    func save() {
        if let id = binder.target?.displayID { store.save(profile, for: id) }
        NotificationCenter.default.post(name: .bardeskProfileChanged, object: nil)
    }

    func resetProfile() { profile = DisplayProfile() }

    func registerHotkey() {
        let ok = HotkeyService.shared.register(HotkeyService.presets[hotkeyIndex])
        hotkeyError = ok ? nil : "快捷键被其他应用占用，请换一个"
    }
}

/// 偏好设置：通用 / 屏幕 / 快捷键（本期保持简单）
struct PreferencesView: View {
    @StateObject private var model: PrefsModel
    @ObservedObject private var binder: DisplayBinder

    init(binder: DisplayBinder, pinned: Bool) {
        self.binder = binder
        _model = StateObject(wrappedValue: PrefsModel(binder: binder, pinned: pinned))
    }

    var body: some View {
        Form {
            Section("通用") {
                Toggle("保持置顶（盖住其他应用）", isOn: $model.pinned)
                Toggle("开机启动", isOn: $model.launchAtLogin)
                Picker("刷新间隔", selection: $model.refreshInterval) {
                    Text("1 秒").tag(1.0); Text("2 秒").tag(2.0); Text("5 秒").tag(5.0)
                }
            }
            Section("屏幕") {
                Picker("目标屏幕", selection: Binding(
                    get: { binder.target?.displayID ?? 0 },
                    set: { id in if let s = binder.screens.first(where: { $0.displayID == id }) { binder.bind(to: s) } })) {
                    ForEach(binder.screens, id: \.displayID) { s in
                        Text("\(s.localizedName)  ·  \(Int(s.frame.width))×\(Int(s.frame.height))").tag(s.displayID)
                    }
                }
                Picker("皮肤", selection: $model.profile.skin) {
                    ForEach(Skin.allCases) { Text($0.title).tag($0) }
                }
                Picker("背景", selection: $model.profile.background) {
                    ForEach(BackgroundTheme.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker("布局", selection: $model.profile.layout) {
                    ForEach(LayoutMode.allCases) { Text($0.title).tag($0) }
                }
                Picker("缩放", selection: $model.profile.scale) {
                    Text("自动").tag(1.0); Text("75%").tag(0.75); Text("125%").tag(1.25); Text("150%").tag(1.5); Text("200%").tag(2.0)
                }
                Button("恢复自动") { model.resetProfile() }
            }
            Section("快捷键") {
                Picker("回桌键（显示 / 隐藏）", selection: $model.hotkeyIndex) {
                    ForEach(Array(HotkeyService.presets.enumerated()), id: \.offset) { i, k in Text(k.label).tag(i) }
                }
                if let error = model.hotkeyError { Text(error).foregroundColor(.red).font(.caption) }
                Text("窗口内 ⌘ , 打开本面板；菜单栏图标可随时访问。").font(.caption).foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 480)
    }
}

extension Notification.Name {
    static let bardeskPinnedChanged = Notification.Name("bardesk.pinnedChanged")
    static let bardeskRefreshChanged = Notification.Name("bardesk.refreshChanged")
    static let bardeskProfileChanged = Notification.Name("bardesk.profileChanged")
}
