import AppKit
import Combine
import ServiceManagement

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

/// 网络格显示策略：自动模式优先展示实时上下行流量看板，若检测到入站计数异常则自动降级为纯连接状态
enum NetworkDisplayPreference: String, CaseIterable, Identifiable {
    case auto = "auto"
    case statusOnly = "statusOnly"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "实时流量（异常自动降级）"
        case .statusOnly: return "仅显示连接状态"
        }
    }
}

/// 全局应用偏好单一数据源：负责持久化、开机启动与菜单栏/偏好窗口双向同步
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    @Published var pinned: Bool {
        didSet {
            guard oldValue != pinned else { return }
            defaults.set(pinned, forKey: "app.pinned")
        }
    }

    @Published var refreshInterval: Double {
        didSet {
            guard oldValue != refreshInterval else { return }
            defaults.set(refreshInterval, forKey: "app.refreshInterval")
        }
    }

    @Published var hotkeyIndex: Int {
        didSet {
            guard oldValue != hotkeyIndex else { return }
            defaults.set(hotkeyIndex, forKey: "app.hotkeyIndex")
        }
    }

    @Published var networkDisplay: NetworkDisplayPreference {
        didSet {
            guard oldValue != networkDisplay else { return }
            defaults.set(networkDisplay.rawValue, forKey: "app.networkDisplay")
        }
    }

    @Published var launchAtLogin: Bool
    @Published var launchAtLoginMessage: String?

    private init() {
        if defaults.object(forKey: "app.pinned") != nil {
            pinned = defaults.bool(forKey: "app.pinned")
        } else {
            pinned = true
        }
        let savedInterval = defaults.double(forKey: "app.refreshInterval")
        refreshInterval = [1.0, 2.0, 5.0].contains(savedInterval) ? savedInterval : 1.0
        let savedHotkey = defaults.integer(forKey: "app.hotkeyIndex")
        hotkeyIndex = (0..<HotkeyService.presets.count).contains(savedHotkey) ? savedHotkey : 0
        networkDisplay = defaults.string(forKey: "app.networkDisplay")
            .flatMap(NetworkDisplayPreference.init(rawValue:)) ?? .auto
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    /// 切换开机启动（使用 macOS 13+ SMAppService）
    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginMessage = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            Log.info("launchAtLogin updated enabled=\(launchAtLogin) status=\(SMAppService.mainApp.status.rawValue)")
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            launchAtLoginMessage = "需安装到 /Applications 后方可启用开机启动"
            Log.warn("launchAtLogin update failed: \(error.localizedDescription)")
        }
    }
}

/// 适配档存储的可观察包装：修改后通知窗口、菜单栏与偏好面板同步刷新
@MainActor
final class ProfileStoreModel: ObservableObject {
    static let shared = ProfileStoreModel()
    @Published private(set) var revision = 0

    func profile(for id: CGDirectDisplayID) -> DisplayProfile {
        DisplayProfileStore.shared.profile(for: id)
    }

    func save(_ profile: DisplayProfile, for id: CGDirectDisplayID) {
        DisplayProfileStore.shared.save(profile, for: id)
        revision += 1
    }

    func setBackground(_ theme: BackgroundTheme, for id: CGDirectDisplayID) {
        var profile = profile(for: id)
        guard profile.background != theme.rawValue else { return }
        profile.background = theme.rawValue
        save(profile, for: id)
    }

    func setSkin(_ skin: Skin, for id: CGDirectDisplayID) {
        var profile = profile(for: id)
        guard profile.skin != skin else { return }
        profile.skin = skin
        save(profile, for: id)
    }

    func setLayout(_ layout: LayoutMode, for id: CGDirectDisplayID) {
        var profile = profile(for: id)
        guard profile.layout != layout else { return }
        profile.layout = layout
        save(profile, for: id)
    }

    func setScale(_ scale: Double, for id: CGDirectDisplayID) {
        var profile = profile(for: id)
        guard profile.scale != scale else { return }
        profile.scale = scale
        save(profile, for: id)
    }

    func reset(for id: CGDirectDisplayID) {
        save(DisplayProfile(), for: id)
    }
}
