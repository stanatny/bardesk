import SwiftUI

/// 快捷键错误状态持有者（Command Line Tools SDK 缺少 @State 宏插件）
@MainActor
final class PrefsHotkeyFeedback: ObservableObject {
    @Published var error: String?
}

/// 偏好设置：通用 / 屏幕 / 快捷键，直接绑定 AppSettings 与 ProfileStoreModel 实现与菜单栏即时同步
struct PreferencesView: View {
    @ObservedObject var binder: DisplayBinder
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var profiles = ProfileStoreModel.shared
    @StateObject private var hotkeyFeedback = PrefsHotkeyFeedback()

    private var targetID: CGDirectDisplayID { binder.target?.displayID ?? 0 }
    private var currentProfile: DisplayProfile {
        let _ = profiles.revision
        return profiles.profile(for: targetID)
    }

    var body: some View {
        Form {
            Section("通用") {
                Toggle("保持置顶（盖住菜单栏与其他应用）", isOn: $settings.pinned)
                Toggle("开机启动", isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { settings.setLaunchAtLogin($0) }
                ))
                if let msg = settings.launchAtLoginMessage {
                    Text(msg).font(.caption).foregroundColor(.orange)
                }
                Picker("刷新间隔", selection: $settings.refreshInterval) {
                    Text("1 秒").tag(1.0)
                    Text("2 秒").tag(2.0)
                    Text("5 秒").tag(5.0)
                }
                Picker("网络格显示", selection: $settings.networkDisplay) {
                    ForEach(NetworkDisplayPreference.allCases) { pref in
                        Text(pref.title).tag(pref)
                    }
                }
            }

            Section("屏幕（按屏独立保存）") {
                Picker("目标屏幕", selection: Binding(
                    get: { binder.target?.displayID ?? 0 },
                    set: { id in
                        if let s = binder.screens.first(where: { $0.displayID == id }) {
                            binder.bind(to: s)
                        }
                    }
                )) {
                    ForEach(binder.screens, id: \.displayID) { s in
                        Text("\(s.localizedName)  ·  \(Int(s.frame.width))×\(Int(s.frame.height))").tag(s.displayID)
                    }
                }

                Picker("皮肤", selection: Binding(
                    get: { currentProfile.skin },
                    set: { profiles.setSkin($0, for: targetID) }
                )) {
                    ForEach(Skin.allCases) { Text($0.title).tag($0) }
                }

                Picker("背景", selection: Binding(
                    get: { currentProfile.background },
                    set: { raw in
                        if let theme = BackgroundTheme(rawValue: raw) {
                            profiles.setBackground(theme, for: targetID)
                        }
                    }
                )) {
                    ForEach(BackgroundTheme.allCases) { Text($0.title).tag($0.rawValue) }
                }

                Picker("布局", selection: Binding(
                    get: { currentProfile.layout },
                    set: { profiles.setLayout($0, for: targetID) }
                )) {
                    ForEach(LayoutMode.allCases) { Text($0.title).tag($0) }
                }

                Picker("缩放", selection: Binding(
                    get: { currentProfile.scale },
                    set: { profiles.setScale($0, for: targetID) }
                )) {
                    Text("自动 (100%)").tag(1.0)
                    Text("75%").tag(0.75)
                    Text("125%").tag(1.25)
                    Text("150%").tag(1.5)
                    Text("200%").tag(2.0)
                }

                Button("恢复此屏默认配置") {
                    profiles.reset(for: targetID)
                }
            }

            Section("快捷键") {
                Picker("回桌键（显示 / 隐藏）", selection: Binding(
                    get: { settings.hotkeyIndex },
                    set: { idx in
                        settings.hotkeyIndex = idx
                        let ok = HotkeyService.shared.register(HotkeyService.presets[idx])
                        hotkeyFeedback.error = ok ? nil : "快捷键被其他应用占用，请换一个"
                    }
                )) {
                    ForEach(Array(HotkeyService.presets.enumerated()), id: \.offset) { i, k in
                        Text(k.label).tag(i)
                    }
                }
                if let error = hotkeyFeedback.error {
                    Text(error).foregroundColor(.red).font(.caption)
                }
                Text("窗口内按 ⌘ , 打开本面板；菜单栏图标可随时访问。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480, idealWidth: 520, minHeight: 560, idealHeight: 620)
    }
}
