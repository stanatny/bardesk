import AppKit
import Combine
import ColorSync

/// 布局模式：按屏幕宽高比自动选择，也可由用户固定
enum LayoutMode: String, CaseIterable, Identifiable, Codable {
    case auto, compact, regular
    var id: String { rawValue }
}

/// 布局预设：精简 4 格 / 经典 5 格 / 开发者 6 格 / 宽屏 4×2
enum LayoutPreset: String, CaseIterable, Identifiable, Codable {
    case lite4
    case classic5
    case dev6
    case wide4x2
    var id: String { rawValue }

    /// 预设的组件与顺序（行 / 列走自动计算）
    var widgets: [WidgetID] {
        switch self {
        case .lite4: return [.clock, .cpu, .memory, .network]
        case .classic5: return [.clock, .cpu, .memory, .network, .disk]
        case .dev6: return [.clock, .cpu, .gpu, .memory, .thermalPower, .network]
        case .wide4x2: return [.clock, .cpu, .memory, .network, .disk, .gpu, .battery, .thermalPower]
        }
    }
}

/// 画布模式：整屏贴附（默认）或自定义尺寸与停靠
enum CanvasMode: String, Codable, Equatable {
    case fullScreen
    case custom
}

/// 自定义画布的九宫格停靠锚点（0 = 左上 … 8 = 右下）
enum CanvasAnchor: Int, Codable, CaseIterable, Identifiable, Equatable {
    case topLeft = 0, top, topRight
    case left, center, right
    case bottomLeft, bottom, bottomRight

    var id: Int { rawValue }
    var column: Int { rawValue % 3 }
    var line: Int { rawValue / 3 }      // 0 = 上，1 = 中，2 = 下

    /// 在屏幕内按锚点与偏移求画布原点（AppKit 坐标，y 向上）
    func origin(canvas: CGSize, screen: NSRect, offsetX: Double, offsetY: Double) -> NSPoint {
        let x: CGFloat
        switch column {
        case 0: x = screen.minX
        case 1: x = screen.midX - canvas.width / 2
        default: x = screen.maxX - canvas.width
        }
        let y: CGFloat
        switch line {
        case 0: y = screen.maxY - canvas.height
        case 1: y = screen.midY - canvas.height / 2
        default: y = screen.minY
        }
        return NSPoint(x: x + CGFloat(offsetX), y: y - CGFloat(offsetY))   // 偏移向下为正，与界面表述一致
    }
}

/// 自定义画布配置（按屏保存）
struct CanvasConfig: Codable, Equatable {
    var mode: CanvasMode = .fullScreen
    var width: Double = 1920
    var height: Double = 480
    var anchor: CanvasAnchor = .center
    var offsetX: Double = 0
    var offsetY: Double = 0
    var cornerRadius: Double = 12

    static let widthRange: ClosedRange<Double> = 320...10000
    static let heightRange: ClosedRange<Double> = 120...8000
    static let offsetRange: ClosedRange<Double> = -5000...5000
    static let radiusRange: ClosedRange<Double> = 0...48

    private enum CodingKeys: String, CodingKey {
        case mode, width, height, anchor, offsetX, offsetY, cornerRadius
    }

    init() {}

    /// 逐字段容错解码：缺少或损坏的字段各自取默认，越界数值夹回合法范围
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = (try? c.decodeIfPresent(String.self, forKey: .mode)).flatMap(CanvasMode.init(rawValue:)) ?? .fullScreen
        width = (try? c.decodeIfPresent(Double.self, forKey: .width)) ?? 1920
        height = (try? c.decodeIfPresent(Double.self, forKey: .height)) ?? 480
        anchor = (try? c.decodeIfPresent(Int.self, forKey: .anchor)).flatMap(CanvasAnchor.init(rawValue:)) ?? .center
        offsetX = (try? c.decodeIfPresent(Double.self, forKey: .offsetX)) ?? 0
        offsetY = (try? c.decodeIfPresent(Double.self, forKey: .offsetY)) ?? 0
        cornerRadius = (try? c.decodeIfPresent(Double.self, forKey: .cornerRadius)) ?? 12
        self = clamped()
    }

    /// 把越界数值收回合法范围
    func clamped() -> CanvasConfig {
        var next = self
        next.width = min(max(width.rounded(), Self.widthRange.lowerBound), Self.widthRange.upperBound)
        next.height = min(max(height.rounded(), Self.heightRange.lowerBound), Self.heightRange.upperBound)
        next.offsetX = min(max(offsetX.rounded(), Self.offsetRange.lowerBound), Self.offsetRange.upperBound)
        next.offsetY = min(max(offsetY.rounded(), Self.offsetRange.lowerBound), Self.offsetRange.upperBound)
        next.cornerRadius = min(max(cornerRadius.rounded(), Self.radiusRange.lowerBound), Self.radiusRange.upperBound)
        return next
    }
}

