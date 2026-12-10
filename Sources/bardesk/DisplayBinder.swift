import AppKit
import Combine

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
        case .wide4x2: return [.clock, .cpu, .memory, .network, .disk, .gpu, .battery, .power, .thermal]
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
    var skin: Skin = .dial           // 旧配置缺少该字段时默认 A「刻度台」
    // v0.2.0 新增；旧档缺少这些字段时按默认组件与自动网格处理
    var enabledWidgets: [WidgetID] = []        // 空 = 按布局使用默认组件（窄屏经典 5 格，宽屏 4×2 全量）
    var forcedWidgets: Set<WidgetID> = []      // 用户明确要求显示的组件（如台式机上仍显示电池）
    var widgetSpans: [WidgetID: Int] = [:]     // 占用列宽（1 或 2），缺省 1
    var preset: LayoutPreset? = nil            // 最近应用的预设；手动改动后变为 nil（自定义）
    var gridColumns: Int = 0                   // 0 = 自动
    var gridRows: Int = 0                      // 0 = 自动
    var canvas: CanvasConfig = CanvasConfig()
    // v0.2.0 背景引擎（按屏独立保存）
    var backgroundMotion: BackgroundMotion = .subtle   // 默认启用轻量动态（Core Animation）
    var motionSpeed: Double = 1.0            // 流速 0.25...3，1 = 设计基准
    var backgroundDimming: Double = 1.0      // 暗化遮罩强度 0.5...1.6，1 = 默认
    var slideshow: SlideshowConfig = SlideshowConfig()
    var videoSource: VideoBackdropSource?
    /// 自定义图片背景（`background == BackgroundTheme.customImage.rawValue` 时使用）
    var customImage: CustomImageSource?

    private enum CodingKeys: String, CodingKey {
        case layout, scale, background, skin
        case enabledWidgets, forcedWidgets, widgetSpans, preset, gridColumns, gridRows, canvas
        case backgroundMotion, motionSpeed, backgroundDimming, slideshow, videoSource, customImage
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
        enabledWidgets = Self.decodeWidgetList(try? c.decodeIfPresent([String].self, forKey: .enabledWidgets))
        forcedWidgets = Set(Self.decodeWidgetList(try? c.decodeIfPresent([String].self, forKey: .forcedWidgets)))
        if let rawSpans = try? c.decodeIfPresent([String: Int].self, forKey: .widgetSpans) {
            widgetSpans = rawSpans.reduce(into: [:]) { result, entry in
                if let id = WidgetID(rawValue: entry.key), entry.value == 2 {
                    result[id] = 2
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
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(layout, forKey: .layout)
        try c.encode(scale, forKey: .scale)
        try c.encode(background, forKey: .background)
        try c.encode(skin, forKey: .skin)
        try c.encode(enabledWidgets.map(\.rawValue), forKey: .enabledWidgets)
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
    }

    private static func decodeWidgetList(_ raw: [String]?) -> [WidgetID] {
        guard let raw else { return [] }
        var seen = Set<WidgetID>()
        return raw.compactMap { WidgetID(rawValue: $0) }.filter { seen.insert($0).inserted }
    }

    /// 默认组件：窄副屏经典 5 格；宽屏 4×2 全量
    static func defaultWidgets(for layout: LayoutMode) -> [WidgetID] {
        layout == .regular
            ? [.clock, .cpu, .memory, .network, .disk, .gpu, .battery, .power, .thermal]
            : [.clock, .cpu, .memory, .network, .disk]
    }

    /// 用户设定的组件顺序与成员（空表示默认）
    func orderedWidgets(layout: LayoutMode) -> [WidgetID] {
        enabledWidgets.isEmpty ? Self.defaultWidgets(for: layout) : enabledWidgets
    }

    /// 实际显示的组件：应用「无电池的台式机自动隐藏电池」
    func effectiveWidgets(layout: LayoutMode, hasBattery: Bool?) -> [WidgetID] {
        let hideBattery = (hasBattery ?? true) == false && !forcedWidgets.contains(.battery)
        return orderedWidgets(layout: layout).filter { !($0 == .battery && hideBattery) }
    }

    // MARK: 组件列表编辑（偏好设置「组件与排版」页调用）

    /// 把「空列表 = 使用默认组件」落实成显式列表
    private func explicitWidgets(layout: LayoutMode) -> [WidgetID] {
        enabledWidgets.isEmpty ? Self.defaultWidgets(for: layout) : enabledWidgets
    }

    /// 开启组件：按默认顺序插回原位；电池视为用户明确要求显示（台式机上不再自动隐藏）；
    /// 手动改动后布局预设记为自定义
    mutating func enableWidget(_ id: WidgetID, layout: LayoutMode) {
        var list = explicitWidgets(layout: layout)
        if !list.contains(id) {
            let canonical = Self.defaultWidgets(for: .regular)
            let rank = canonical.firstIndex(of: id) ?? canonical.count
            if let insertAt = list.firstIndex(where: { (canonical.firstIndex(of: $0) ?? Int.max) > rank }) {
                list.insert(id, at: insertAt)
            } else {
                list.append(id)
            }
        }
        enabledWidgets = list
        if id == .battery {
            forcedWidgets.insert(.battery)
        }
        preset = nil
    }

    /// 关闭组件（对应数据源随即停止采样）。空列表表示「使用默认组件」，
    /// 所以至少保留一个；返回是否真的关闭了
    @discardableResult
    mutating func disableWidget(_ id: WidgetID, layout: LayoutMode) -> Bool {
        var list = explicitWidgets(layout: layout)
        guard list.contains(id), list.count > 1 else { return false }
        list.removeAll { $0 == id }
        enabledWidgets = list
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
        enabledWidgets = list
        preset = nil
    }

    /// 与相邻的一项交换位置（方向箭头）
    mutating func swapWidgets(_ index: Int, _ other: Int, layout: LayoutMode) {
        var list = explicitWidgets(layout: layout)
        guard list.indices.contains(index), list.indices.contains(other) else { return }
        list.swapAt(index, other)
        enabledWidgets = list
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

/// 按显示器持久化适配档
final class DisplayProfileStore {
    static let shared = DisplayProfileStore()
    private let defaults = BardeskDefaults.standard

    func profile(for id: CGDirectDisplayID) -> DisplayProfile {
        guard let data = defaults.data(forKey: "display.\(id)"),
              let profile = try? JSONDecoder().decode(DisplayProfile.self, from: data) else {
            return DisplayProfile()
        }
        return profile
    }

    func save(_ profile: DisplayProfile, for id: CGDirectDisplayID) {
        if let data = try? JSONEncoder().encode(profile) {
            defaults.set(data, forKey: "display.\(id)")
        }
    }

    // 目标屏绑定：ID 为主，名称 + 分辨率为兜底（显示器休眠/唤醒后 ID 可能变化）
    var boundDisplayID: CGDirectDisplayID? {
        get {
            guard let num = defaults.object(forKey: "display.bound") as? NSNumber else { return nil }
            return CGDirectDisplayID(num.uint32Value)
        }
        set { defaults.set(newValue.map { NSNumber(value: $0) }, forKey: "display.bound") }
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

    func remember(_ screen: NSScreen) {
        boundDisplayID = screen.displayID
        boundName = screen.localizedName
        boundSize = screen.frame.size
    }

    /// 在当前屏幕列表里找已绑定的屏：先按 ID，找不到再按名称 + 分辨率兜底
    func resolveBound(in screens: [NSScreen]) -> NSScreen? {
        if let id = boundDisplayID, let s = screens.first(where: { $0.displayID == id }) { return s }
        if let name = boundName, let size = boundSize,
           let s = screens.first(where: { $0.localizedName == name && $0.frame.size == size }) {
            boundDisplayID = s.displayID   // 唤醒后 ID 变化：静默更新
            return s
        }
        return nil
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
    }
}

/// 目标屏绑定器：找到要贴附的屏幕，并在屏幕参数（含分辨率/旋转/排列）变化时通知重贴附
@MainActor
final class DisplayBinder: ObservableObject {
    @Published private(set) var target: NSScreen?
    @Published private(set) var screens: [NSScreen] = NSScreen.screens
    /// 正在临时解锁拖动 / 缩放的目标屏（nil = 已锁定）
    @Published var unlockedDisplayID: CGDirectDisplayID?
    /// 启动探测得到的硬件能力：是否有内置电池（nil = 尚未探测），决定电池组件是否自动隐藏
    @Published var hasBattery: Bool? = nil

    private var lastTargetFrame: NSRect?
    private var lastTargetScale: CGFloat?
    private var cancellables: Set<AnyCancellable> = []
    private var missingTimer: DispatchSourceTimer?

    init() {
        // 屏幕参数变化、显示器唤醒、从睡眠恢复：都重新解析绑定并通知重贴附
        let screenParams = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
        let woke = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidWakeNotification)
        let session = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidBecomeActiveNotification)
        screenParams.merge(with: woke).merge(with: session)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebind() }
            .store(in: &cancellables)
    }

    /// 启动时：只使用用户已绑定的屏；找不到（首次启动或屏幕被移除）则保持 nil，由选屏面板决定
    @discardableResult
    func bindInitial() -> Bool {
        screens = NSScreen.screens
        Log.info("bindInitial screens=\(describe(screens)) boundID=\(String(describing: DisplayProfileStore.shared.boundDisplayID))")
        if let screen = DisplayProfileStore.shared.resolveBound(in: screens) {
            target = screen
            lastTargetFrame = screen.frame
            lastTargetScale = screen.backingScaleFactor
            DisplayProfileStore.shared.remember(screen)   // 补齐名称 + 分辨率，供唤醒后兜底匹配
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
        target = screen
        lastTargetFrame = screen.frame
        lastTargetScale = screen.backingScaleFactor
        if persist {
            DisplayProfileStore.shared.remember(screen)
        }
        Log.info("user selected \(name(screen))\(persist ? "" : " (not persisted)")")
    }

    /// 自动候选：宽高比 ≥ 2.2 或高度 < 600 的屏（长条屏）
    func autoCandidate() -> NSScreen? {
        screens.first { DisplayProfile.autoLayout(for: $0) == .compact && $0 != NSScreen.main }
            ?? screens.first { DisplayProfile.autoLayout(for: $0) == .compact }
    }

    /// 屏幕参数变化：同屏改分辨率/旋转/排列时立即通知重贴附，保持不变时不重复置顶防闪烁
    func rebind() {
        let list = NSScreen.screens
        let listChanged = !sameList(list, screens)
        screens = list
        if let screen = DisplayProfileStore.shared.resolveBound(in: screens) {
            missingTimer?.cancel(); missingTimer = nil
            let idChanged = target?.displayID != screen.displayID
            let frameChanged = lastTargetFrame != screen.frame || lastTargetScale != screen.backingScaleFactor
            if idChanged || frameChanged {
                let wasMissing = target == nil
                target = screen
                lastTargetFrame = screen.frame
                lastTargetScale = screen.backingScaleFactor
                DisplayProfileStore.shared.remember(screen)
                Log.info("rebind -> \(name(screen))\(wasMissing ? " (recovered)" : (frameChanged ? " (frame-changed)" : ""))")
                NotificationCenter.default.post(name: .bardeskDisplayReattached, object: screen)
            } else if listChanged {
                Log.info("screen list changed, bound display unchanged: \(name(screen))")
            }
        } else if target != nil {
            // 屏幕列表可能瞬时不完整：延迟判定"屏幕被移除"，1.5 秒内恢复则不隐藏窗口
            Log.warn("bound display missing in list=\(describe(screens)); grace 1.5s")
            missingTimer?.cancel()
            let t = DispatchSource.makeTimerSource(queue: .main)
            t.schedule(deadline: .now() + 1.5)
            t.setEventHandler { [weak self] in
                guard let self, DisplayProfileStore.shared.resolveBound(in: NSScreen.screens) == nil else { return }
                Log.warn("bound display still missing -> hide and ask user")
                self.target = nil
                self.lastTargetFrame = nil
                self.lastTargetScale = nil
            }
            t.resume()
            missingTimer = t
        }
    }

    private func sameList(_ a: [NSScreen], _ b: [NSScreen]) -> Bool {
        a.map(\.displayID) == b.map(\.displayID)
    }

    private func name(_ s: NSScreen) -> String { "\(s.localizedName)#\(s.displayID) \(Int(s.frame.width))x\(Int(s.frame.height))" }
    private func describe(_ list: [NSScreen]) -> String { list.map(name).joined(separator: " | ") }
}

extension Notification.Name {
    /// 目标屏重新解析成功（或分辨率/排列发生变化），窗口需要重新贴附并置顶
    static let bardeskDisplayReattached = Notification.Name("bardesk.displayReattached")
}

extension NSScreen {
    /// 界面用的屏幕名称：部分 macOS 版本 localizedName 为空，此时回退为「显示器 N」
    func displayName(_ t: L10nTable) -> String {
        let name = localizedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let index = NSScreen.screens.firstIndex { $0.displayID == displayID }.map { $0 + 1 } ?? 1
        return name.isEmpty ? "\(t.t(.displayFallback)) \(index)" : name
    }
}
