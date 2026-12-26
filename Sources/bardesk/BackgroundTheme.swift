import AppKit
import Combine

/// 主题的动效配色（sRGB 分量 0...1）：主光带、反向副光带与右侧呼吸星云，取各主题底图的主色
struct MotionPalette: Equatable {
    struct RGB: Equatable {
        var r: Double
        var g: Double
        var b: Double
    }

    var band: RGB
    var counter: RGB
    var glow: RGB
}

/// 内置主题色（sRGB）
extension MotionPalette.RGB {
    static let teal = MotionPalette.RGB(r: 0.176, g: 0.831, b: 0.749)
    static let emerald = MotionPalette.RGB(r: 0.204, g: 0.827, b: 0.600)
    static let violet = MotionPalette.RGB(r: 0.655, g: 0.545, b: 0.980)
    static let cyan = MotionPalette.RGB(r: 0.133, g: 0.827, b: 0.933)
    static let magenta = MotionPalette.RGB(r: 0.957, g: 0.447, b: 0.714)
    static let indigo = MotionPalette.RGB(r: 0.416, g: 0.435, b: 0.851)
    static let steel = MotionPalette.RGB(r: 0.647, g: 0.725, b: 0.843)
    static let ember = MotionPalette.RGB(r: 0.973, g: 0.443, b: 0.278)
    static let gold = MotionPalette.RGB(r: 0.984, g: 0.749, b: 0.141)
    static let ice = MotionPalette.RGB(r: 0.494, g: 0.910, b: 1.000)
    static let lavender = MotionPalette.RGB(r: 0.753, g: 0.518, b: 0.988)
}

/// 内置背景主题（资源文件名 <theme>-1920x480 / <theme>-1920x1088，webp 或 png）
enum BackgroundTheme: String, CaseIterable, Identifiable {
    case solid = "solid"             // 素色
    case auroraSoft = "aurora-soft"  // 弱极光（B 的推荐搭配）
    case aurora, synthwave, chrome, nebula, abyss, datastream
    // v0.2.0 新增五套（长条与宽屏成套）
    case solarCorona = "solar-corona"
    case cyberNight = "cyber-night"
    case arcticGlacier = "arctic-glacier"
    case amethystDust = "amethyst-dust"
    case jadeMist = "jade-mist"
    // 在原有十二款之后追加，保留旧档的顺序轮播次序。
    case pineInlet = "pine-inlet"
    case redCanyon = "red-canyon"
    case quietLanes = "quiet-lanes"
    case blueHour = "blue-hour"
    case teaTerraces = "tea-terraces"
    case silkDusk = "silk-dusk"
    case tidalSand = "tidal-sand"
    case copperInk = "copper-ink"
    /// 用户导入的本地图片（适配档里的 `customImage`）；没有选过图片时不可选
    case customImage = "custom-image"
    var id: String { rawValue }

    /// 皮肤 B 的推荐搭配
    static let recommendedForMatrix: BackgroundTheme = .auroraSoft

    /// v0.2.0 新增的五套
    static let addedInV02: [BackgroundTheme] = [.solarCorona, .cyberNight, .arcticGlacier, .amethystDust, .jadeMist]

    /// 内置主题图（不含素色与自定义图片）。枚举顺序即默认轮播顺序。
    static let imageThemes: [BackgroundTheme] = allCases.filter { $0 != .solid && $0 != .customImage }

    /// 菜单与画廊里列出的主题：素色、内置主题，以及（选过图片时的）自定义图片
    static func pickerThemes(hasCustomImage: Bool) -> [BackgroundTheme] {
        [.solid] + imageThemes + (hasCustomImage ? [.customImage] : [])
    }

    var isImage: Bool { self != .solid }

    /// 着色器种子：由主题名派生的稳定伪随机数（0...1），让不同主题的光效形态各不相同
    var shaderSeed: Double {
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in rawValue.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return Double(hash % 100_000) / 100_000
    }