/// 一块屏幕的适配档：布局 / 缩放 / 背景 / 皮肤 / 组件与网格 / 画布（背景与皮肤独立选择）
struct DisplayProfile: Codable, Equatable {
    var layout: LayoutMode = .auto
    var scale: Double = 1.0          // 0.75...2.0，1.0 = 自动
    var background: String = "nebula"
    var wallpaperKind: WallpaperKind = .dynamic
    var dynamicWallpaper: DynamicWallpaper = .aurora
    var skin: Skin = .dial           // 旧配置缺少该字段时默认 A「刻度台」
    // v0.2.0 新增；旧档缺少这些字段时按默认组件与自动网格处理
    var enabledWidgets: [WidgetID] = [] {      // 未进入自定义时，空列表沿用旧档的默认组件规则
        didSet { enabledWidgets = WidgetID.canonicalList(enabledWidgets) }
    }
    var customLayout: Bool = false            // 区分「未配置」与用户明确关闭全部组件
    var widgetOrder: [WidgetID] = [] {         // 编辑目录的完整顺序；停用组件保留原位置
        didSet { widgetOrder = WidgetID.canonicalList(widgetOrder) }
    }
    var forcedWidgets: Set<WidgetID> = [] {    // 用户明确要求显示的组件（如台式机上仍显示电池）
        didSet { forcedWidgets = Set(forcedWidgets.map(\.canonical)) }
    }
    var widgetSpans: [WidgetID: Int] = [:] {    // 显式列宽（1 或 2），缺省使用组件默认值
        didSet { widgetSpans = WidgetID.canonicalSpans(widgetSpans) }
    }
    var preset: LayoutPreset? = nil            // 最近应用的预设；手动改动后变为 nil（自定义）
    var gridColumns: Int = 0                   // 0 = 自动
    var gridRows: Int = 0                      // 0 = 自动
    var canvas: CanvasConfig = CanvasConfig()
    var quota = QuotaPreferences()  // 保留本屏显示偏好和兼容旧版的快照，不含凭据或读数
    // v0.2.0 背景引擎（按屏独立保存）
    var backgroundMotion: BackgroundMotion = .subtle   // 默认启用轻量动态（Core Animation）
    var motionSpeed: Double = 1.0            // 流速 0.25...3，1 = 设计基准
    var backgroundDimming: Double = 1.0      // 暗化遮罩强度 0.5...1.6，1 = 默认
    var slideshow: SlideshowConfig = SlideshowConfig()
    var dynamicSlideshow: SlideshowConfig = SlideshowConfig()
    var videoSource: VideoBackdropSource?
    /// 自定义图片背景（`background == BackgroundTheme.customImage.rawValue` 时使用）
    var customImage: CustomImageSource?

    private enum CodingKeys: String, CodingKey {
        case layout, scale, background, skin, quota
        case enabledWidgets, customLayout, widgetOrder, forcedWidgets, widgetSpans, preset, gridColumns, gridRows, canvas
        case backgroundMotion, motionSpeed, backgroundDimming, slideshow, videoSource, customImage
        case wallpaperKind, dynamicWallpaper, dynamicSlideshow
    }

