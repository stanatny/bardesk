import Combine
import Foundation

enum AwayMode: String, Codable, CaseIterable {
    case background, clock, widgets
}

/// 编辑时保留上次选过的组件。切换到时钟或仅背景时，不需要清空这份草稿。
struct AwayConfiguration: Equatable {
    var mode: AwayMode = .background
    var profile: DisplayProfile = {
        var profile = DisplayProfile()
        profile.customLayout = true
        profile.selectStillWallpaper(.blueHour)
        profile.backgroundMotion = .still
        return profile
    }()
    var showDate = false
    var showSeconds = false
}

/// 所有屏幕共用一份默认背景。单屏另选时只覆盖背景，不改变布局或访问日常适配档。
struct AwayWallpaper: Codable, Equatable {
    let background: String
    let wallpaperKind: WallpaperKind
    let dynamicWallpaper: DynamicWallpaper
    let backgroundMotion: BackgroundMotion
    let backgroundDimming: Double
    let motionSpeed: Double
    let slideshow: SlideshowConfig
    let dynamicSlideshow: SlideshowConfig
    let customImage: CustomImageSource?
    let videoSource: VideoBackdropSource?

    init(_ profile: DisplayProfile) {
        background = profile.background
        wallpaperKind = profile.wallpaperKind
        dynamicWallpaper = profile.dynamicWallpaper
        backgroundMotion = profile.backgroundMotion
        backgroundDimming = DisplayProfile.clamp(profile.backgroundDimming, fallback: 1, to: 0.5...1.6)
        motionSpeed = DisplayProfile.clamp(profile.motionSpeed, fallback: 1, to: 0.25...3)
        slideshow = profile.slideshow
        dynamicSlideshow = profile.dynamicSlideshow
        customImage = profile.customImage
        videoSource = profile.videoSource
    }

    /// 壁纸字段与 DisplayProfile 同名。沿用其逐项解码规则，旧离席档缺少的轮播默认关闭。
    init(from decoder: Decoder) throws {
        self.init(try DisplayProfile(from: decoder))
    }

    func apply(to profile: inout DisplayProfile) {
        profile.background = background
        profile.wallpaperKind = wallpaperKind
        profile.dynamicWallpaper = dynamicWallpaper
        profile.backgroundMotion = backgroundMotion
        profile.backgroundDimming = backgroundDimming
        profile.motionSpeed = motionSpeed
        profile.slideshow = slideshow
        profile.dynamicSlideshow = dynamicSlideshow
        profile.customImage = customImage
        profile.videoSource = videoSource
    }
}

/// 白名单保存离席布局。额度只记本屏的排版和金额可见性，不保存查询清单或连接状态。
private struct AwayLayout: Codable, Equatable {
    let mode: AwayMode
    let showDate: Bool
    let showSeconds: Bool
    let skin: Skin
    let widgets: [String]
    let order: [String]
    let forced: [String]
    let spans: [String: Int]
    let stackedPeriods: Bool
    let hideMoney: Bool?
    var wallpaper: AwayWallpaper?

    init(_ value: AwayConfiguration, base: AwayWallpaper) {
        let profile = value.profile
        mode = value.mode
        showDate = value.showDate
        showSeconds = value.showSeconds
        skin = profile.skin
        widgets = profile.enabledWidgets.map(\.rawValue)
        order = profile.widgetOrder.map(\.rawValue)
        forced = profile.forcedWidgets.map(\.rawValue).sorted()
        spans = Dictionary(uniqueKeysWithValues: WidgetID.canonicalSpans(profile.widgetSpans).map { ($0.key.rawValue, $0.value) })
        stackedPeriods = profile.quota.stackedPeriods
        hideMoney = profile.quota.sources.isEmpty && !profile.quota.hideMoney ? nil : profile.quota.hideMoney
        let image = AwayWallpaper(profile)
        wallpaper = image == base ? nil : image
    }

    func configuration(base: AwayWallpaper, store: DisplayProfileStore) -> AwayConfiguration {
        var profile = DisplayProfile()
        profile.customLayout = true
        profile.skin = skin
        profile.enabledWidgets = widgets.compactMap(WidgetID.init(rawValue:))
        profile.widgetOrder = order.compactMap(WidgetID.init(rawValue:))
        profile.forcedWidgets = Set(forced.compactMap(WidgetID.init(rawValue:)))
        profile.widgetSpans = WidgetID.canonicalSpans(spans.reduce(into: [:]) { result, entry in
            if let id = WidgetID(rawValue: entry.key) { result[id] = entry.value }
        })
        (wallpaper ?? base).apply(to: &profile)
        if profile.enabledWidgets.contains(.aiQuota) {
            profile.quota = store.quotaConnections.preferences(for: QuotaPreferences())
        }
        profile.quota.stackedPeriods = stackedPeriods
        if let hideMoney { profile.quota.hideMoney = hideMoney }
        return AwayConfiguration(mode: mode, profile: profile, showDate: showDate, showSeconds: showSeconds)
    }
}