    /// 动效配色：流动光带、呼吸星云与着色器所用的主题色，与底图主色一致
    var motionPalette: MotionPalette {
        switch self {
        case .solid: return MotionPalette(band: .teal, counter: .steel, glow: .indigo)
        case .auroraSoft: return MotionPalette(band: .emerald, counter: .violet, glow: .teal)
        case .aurora: return MotionPalette(band: .emerald, counter: .violet, glow: .teal)
        case .synthwave: return MotionPalette(band: .magenta, counter: .cyan, glow: .indigo)
        case .chrome: return MotionPalette(band: .steel, counter: .violet, glow: .cyan)
        case .nebula: return MotionPalette(band: .indigo, counter: .cyan, glow: .magenta)
        case .abyss: return MotionPalette(band: .teal, counter: .cyan, glow: .ice)
        case .datastream: return MotionPalette(band: .cyan, counter: .violet, glow: .teal)
        case .solarCorona: return MotionPalette(band: .ember, counter: .gold, glow: .ember)
        case .cyberNight: return MotionPalette(band: .magenta, counter: .cyan, glow: .violet)
        case .arcticGlacier: return MotionPalette(band: .ice, counter: .teal, glow: .cyan)
        case .amethystDust: return MotionPalette(band: .lavender, counter: .violet, glow: .magenta)
        case .jadeMist: return MotionPalette(band: .emerald, counter: .teal, glow: .emerald)
        case .pineInlet: return MotionPalette(band: .teal, counter: .steel, glow: .emerald)
        case .redCanyon: return MotionPalette(band: .ember, counter: .gold, glow: .indigo)
        case .quietLanes: return MotionPalette(band: .gold, counter: .indigo, glow: .ember)
        case .blueHour: return MotionPalette(band: .indigo, counter: .ice, glow: .lavender)
        case .teaTerraces: return MotionPalette(band: .emerald, counter: .gold, glow: .teal)
        case .silkDusk: return MotionPalette(band: .magenta, counter: .lavender, glow: .ember)
        case .tidalSand: return MotionPalette(band: .teal, counter: .gold, glow: .ice)
        case .copperInk: return MotionPalette(band: .gold, counter: .steel, glow: .ember)
        case .customImage: return MotionPalette(band: .teal, counter: .steel, glow: .indigo)
        }
    }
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
    private var activationCancellable: AnyCancellable?
    private let loginItems = LoginItemController(service: SystemLoginItemService())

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

    /// 启动后及每 6 小时静默检查 GitHub Releases；关闭后仍可手动检查
    @Published var autoCheckUpdates: Bool {
        didSet {
            guard oldValue != autoCheckUpdates else { return }
            defaults.set(autoCheckUpdates, forKey: "app.autoCheckUpdates")
        }
    }

    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var launchAtLoginNeedsApproval: Bool
    @Published private(set) var launchAtLoginMessage: String? = nil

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
        if defaults.object(forKey: "app.autoCheckUpdates") != nil {
            autoCheckUpdates = defaults.bool(forKey: "app.autoCheckUpdates")
        } else {
            autoCheckUpdates = true
        }
        // 新安装没有注册项时为关闭；只读取系统保存的显式选择，不自动注册。
        launchAtLogin = loginItems.isRequested
        launchAtLoginNeedsApproval = loginItems.requiresApproval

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
        // 用户可在系统设置中批准或关闭登录项；恢复焦点时只读回真实状态。
        activationCancellable = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshLaunchAtLogin() }
    }

    private func applyLanguage() {
        let resolved = language.resolve()
        resolvedLanguage = resolved
        L10nTable.current = L10nTable(lang: resolved)
        updateLoginItemPresentation()
        Log.info("language -> \(language.rawValue) resolved=\(resolved == .zhHans ? "zh-Hans" : "en")")
    }

    /// 切换开机启动（使用 macOS 13+ SMAppService）
    func setLaunchAtLogin(_ enabled: Bool) {
        loginItems.setEnabled(enabled)
        updateLoginItemPresentation()
        if loginItems.updateFailed {
            Log.warn("launchAtLogin update failed: \(loginItems.lastErrorDescription ?? "system status did not change")")
        } else {
            Log.info("launchAtLogin updated requested=\(launchAtLogin) approvalRequired=\(launchAtLoginNeedsApproval)")
        }
    }

    func refreshLaunchAtLogin() {
        loginItems.refresh()
        updateLoginItemPresentation()
    }

    func openLoginItemSettings() { loginItems.openSettings() }

    private func updateLoginItemPresentation() {
        // 只发布变化，菜单在读取状态时刷新不会引起重复刷新循环。
        if launchAtLogin != loginItems.isRequested { launchAtLogin = loginItems.isRequested }
        if launchAtLoginNeedsApproval != loginItems.requiresApproval {
            launchAtLoginNeedsApproval = loginItems.requiresApproval
        }
        let message: String?
        if loginItems.requiresApproval {
            message = L10nTable.current.t(.launchAtLoginApprovalRequired)
        } else if loginItems.updateFailed {
            message = L10nTable.current.t(.launchAtLoginFailed)
        } else {
            message = nil
        }
        if launchAtLoginMessage != message { launchAtLoginMessage = message }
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

    func quotaConnectionsChanged() {
        revision += 1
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
            profile.customLayout = false
            profile.widgetOrder = []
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