    /// 把数值收进合法范围，并挡掉 NaN / 无穷
    static func clamp(_ value: Double?, fallback: Double, to range: ClosedRange<Double>) -> Double {
        guard let value, value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // v0.1.x 旧档只有 layout / scale / background / skin；每个字段都容错解码，未知取值不致整档丢失
        layout = (try? c.decodeIfPresent(String.self, forKey: .layout)).flatMap(LayoutMode.init(rawValue:)) ?? .auto
        scale = (try? c.decodeIfPresent(Double.self, forKey: .scale)) ?? 1.0
        background = (try? c.decodeIfPresent(String.self, forKey: .background)) ?? "nebula"
        skin = (try? c.decodeIfPresent(String.self, forKey: .skin)).flatMap(Skin.init(rawValue:)) ?? .dial
        quota = (try? c.decode(QuotaPreferences.self, forKey: .quota)) ?? QuotaPreferences()
        enabledWidgets = Self.decodeWidgetList(try? c.decodeIfPresent([String].self, forKey: .enabledWidgets))
        customLayout = (try? c.decodeIfPresent(Bool.self, forKey: .customLayout)) ?? false
        widgetOrder = Self.decodeWidgetList(try? c.decodeIfPresent([String].self, forKey: .widgetOrder))
        forcedWidgets = Set(Self.decodeWidgetList(try? c.decodeIfPresent([String].self, forKey: .forcedWidgets)))
        if let rawSpans = try? c.decodeIfPresent([String: Int].self, forKey: .widgetSpans) {
            widgetSpans = rawSpans.reduce(into: [:]) { result, entry in
                if let id = WidgetID(rawValue: entry.key), (1...2).contains(entry.value) {
                    result[id.canonical] = max(result[id.canonical] ?? 1, entry.value)
                }
            }
        }
        preset = (try? c.decodeIfPresent(String.self, forKey: .preset)).flatMap(LayoutPreset.init(rawValue:))
        gridColumns = (try? c.decodeIfPresent(Int.self, forKey: .gridColumns)) ?? 0
        gridRows = (try? c.decodeIfPresent(Int.self, forKey: .gridRows)) ?? 0
        canvas = ((try? c.decodeIfPresent(CanvasConfig.self, forKey: .canvas)) ?? CanvasConfig()).clamped()
        // v0.1.x 及 v0.2.0-M1 的旧档没有背景引擎字段：动效默认轻量动态，其余取默认
        backgroundMotion = (try? c.decodeIfPresent(String.self, forKey: .backgroundMotion)).flatMap(BackgroundMotion.init(rawValue:)) ?? .subtle
        motionSpeed = Self.clamp(try? c.decodeIfPresent(Double.self, forKey: .motionSpeed), fallback: 1.0, to: 0.25...3.0)
        backgroundDimming = Self.clamp(try? c.decodeIfPresent(Double.self, forKey: .backgroundDimming), fallback: 1.0, to: 0.5...1.6)
        slideshow = (try? c.decodeIfPresent(SlideshowConfig.self, forKey: .slideshow)) ?? SlideshowConfig()
        videoSource = try? c.decodeIfPresent(VideoBackdropSource.self, forKey: .videoSource)
        customImage = try? c.decodeIfPresent(CustomImageSource.self, forKey: .customImage)
        // 旧静态档保留静态；旧动态档迁入独立动态场景。旧图片与轮播配置保留在静态分类。
        wallpaperKind = (try? c.decodeIfPresent(WallpaperKind.self, forKey: .wallpaperKind))
            ?? (backgroundMotion == .still ? .still : .dynamic)
        dynamicWallpaper = (try? c.decodeIfPresent(DynamicWallpaper.self, forKey: .dynamicWallpaper)) ?? .aurora
        dynamicSlideshow = (try? c.decodeIfPresent(SlideshowConfig.self, forKey: .dynamicSlideshow)) ?? SlideshowConfig()
        dynamicSlideshow.themes = DynamicWallpaper.migratedIDs(dynamicSlideshow.themes)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(layout, forKey: .layout)
        try c.encode(scale, forKey: .scale)
        try c.encode(background, forKey: .background)
        try c.encode(skin, forKey: .skin)
        try c.encode(quota, forKey: .quota)
        try c.encode(enabledWidgets.map(\.rawValue), forKey: .enabledWidgets)
        try c.encode(customLayout, forKey: .customLayout)
        try c.encode(widgetOrder.map(\.rawValue), forKey: .widgetOrder)
        try c.encode(forcedWidgets.sorted { $0.rawValue < $1.rawValue }.map(\.rawValue), forKey: .forcedWidgets)
        try c.encode(Dictionary(uniqueKeysWithValues: widgetSpans.map { ($0.key.rawValue, $0.value) }), forKey: .widgetSpans)
        try c.encodeIfPresent(preset, forKey: .preset)
        try c.encode(gridColumns, forKey: .gridColumns)
        try c.encode(gridRows, forKey: .gridRows)
        try c.encode(canvas, forKey: .canvas)
        try c.encode(backgroundMotion, forKey: .backgroundMotion)
        try c.encode(motionSpeed, forKey: .motionSpeed)
        try c.encode(backgroundDimming, forKey: .backgroundDimming)
        try c.encode(slideshow, forKey: .slideshow)
        try c.encodeIfPresent(videoSource, forKey: .videoSource)
        try c.encodeIfPresent(customImage, forKey: .customImage)
        try c.encode(wallpaperKind, forKey: .wallpaperKind)
        try c.encode(dynamicWallpaper, forKey: .dynamicWallpaper)
        try c.encode(dynamicSlideshow, forKey: .dynamicSlideshow)
    }

    /// 切换壁纸分类时保留两边各自的选择与轮播设置。
    var activeSlideshow: SlideshowConfig {
        get { wallpaperKind == .still ? slideshow : dynamicSlideshow }
        set {
            if wallpaperKind == .still { slideshow = newValue }
            else {
                dynamicSlideshow = newValue
                dynamicSlideshow.themes = DynamicWallpaper.migratedIDs(newValue.themes)
            }
        }
    }

    /// 自动轮播使用的当前标识；动态分类只写入有效的内置场景标识。
    var activeWallpaperID: String {
        get { wallpaperKind == .still ? background : dynamicWallpaper.rawValue }
        set {
            if wallpaperKind == .still { background = newValue }
            else if let scene = DynamicWallpaper.resolve(newValue) { dynamicWallpaper = scene }
        }
    }

    /// 本地视频单独循环，不参与内置场景的自动轮播。
    var usesVideoWallpaper: Bool {
        wallpaperKind == .dynamic && backgroundMotion == .video
    }

    private static func decodeWidgetList(_ raw: [String]?) -> [WidgetID] {
        guard let raw else { return [] }
        return WidgetID.canonicalList(raw.compactMap { WidgetID(rawValue: $0) })
    }

    /// 默认组件：窄副屏经典 5 格；宽屏 4×2 全量
    static func defaultWidgets(for layout: LayoutMode) -> [WidgetID] {
        layout == .regular
            ? LayoutPreset.wide4x2.widgets
            : [.clock, .cpu, .memory, .network, .disk]
    }

    /// 用户设定的组件顺序与成员；旧档的空列表表示默认，自定义的空列表表示全部关闭。
    func orderedWidgets(layout: LayoutMode) -> [WidgetID] {
        enabledWidgets.isEmpty && !customLayout ? Self.defaultWidgets(for: layout) : enabledWidgets
    }

    /// 编辑器始终列出完整组件目录；停用只影响仪表盘，不会移除重新启用的入口。
    func editableWidgets(layout: LayoutMode) -> [WidgetID] {
        Self.catalogOrder(widgetOrder, enabled: orderedWidgets(layout: layout))
    }

    /// 已启用组件填入既有的启用槽位；停用槽位不动，目录也会补上未来新增的组件。
    private static func catalogOrder(_ stored: [WidgetID], enabled: [WidgetID]) -> [WidgetID] {
        var seen = Set<WidgetID>()
        let catalog = (stored + WidgetID.allCases).filter { seen.insert($0).inserted }
        let active = Set(enabled)
        var nextActive = enabled.makeIterator()
        return catalog.map { id in
            active.contains(id) ? (nextActive.next() ?? id) : id
        }
    }