@MainActor
final class AwayStore: ObservableObject {
    static let shared = AwayStore(profileStore: .shared)
    @Published private(set) var revision = 0

    private struct Settings: Codable {
        var wallpaper = AwayWallpaper(AwayConfiguration().profile)
        var layouts: [String: AwayLayout] = [:]
        var ambiguous: Set<String> = []
    }

    private let defaults: UserDefaults
    private let profileStore: DisplayProfileStore
    private let key = "away.settings.v1"
    private var settings: Settings
    private var connected: Set<DisplaySelectionIdentity>?
    private var temporary: [DisplaySelectionIdentity: AwayLayout] = [:]

    init(defaults: UserDefaults = BardeskDefaults.standard, profileStore: DisplayProfileStore? = nil) {
        self.defaults = defaults
        self.profileStore = profileStore ?? DisplayProfileStore(defaults: defaults)
        settings = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }

    /// 数字编号会被复用。无 UUID 或曾经重复的屏幕只在本次连续连接期间保留明确选择。
    func reconcile(_ displays: [DashboardDisplay]) {
        let available = Set(displays.map(\.identity))
        connected = available
        let duplicates = Dictionary(grouping: displays.compactMap(\.identity.uuid), by: { $0 }).filter {
            $0.value.count > 1 || defaults.bool(forKey: "display.sharedUUID.\($0.key)")
        }.keys
        let newlyAmbiguous = Set(duplicates).subtracting(settings.ambiguous)
        let expired = Set(temporary.keys).subtracting(available)
        guard !newlyAmbiguous.isEmpty || !expired.isEmpty else { return }
        for id in expired { temporary[id] = nil }
        if !newlyAmbiguous.isEmpty {
            settings.ambiguous.formUnion(newlyAmbiguous)
            for uuid in newlyAmbiguous { settings.layouts[uuid] = nil }
            persist()
        }
        revision += 1
    }

    private func stableKey(_ id: DisplaySelectionIdentity) -> String? {
        guard let uuid = id.uuid, !uuid.isEmpty, !settings.ambiguous.contains(uuid) else { return nil }
        return uuid
    }

    private func layout(for id: DisplaySelectionIdentity) -> AwayLayout? {
        stableKey(id).flatMap { settings.layouts[$0] } ?? temporary[id]
    }

    /// 全局应用会清除离线屏的覆盖。只要存在任一例外，编辑器就默认只修改当前屏。
    var hasWallpaperOverrides: Bool {
        settings.layouts.values.contains { $0.wallpaper != nil } || temporary.values.contains { $0.wallpaper != nil }
    }

    /// 时钟和组件布局可以独立，只有背景覆盖决定该屏是否共用轮播进度。
    func usesSharedWallpaper(for id: DisplaySelectionIdentity) -> Bool {
        layout(for: id)?.wallpaper == nil
    }

    func configuration(for id: DisplaySelectionIdentity) -> AwayConfiguration {
        if let layout = layout(for: id) { return layout.configuration(base: settings.wallpaper, store: profileStore) }
        var value = AwayConfiguration()
        settings.wallpaper.apply(to: &value.profile)
        return value
    }

    /// 渲染和采样仅读取当前模式，防止切回纯背景后继续展示或查询已隐藏的组件。
    func profile(for id: DisplaySelectionIdentity) -> DisplayProfile {
        let value = configuration(for: id)
        guard value.mode != .widgets else { return value.profile }
        var profile = value.profile
        profile.enabledWidgets = []
        profile.forcedWidgets = []
        profile.quota = QuotaPreferences()
        return profile
    }

    func save(_ value: AwayConfiguration, for id: DisplaySelectionIdentity) {
        guard connected?.contains(id) != false else { return }
        let layout = AwayLayout(value, base: settings.wallpaper)
        if let uuid = stableKey(id) {
            guard settings.layouts[uuid] != layout else { return }
            settings.layouts[uuid] = layout
            persist()
        } else if let number = id.displayID, number != 0, temporary[id] != layout {
            temporary[id] = layout
        } else {
            return
        }
        revision += 1
    }

    func applyBackground(_ background: DisplayProfile, to id: DisplaySelectionIdentity?) {
        let wallpaper = AwayWallpaper(background)
        if let id {
            var value = configuration(for: id)
            wallpaper.apply(to: &value.profile)
            save(value, for: id)
        } else {
            settings.wallpaper = wallpaper
            for uuid in settings.layouts.keys { settings.layouts[uuid]?.wallpaper = nil }
            for id in temporary.keys { temporary[id]?.wallpaper = nil }
            persist()
            revision += 1
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: key) }
    }
}
