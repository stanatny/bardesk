import AppKit
import Combine

/// 内置背景主题（资源文件名 <theme>-1920x480.png / <theme>-1920x1088.png）
enum BackgroundTheme: String, CaseIterable, Identifiable {
    case solid = "solid"             // 素色
    case auroraSoft = "aurora-soft"  // 弱极光（B 的推荐搭配）
    case aurora, synthwave, chrome, nebula, abyss, datastream
    var id: String { rawValue }

    var title: String {
        switch self {
        case .solid: return "素色"
        case .auroraSoft: return "弱极光"
        case .aurora: return "Aurora · 极光"
        case .synthwave: return "Synthwave · 赛博网格"
        case .chrome: return "Chrome Flow · 液态金属"
        case .nebula: return "Nebula · 星云"
        case .abyss: return "Abyss · 深海荧光"
        case .datastream: return "Datastream · 数据流"
        }
    }

    /// 皮肤 B 的推荐搭配
    static let recommendedForMatrix: BackgroundTheme = .auroraSoft
}

/// 适配档存储的可观察包装：修改后通知所有窗口重新读取
@MainActor
final class ProfileStoreModel: ObservableObject {
    static let shared = ProfileStoreModel()
    @Published private(set) var revision = 0

    func profile(for id: CGDirectDisplayID) -> DisplayProfile { DisplayProfileStore.shared.profile(for: id) }

    func save(_ profile: DisplayProfile, for id: CGDirectDisplayID) {
        DisplayProfileStore.shared.save(profile, for: id)
        revision += 1
        NotificationCenter.default.post(name: .bardeskProfileChanged, object: nil)
    }

    func setBackground(_ theme: BackgroundTheme, for id: CGDirectDisplayID) {
        var profile = profile(for: id)
        profile.background = theme.rawValue
        save(profile, for: id)
    }

    func setSkin(_ skin: Skin, for id: CGDirectDisplayID) {
        var profile = profile(for: id)
        profile.skin = skin
        save(profile, for: id)
    }
}