    /// 只有未编辑过的自动档沿用默认预设；手动改动不会再误高亮「经典」或「宽屏」。
    func selectedPreset(layout: LayoutMode) -> LayoutPreset? {
        guard !customLayout else { return nil }
        if let preset { return preset }
        guard enabledWidgets.isEmpty, widgetSpans.isEmpty, gridColumns == 0, gridRows == 0 else { return nil }
        return layout == .regular ? .wide4x2 : .classic5
    }

    /// 进入自定义时保留眼前的组件，并落实默认列表，避免空列表又回到预设高亮。
    mutating func useCustomLayout(layout: LayoutMode) {
        widgetOrder = editableWidgets(layout: layout)
        enabledWidgets = orderedWidgets(layout: layout)
        customLayout = true
        preset = nil
    }

    /// 实际显示的组件：应用「无电池的台式机自动隐藏电池」
    func effectiveWidgets(layout: LayoutMode, hasBattery: Bool?) -> [WidgetID] {
        let hideBattery = (hasBattery ?? true) == false && !forcedWidgets.contains(.battery)
        return orderedWidgets(layout: layout).filter { !($0 == .battery && hideBattery) }
    }

    // MARK: 组件列表编辑（偏好设置「组件与排版」页调用）

    /// 把「空列表 = 使用默认组件」落实成显式列表
    private func explicitWidgets(layout: LayoutMode) -> [WidgetID] {
        orderedWidgets(layout: layout)
    }

    /// 开启组件：按编辑目录恢复原位；电池视为用户明确要求显示（台式机上不再自动隐藏）；
    /// 手动改动后布局预设记为自定义
    mutating func enableWidget(_ id: WidgetID, layout: LayoutMode) {
        let id = id.canonical
        widgetOrder = editableWidgets(layout: layout)
        let active = Set(explicitWidgets(layout: layout) + [id])
        enabledWidgets = widgetOrder.filter { active.contains($0) }
        customLayout = true
        if id == .battery {
            forcedWidgets.insert(.battery)
        }
        preset = nil
    }

    /// 关闭组件（对应数据源随即停止采样）；允许全部关闭，保留背景与完整编辑目录。
    @discardableResult
    mutating func disableWidget(_ id: WidgetID, layout: LayoutMode) -> Bool {
        let id = id.canonical
        var list = explicitWidgets(layout: layout)
        guard list.contains(id) else { return false }
        widgetOrder = editableWidgets(layout: layout)
        list.removeAll { $0 == id }
        enabledWidgets = list
        customLayout = true
        forcedWidgets.remove(id)
        widgetSpans[id] = nil
        preset = nil
        return true
    }

    /// 拖拽排序（目标下标遵循「插入到该下标之前」的约定）
    mutating func moveWidgets(from source: IndexSet, to destination: Int, layout: LayoutMode) {
        var list = explicitWidgets(layout: layout)
        guard let first = source.first, list.indices.contains(first), destination >= 0, destination <= list.count else { return }
        list.move(fromOffsets: source, toOffset: destination)
        widgetOrder = Self.catalogOrder(editableWidgets(layout: layout), enabled: list)
        enabledWidgets = list
        customLayout = true
        preset = nil
    }

    /// 与相邻的一项交换位置（方向箭头）
    mutating func swapWidgets(_ index: Int, _ other: Int, layout: LayoutMode) {
        var list = explicitWidgets(layout: layout)
        guard list.indices.contains(index), list.indices.contains(other) else { return }
        list.swapAt(index, other)
        widgetOrder = Self.catalogOrder(editableWidgets(layout: layout), enabled: list)
        enabledWidgets = list
        customLayout = true
        preset = nil
    }

    /// 该屏实际需要的指标数据源
    func requiredMetrics(layout: LayoutMode, hasBattery: Bool?) -> Set<MetricKind> {
        WidgetRegistry.requiredMetrics(for: effectiveWidgets(layout: layout, hasBattery: hasBattery))
    }

    // MARK: 布局与画布

    /// 解析实际生效的布局（自定义画布按画布尺寸判断）
    func resolveLayout(for screen: NSScreen) -> LayoutMode {
        resolveLayout(for: canvasSize(of: screen))
    }

    func resolveLayout(for size: CGSize) -> LayoutMode {
        if layout != .auto { return layout == .regular ? .regular : .compact }
        return DisplayProfile.autoLayout(for: size)
    }

    /// 自定义画布模式下的画布尺寸（点），整屏模式即屏幕尺寸
    func canvasSize(of screen: NSScreen) -> CGSize {
        guard canvas.mode == .custom else { return screen.frame.size }
        let config = canvas.clamped()
        return CGSize(width: min(config.width, screen.frame.width), height: min(config.height, screen.frame.height))
    }

    static func autoLayout(for screen: NSScreen) -> LayoutMode {
        autoLayout(for: screen.frame.size)
    }

    static func autoLayout(for size: CGSize) -> LayoutMode {
        let aspect = size.height > 0 ? size.width / size.height : 1
        return (aspect >= 2.2 || size.height < 600) ? .compact : .regular
    }
}

