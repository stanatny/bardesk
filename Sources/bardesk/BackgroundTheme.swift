import AppKit
import Combine
import ServiceManagement

/// 内置背景主题（资源文件名 <theme>-1920x480.png / <theme>-1920x1088.png）
enum BackgroundTheme: String, CaseIterable, Identifiable {
    case solid = "solid"             // 素色
    case auroraSoft = "aurora-soft"  // 弱极光（B 的推荐搭配）
    case aurora, synthwave, chrome, nebula, abyss, datastream
    var id: String { rawValue }

    /// 皮肤 B 的推荐搭配
    static let recommendedForMatrix: BackgroundTheme = .auroraSoft
}

/// 网络格显示策略：自动模式优先展示实时上下行流量看板，若检测到入站计数异常则自动降级为纯连接状态
enum NetworkDisplayPreference: String, CaseIterable, Identifiable {
    case auto = "auto"
    case statusOnly = "statusOnly"

    var id: String { rawValue }
}

/// 全局应用偏好单一数据源：负责持久化、开机启动与菜单栏/偏好窗口双向同步
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = BardeskDefaults.standard
    private var localeCancellable: AnyCancellable?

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

    /// 界面语言偏好（跟随系统 / 简体中文 / English）
    @Published var language: AppLanguage {
        didSet {
            guard oldValue != language else { return }
            applyLanguage()
            if !debugLanguageOverride {
                defaults.set(language.rawValue, forKey: "app.language")
            }
        }
    }

    /// 实际生效的语言；切换后全界面即时刷新，无需重启
    @Published private(set) var resolvedLanguage: ResolvedLanguage = .zhHans
    private let debugLanguageOverride: Bool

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

        // 调试截图可用 BARDESK_LANG=en 临时切换界面语言，且不写入用户设置
        let envLanguage = ProcessInfo.processInfo.environment["BARDESK_LANG"].flatMap(AppLanguage.init(rawValue:))
        debugLanguageOverride = envLanguage != nil
        language = envLanguage ?? defaults.string(forKey: "app.language").flatMap(AppLanguage.init(rawValue:)) ?? .system
        applyLanguage()

        // 跟随系统时，系统语言变化立即生效
        localeCancellable = NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.language == .system else { return }
                self.applyLanguage()
            }
    }

    private func applyLanguage() {
        let resolved = language.resolve()
        resolvedLanguage = resolved
        L10nTable.current = L10nTable(lang: resolved)
        Log.info("language -> \(language.rawValue) resolved=\(resolved == .zhHans ? "zh-Hans" : "en")")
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
            launchAtLoginMessage = L10nTable.current.t(.launchAtLoginHint)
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

    /// 就地修改某块屏的适配档并保存（改动立即通知窗口、菜单栏与偏好面板）
    func update(for id: CGDirectDisplayID, _ change: (inout DisplayProfile) -> Void) {
        var profile = profile(for: id)
        change(&profile)
        save(profile, for: id)
    }

    func setBackground(_ theme: BackgroundTheme, for id: CGDirectDisplayID) {
        update(for: id) { profile in
            profile.background = theme.rawValue
        }
    }

    func setSkin(_ skin: Skin, for id: CGDirectDisplayID) {
        update(for: id) { profile in
            profile.skin = skin
        }
    }

    func setLayout(_ layout: LayoutMode, for id: CGDirectDisplayID) {
        update(for: id) { profile in
            profile.layout = layout
        }
    }

    func setScale(_ scale: Double, for id: CGDirectDisplayID) {
        update(for: id) { profile in
            profile.scale = scale
        }
    }

    /// 应用布局预设：组件与顺序恢复为预设，网格回到自动，跨列清空
    func applyPreset(_ preset: LayoutPreset, for id: CGDirectDisplayID) {
        update(for: id) { profile in
            profile.enabledWidgets = preset.widgets
            profile.widgetSpans = [:]
            profile.gridColumns = 0
            profile.gridRows = 0
            profile.preset = preset
        }
    }

    func reset(for id: CGDirectDisplayID) {
        save(DisplayProfile(), for: id)
    }
}
