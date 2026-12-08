import AppKit
import Combine

/// 布局模式：按屏幕宽高比自动选择，也可由用户固定
enum LayoutMode: String, CaseIterable, Identifiable, Codable {
    case auto, compact, regular
    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "自动"
        case .compact: return "紧凑（长条屏）"
        case .regular: return "常规（标准屏）"
        }
    }
}

/// 一块屏幕的适配档：布局 / 缩放 / 背景 / 皮肤（背景与皮肤独立选择）
struct DisplayProfile: Codable, Equatable {
    var layout: LayoutMode = .auto
    var scale: Double = 1.0          // 0.75...2.0，1.0 = 自动
    var background: String = "nebula"
    var skin: Skin = .dial           // 旧配置缺少该字段时默认 A「刻度台」

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        layout = try c.decodeIfPresent(LayoutMode.self, forKey: .layout) ?? .auto
        scale = try c.decodeIfPresent(Double.self, forKey: .scale) ?? 1.0
        background = try c.decodeIfPresent(String.self, forKey: .background) ?? "nebula"
        skin = try c.decodeIfPresent(Skin.self, forKey: .skin) ?? .dial
    }

    /// 以屏幕高度为基准的基础单位（紧凑按 /24，常规按 /40），用户缩放叠加
    func baseUnit(screenHeight: CGFloat, effectiveLayout: LayoutMode) -> CGFloat {
        let divisor: CGFloat = effectiveLayout == .compact ? 24 : 40
        return screenHeight / divisor * scale
    }

    /// 解析实际生效的布局
    func resolveLayout(for screen: NSScreen) -> LayoutMode {
        if layout != .auto { return layout == .regular ? .regular : .compact }
        return DisplayProfile.autoLayout(for: screen) == .regular ? .regular : .compact
    }

    static func autoLayout(for screen: NSScreen) -> LayoutMode {
        let size = screen.frame.size
        let aspect = size.height > 0 ? size.width / size.height : 1
        return (aspect >= 2.2 || size.height < 600) ? .compact : .regular
    }
}

/// 按显示器持久化适配档
final class DisplayProfileStore {
    static let shared = DisplayProfileStore()
    private let defaults = UserDefaults.standard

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

    func bind(to screen: NSScreen) {
        target = screen
        lastTargetFrame = screen.frame
        lastTargetScale = screen.backingScaleFactor
        DisplayProfileStore.shared.remember(screen)
        Log.info("user selected \(name(screen))")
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