/// 绑定身份：有硬件 UUID 时不退回名称、尺寸或可能复用的数字 ID。
struct DisplaySelectionIdentity: Hashable {
    let displayID: CGDirectDisplayID?
    let uuid: String?

    func resolve(in available: [DisplaySelectionIdentity]) -> DisplaySelectionIdentity? {
        let matches: [DisplaySelectionIdentity]
        if let uuid {
            matches = available.filter { $0.uuid == uuid }
        } else if let displayID {
            matches = available.filter { $0.displayID == displayID }
        } else {
            return nil
        }
        if matches.count == 1 { return matches[0] }
        // 某些同型号或镜像设备可能共享 UUID；仅在该 UUID 组内保留仍有效的明确数字 ID。
        if uuid != nil, let displayID {
            let exact = matches.filter { $0.displayID == displayID }
            return exact.count == 1 ? exact[0] : nil
        }
        return nil
    }
}

/// 按显示器持久化适配档
final class DisplayProfileStore {
    static let shared = DisplayProfileStore()
    private let defaults: UserDefaults
    private var connectedDisplays: [CGDirectDisplayID: DisplaySelectionIdentity] = [:]
    private(set) lazy var quotaConnections = QuotaConnections(defaults: defaults, preferredProfile: profileKey(for: boundIdentity))

    init(defaults: UserDefaults = BardeskDefaults.standard) {
        self.defaults = defaults
    }

    fileprivate var allDisplays: Bool {
        get { defaults.bool(forKey: "display.allDisplays") }
        set {
            if !newValue { connectedDisplays.removeAll() }
            defaults.set(newValue, forKey: "display.allDisplays")
        }
    }

    var hasRememberedSelection: Bool {
        allDisplays || boundUUID != nil || boundDisplayID != nil || (boundName != nil && boundSize != nil)
    }

    /// 同时出现过相同 UUID 的设备，后续即使只剩一台也要核对编号，不能把另一台当成原屏。
    func resolveSelection(in available: [DisplaySelectionIdentity]) -> DisplaySelectionIdentity? {
        var seen = Set<String>()
        for uuid in available.compactMap(\.uuid) {
            guard !seen.insert(uuid).inserted else { continue }
            let flag = "display.sharedUUID.\(uuid)"
            guard !defaults.bool(forKey: flag) else { continue }
            defaults.set(true, forKey: flag)
            // 冲突可能在用户切走后才出现。只给最后明确使用过的编号保留原 UUID 档。
            let lastID = defaults.object(forKey: "display.lastID.\(uuid)") as? NSNumber
            let id = boundUUID == uuid ? boundDisplayID : lastID?.uint32Value
            if let key = profileKey(for: .init(displayID: id, uuid: uuid)),
               let data = defaults.data(forKey: "display.profile.\(uuid)") {
                defaults.set(data, forKey: key)
            }
        }
        let previous = boundIdentity
        if allDisplays { indexConnectedDisplays(available) }
        let selected: DisplaySelectionIdentity?
        if let uuid = previous.uuid, defaults.bool(forKey: "display.sharedUUID.\(uuid)") {
            selected = available.first { $0 == previous }
        } else {
            selected = previous.resolve(in: available)
        }
        // 全选时绑定记录仅标记正在编辑的屏，原屏离线时可直接编辑首屏。
        return selected ?? (allDisplays ? available.first : nil)
    }

    /// 全选时副屏也会直接读写配置。先确认离线旧屏的数字档归属，再按本次清单索引，
    /// 避免编号复用时误读旧屏，也不为访问副屏而切换编辑对象。
    private func indexConnectedDisplays(_ available: [DisplaySelectionIdentity]) {
        migrateLegacyProfile(for: boundIdentity)
        connectedDisplays.removeAll(keepingCapacity: true)
        for identity in available {
            guard let id = identity.displayID, id != 0 else { continue }
            connectedDisplays[id] = identity
            migrateLegacyProfile(for: identity)
            // 记录副屏最后无歧义的编号，供日后首次发现相同 UUID 时拆分原配置。
            if let uuid = identity.uuid, !defaults.bool(forKey: "display.sharedUUID.\(uuid)") {
                defaults.set(NSNumber(value: id), forKey: "display.lastID.\(uuid)")
            }
        }
    }

    /// 屏幕编号可被系统回收。已绑定的屏优先读 UUID 档，旧版数字档仅在归属一致时迁入。
    private func profileKey(for identity: DisplaySelectionIdentity) -> String? {
        guard let id = identity.displayID, id != 0 else { return nil }
        guard let uuid = identity.uuid else { return "display.\(id)" }
        let key = "display.profile.\(uuid)"
        return defaults.bool(forKey: "display.sharedUUID.\(uuid)") ? "\(key).\(id)" : key
    }

    /// 首次回退到另一块屏，或旧编号首次匹配硬件时，不能替新屏授权读取或展示账户信息。
    private func copyLayoutWithoutQuota(_ data: Data, to key: String) {
        guard var profile = try? JSONDecoder().decode(DisplayProfile.self, from: data) else { return }
        profile.quota = QuotaPreferences()
        profile.enabledWidgets.removeAll { $0 == .aiQuota }
        profile.forcedWidgets.remove(.aiQuota)
        profile.widgetSpans[.aiQuota] = nil
        if let sanitized = try? JSONEncoder().encode(profile) { defaults.set(sanitized, forKey: key) }
    }

    private func migrateLegacyProfile(for identity: DisplaySelectionIdentity) {
        guard let id = identity.displayID, let uuid = identity.uuid,
              let key = profileKey(for: identity), defaults.data(forKey: key) == nil,
              let legacy = defaults.data(forKey: "display.\(id)"),
              defaults.string(forKey: "display.owner.\(id)") == nil else { return }
        // 记录旧档归属，防止另一块屏拿到同一个编号后误用。保留旧数据以便回退版本。
        copyLayoutWithoutQuota(legacy, to: key)
        defaults.set(uuid, forKey: "display.owner.\(id)")
    }

    private func profileKey(for id: CGDirectDisplayID) -> String? {
        if let connected = connectedDisplays[id] { return profileKey(for: connected) }
        let uuid = id == boundDisplayID ? boundUUID : defaults.string(forKey: "display.owner.\(id)")
        return profileKey(for: DisplaySelectionIdentity(displayID: id, uuid: uuid))
    }

    func profile(for id: CGDirectDisplayID) -> DisplayProfile {
        guard let key = profileKey(for: id),
              let data = defaults.data(forKey: key),
              var profile = try? JSONDecoder().decode(DisplayProfile.self, from: data) else {
            return DisplayProfile()
        }
        if profile.enabledWidgets.contains(.aiQuota) || !profile.quota.sources.isEmpty {
            profile.quota = quotaConnections.preferences(for: profile.quota)
        }
        return profile
    }

    func save(_ profile: DisplayProfile, for id: CGDirectDisplayID) {
        guard let key = profileKey(for: id), let data = try? JSONEncoder().encode(profile) else { return }
        // 原档被重置或覆盖前先迁移已存的连接。布局保存不修改共用查询清单。
        if key.hasPrefix("display.profile."), defaults.data(forKey: key) != nil { _ = quotaConnections }
        defaults.set(data, forKey: key)
    }

    // 目标屏绑定：新记录使用硬件 UUID；旧记录只在数字 ID 仍匹配时升级，名称和尺寸仅保留为描述。
    var boundDisplayID: CGDirectDisplayID? {
        get {
            guard let num = defaults.object(forKey: "display.bound") as? NSNumber else { return nil }
            return CGDirectDisplayID(num.uint32Value)
        }
        set { defaults.set(newValue.map { NSNumber(value: $0) }, forKey: "display.bound") }
    }
    var boundUUID: String? {
        get { defaults.string(forKey: "display.boundUUID") }
        set { defaults.set(newValue, forKey: "display.boundUUID") }
    }

    var boundIdentity: DisplaySelectionIdentity {
        DisplaySelectionIdentity(displayID: boundDisplayID, uuid: boundUUID)
    }

    var boundName: String? {
        get { defaults.string(forKey: "display.boundName") }
        set { defaults.set(newValue, forKey: "display.boundName") }
    }
    var boundSize: NSSize? {
        get {
            guard let s = defaults.string(forKey: "display.boundSize") else { return nil }
            let parts = s.split(separator: "x").compactMap { Double($0) }
            return parts.count == 2 ? NSSize(width: parts[0], height: parts[1]) : nil
        }
        set { defaults.set(newValue.map { "\(Int($0.width))x\(Int($0.height))" }, forKey: "display.boundSize") }
    }

    func remember(_ screen: NSScreen, inheritIfNew: Bool = false) {
        remember(screen.selectionIdentity, inheritIfNew: inheritIfNew)
        boundName = screen.localizedName
        boundSize = screen.frame.size
    }

    /// 切换前先为旧绑定认领旧版配置，即使该屏已离线。只有主动回退到从未配置的主屏才复制一份。
    func remember(_ identity: DisplaySelectionIdentity, inheritIfNew: Bool = false) {
        guard let key = profileKey(for: identity) else { return }
        let previous = boundIdentity
        migrateLegacyProfile(for: previous)
        if let uuid = previous.uuid, let id = previous.displayID, uuid != identity.uuid,
           !defaults.bool(forKey: "display.sharedUUID.\(uuid)") {
            defaults.set(NSNumber(value: id), forKey: "display.lastID.\(uuid)")
        }
        migrateLegacyProfile(for: identity)
        if inheritIfNew, defaults.data(forKey: key) == nil,
           let previousKey = profileKey(for: previous), let data = defaults.data(forKey: previousKey) {
            copyLayoutWithoutQuota(data, to: key)
        }
        if let id = identity.displayID, let uuid = identity.uuid,
           defaults.data(forKey: "display.\(id)") == nil {
            // 保留离线屏的索引，已有旧版数字档的归属只在实际迁移时记录。
            defaults.set(uuid, forKey: "display.owner.\(id)")
        }
        boundDisplayID = identity.displayID
        boundUUID = identity.uuid
    }

    /// 单屏只解析可确认的原屏，全部屏幕则确定当前编辑对象。
    func resolveBound(in screens: [NSScreen]) -> NSScreen? {
        guard let match = resolveSelection(in: screens.map(\.selectionIdentity)) else { return nil }
        return screens.first { $0.displayID == match.displayID }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
    }

    var displayUUID: String? {
        guard displayID != 0, let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    var selectionIdentity: DisplaySelectionIdentity {
        DisplaySelectionIdentity(displayID: displayID, uuid: displayUUID)
    }
}

/// 目标屏绑定器：找到要贴附的屏幕，并在屏幕参数（含分辨率/旋转/排列）变化时通知重贴附
@MainActor
final class DisplayBinder: ObservableObject {
    @Published private(set) var target: NSScreen?
    @Published private(set) var screens: [NSScreen]
    /// 全选时 target 仍代表设置和菜单正在编辑的那块屏。
    @Published private(set) var allDisplays: Bool
    /// 设置里切换编辑屏不应重建窗口、轮播或额度请求。整次全选沿用最初的查询身份。
    private(set) var groupOrigin: DisplaySelectionIdentity?
    var dashboardScreen: NSScreen? {
        guard allDisplays, let groupOrigin else { return target }
        return screens.first { $0.selectionIdentity == groupOrigin } ?? screens.first
    }

    /// 正在临时解锁拖动 / 缩放的目标屏（nil = 已锁定）
    @Published var unlockedDisplayID: CGDirectDisplayID?
    /// 仅在窗口确实发生编辑、且仍在原屏时提供实际矩形。
    var editedWindowFrame: ((NSScreen) -> NSRect?)?
    /// 启动探测得到的硬件能力：是否有内置电池（nil = 尚未探测），决定电池组件是否自动隐藏
    @Published var hasBattery: Bool? = nil

    private let store: DisplayProfileStore
    private let screenProvider: () -> [NSScreen]

    var hasRememberedSelection: Bool { store.hasRememberedSelection }

    /// 系统可能把同一数字编号分配给另一台设备。窗口隐藏不能等到异步的目标变化通知。
    func currentTargetIsPresent(in list: [NSScreen]) -> Bool {
        guard let id = target?.displayID else { return false }
        let expected = transientSelection ?? store.boundIdentity
        guard let screen = list.first(where: { $0.displayID == id }) else { return false }
        return expected.uuid == nil || screen.displayUUID == expected.uuid
    }

    private var lastTargetFrame: NSRect?
    private var lastTargetScale: CGFloat?
    private var cancellables: Set<AnyCancellable> = []
    /// 调试绑定只在当前进程保留，不写入或回退到持久绑定。
    private var transientSelection: DisplaySelectionIdentity?

    init(store: DisplayProfileStore = .shared, screenProvider: @escaping () -> [NSScreen] = { NSScreen.screens },
         observeSystemChanges: Bool = true) {
        self.store = store
        self.screenProvider = screenProvider
        self.screens = screenProvider()
        self.allDisplays = store.allDisplays
        guard observeSystemChanges else { return }
        // 屏幕参数变化、显示器唤醒、从睡眠恢复：都重新解析绑定并通知重贴附
        let screenParams = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
        let woke = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidWakeNotification)
        let session = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidBecomeActiveNotification)
        screenParams.merge(with: woke).merge(with: session)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebind() }
            .store(in: &cancellables)
    }

    /// 旧版的全选只记录日常编辑屏。迁移后保持启动隐藏，不重写该屏的画布或账号。
    func migrateAllDisplaysForAway() -> Bool {
        guard allDisplays else { return false }
        store.allDisplays = false
        allDisplays = false
        groupOrigin = nil
        return true
    }

    /// 启动时恢复选择。单屏缺席或全选时没有任何显示器，均保持 nil。
    @discardableResult
    func bindInitial() -> Bool {
        screens = screenProvider()
        Log.info("bindInitial screens=\(describe(screens)) boundID=\(String(describing: store.boundDisplayID))")
        if let screen = store.resolveBound(in: screens) {
            store.remember(screen)   // 旧档按精确 ID 找到后补齐 UUID 身份
            setTarget(screen)
            Log.info("bound to \(name(screen))")
            return true
        }
        target = nil
        lastTargetFrame = nil
        lastTargetScale = nil
        return false
    }

    /// persist=false 用于调试运行：只绑定本次进程，不改动用户记住的目标屏
    func bind(to screen: NSScreen, persist: Bool = true) {
        select(screen, all: false, persist: persist)
    }

    /// 设置中切换编辑对象不退出全选。单屏模式沿用明确选屏的行为。
    func selectForEditing(_ screen: NSScreen) {
        guard allDisplays else { return bind(to: screen) }
        // 设置页可能仍列着刚拔掉的屏。先核对最新清单，避免恢复过期的目标。
        guard let current = screenProvider().first(where: { $0.selectionIdentity == screen.selectionIdentity }) else {
            rebind()
            return
        }
        guard current.selectionIdentity != store.boundIdentity || target == nil else { return }
        select(current, all: true, persist: true)
    }

    private func select(_ screen: NSScreen, all: Bool, persist: Bool) {
        if persist {
            saveEditedCanvas(beforeSwitchTo: allDisplays != all ? nil : screen.displayID)
            transientSelection = nil
            store.allDisplays = all
            store.remember(screen)
        } else {
            transientSelection = screen.selectionIdentity
        }
        unlockedDisplayID = nil
        if !all { groupOrigin = nil }
        if allDisplays != all { allDisplays = all }
        setTarget(screen)
        Log.info("user selected \(name(screen)) allDisplays=\(all)\(persist ? "" : " (not persisted)")")
    }

    /// 即使清单暂时为空，也保留全选意图，等屏幕重新出现时再确定编辑对象。
    @discardableResult
    func bindAll() -> Bool {
        saveEditedCanvas()
        unlockedDisplayID = nil
        // 从临时选屏转为用户明确的全选时，以当前仍在线的屏幕为编辑对象。
        if transientSelection != nil, let target, currentTargetIsPresent(in: screenProvider()) {
            store.remember(target)
        }
        transientSelection = nil
        store.allDisplays = true
        if !allDisplays {
            groupOrigin = target?.selectionIdentity
            allDisplays = true
        }
        rebind()
        Log.info("user selected all displays; screens=\(describe(screens))")
        return target != nil
    }

    /// 手势完成或主动切到另一块屏时提交尚未锁定的画布。拔屏通知可能还在排队，
    /// 必须重新核对旧屏的身份和几何，避免把系统挪动后的窗口记到旧档。
    func saveEditedCanvas(beforeSwitchTo nextID: CGDirectDisplayID? = nil) {
        guard transientSelection == nil, let id = unlockedDisplayID, id != nextID, nextID != 0,
              target?.displayID == id, store.boundUUID != nil,
              let screen = screenProvider().first(where: { $0.displayID == id }),
              screen.selectionIdentity == store.boundIdentity,
              screen.frame == lastTargetFrame, screen.backingScaleFactor == lastTargetScale,
              let frame = editedWindowFrame?(screen), !frame.isEmpty else { return }
        var profile = store.profile(for: id)
        // 只解锁未拖动时保留整屏模式及因当前分辨率临时受限的尺寸。
        guard frame != DashboardWindow.resolveFrame(for: screen, canvas: profile.canvas) else { return }
        profile.canvas = .capture(windowFrame: frame, screenFrame: screen.frame, previous: profile.canvas)
        store.save(profile, for: id)
    }

    private func setTarget(_ screen: NSScreen) {
        if allDisplays && groupOrigin == nil { groupOrigin = screen.selectionIdentity }
        lastTargetFrame = screen.frame
        lastTargetScale = screen.backingScaleFactor
        target = screen
    }

    /// 单屏模式下仅主动显示入口可改用主屏。
    var canShow: Bool {
        target != nil || (transientSelection == nil && hasRememberedSelection && !screens.isEmpty)
    }

    func prepareForShow() -> Bool {
        // 刚插回时，屏幕通知可能还在排队。先读取最新清单，再决定是否需要回退。
        rebind()
        if target != nil { return true }
        // NSScreen.screens 首项是菜单栏主屏，NSScreen.main 则跟随当前键盘焦点。
        guard transientSelection == nil, hasRememberedSelection, let primary = screens.first else { return false }
        store.remember(primary, inheritIfNew: true)
        setTarget(primary)
        Log.info("manual show -> remembered primary display \(name(primary))")
        return true
    }

    /// 自动候选：宽高比 ≥ 2.2 或高度 < 600 的屏（长条屏）
    func autoCandidate(in availableScreens: [NSScreen]? = nil) -> NSScreen? {
        let screens = availableScreens ?? screens
        return screens.first { DisplayProfile.autoLayout(for: $0) == .compact && $0.displayID != NSScreen.main?.displayID }
            ?? screens.first { DisplayProfile.autoLayout(for: $0) == .compact }
    }

    /// 单屏缺席时立即发布 nil，全选则在其余屏幕中确定编辑对象。可见性由上层控制。
    func rebind() {
        let list = screenProvider()
        let listChanged = !sameList(list, screens)
        screens = list
        let screen: NSScreen?
        if let transientSelection,
           let identity = transientSelection.resolve(in: screens.map(\.selectionIdentity)) {
            screen = screens.first { $0.displayID == identity.displayID }
            self.transientSelection = identity
        } else if transientSelection != nil {
            screen = nil
        } else {
            screen = store.resolveBound(in: screens)
        }
        if let screen {
            let idChanged = target?.displayID != screen.displayID
                || (transientSelection == nil && store.boundIdentity != screen.selectionIdentity)
            let frameChanged = lastTargetFrame != screen.frame || lastTargetScale != screen.backingScaleFactor
            if idChanged || frameChanged {
                let wasMissing = target == nil
                if idChanged { unlockedDisplayID = nil }
                if transientSelection == nil { store.remember(screen) }
                setTarget(screen)
                Log.info("rebind -> \(name(screen))\(wasMissing ? " (recovered, visibility unchanged)" : (frameChanged ? " (frame-changed)" : ""))")
            } else if listChanged {
                Log.info("screen list changed, bound display unchanged: \(name(screen))")
            }
        } else if target != nil {
            Log.warn("bound display missing -> clear target immediately, keep remembered selection; screens=\(describe(screens))")
            target = nil
            unlockedDisplayID = nil
            lastTargetFrame = nil
            lastTargetScale = nil
        }
    }

    private func sameList(_ a: [NSScreen], _ b: [NSScreen]) -> Bool {
        a.map(\.displayID) == b.map(\.displayID)
    }

    private func name(_ s: NSScreen) -> String { "\(s.localizedName)#\(s.displayID) \(Int(s.frame.width))x\(Int(s.frame.height))" }
    private func describe(_ list: [NSScreen]) -> String { list.map(name).joined(separator: " | ") }
}

extension NSScreen {
    /// 界面用的屏幕名称：部分 macOS 版本 localizedName 为空，此时回退为「显示器 N」
    func displayName(_ t: L10nTable) -> String {
        let name = localizedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let index = NSScreen.screens.firstIndex { $0.displayID == displayID }.map { $0 + 1 } ?? 1
        return name.isEmpty ? "\(t.t(.displayFallback)) \(index)" : name
    }
}
