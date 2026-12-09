import AppKit
import QuartzCore
import SwiftUI

/// 轻量动态背景：主题底图之上叠加 Core Animation 的流动光带、星云呼吸与上浮微粒。
/// 全部动画由合成服务在 GPU 上驱动，应用主线程只在建层、改流速和暂停 / 恢复时参与。
struct MotionLayerView: NSViewRepresentable {
    let palette: MotionPalette
    let speed: Double
    let paused: Bool

    func makeNSView(context: Context) -> MotionHostView {
        let view = MotionHostView()
        view.update(palette: palette, speed: speed)
        view.setPaused(paused)
        return view
    }

    func updateNSView(_ view: MotionHostView, context: Context) {
        view.update(palette: palette, speed: speed)
        view.setPaused(paused)
    }
}

/// 承载动效图层的视图：图层随窗口尺寸、配色与流速重建；窗口隐藏、睡眠或低电量时移除动画，恢复时重新安装
final class MotionHostView: NSView {
    /// 一枚微粒的固定随机参数：水平位置、上升周期、相位、直径与配色槽位
    private struct MoteSeed {
        let x: Double
        let period: Double
        let phase: Double
        let diameter: Double
        let slot: Int
    }

    /// 一条光带的固定节奏：周期（秒，流速 1 时）与相位偏移
    private struct BandPlan {
        let period: Double
        let phase: Double
        let forward: Bool
    }

    private static let bandPlans: [BandPlan] = [
        BandPlan(period: 26, phase: 0, forward: true),     // 主光带
        BandPlan(period: 26, phase: 0.5, forward: true),   // 主光带，相位相差半个周期，保证画面里始终有光
        BandPlan(period: 37, phase: 0.3, forward: false),  // 反向副光带
    ]

    private let root = CALayer()
    /// 调试：BARDESK_MOTION_PARTS=bands,glow,motes 只建指定的图层，便于逐层核对
    private static let debugParts: Set<String> = {
        let raw = ProcessInfo.processInfo.environment["BARDESK_MOTION_PARTS"] ?? ""
        return raw.isEmpty ? [] : Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
    }()
    private var bands: [CAGradientLayer] = []
    private var breath: CALayer?
    private var motes: [(layer: CALayer, seed: MoteSeed)] = []
    private var palette: MotionPalette?
    private var speed: Double = 0
    private var paused = false
    private var builtSize = CGSize.zero
    private let moteSeeds: [MoteSeed]

    override init(frame: NSRect) {
        // 固定种子的线性同余序列：每次建层得到同一组微粒，避免改流速时微粒位置跳变
        var state: UInt64 = 0x9E3779B97F4A7C15
        var seeds: [MoteSeed] = []
        func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 33) / Double(UInt64(1) << 31)
        }
        for _ in 0..<14 {
            let a = next(), b = next()
            seeds.append(MoteSeed(x: 0.08 + 0.9 * a, period: 26 + 30 * b, phase: (a * 7 + b * 3).truncatingRemainder(dividingBy: 1),
                                  diameter: 2 + 1.4 * b, slot: Int(a * 3) % 3))
        }
        moteSeeds = seeds
        super.init(frame: frame)
        wantsLayer = true
        layer = root
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// 背景层不参与鼠标命中，点击照常落到下方内容
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(palette: MotionPalette, speed: Double) {
        let clamped = min(3.0, max(0.25, speed.isFinite ? speed : 1))
        guard palette != self.palette || clamped != self.speed else { return }
        self.palette = palette
        self.speed = clamped
        rebuild()
    }

    func setPaused(_ value: Bool) {
        guard value != paused else { return }
        paused = value
        if value {
            root.sublayers?.forEach { $0.removeAllAnimations() }
        } else {
            installAnimations()
        }
    }

    override func layout() {
        super.layout()
        if bounds.size != builtSize { rebuild() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // 尚未挂到窗口时 bounds 可能为 0，挂上后按真实尺寸重建
        if bounds.size != builtSize { rebuild() }
    }

    // MARK: - 建层

    private var width: Double { max(1, Double(bounds.width)) }
    private var height: Double { max(1, Double(bounds.height)) }

    /// 光带高度盖过旋转后的落差，上下边缘始终在画面之外，不会露出硬边
    private var bandHeight: Double { height + 0.34 * width }

    private func color(_ rgb: MotionPalette.RGB, _ alpha: Double) -> CGColor {
        NSColor(srgbRed: CGFloat(rgb.r), green: CGFloat(rgb.g), blue: CGFloat(rgb.b), alpha: CGFloat(alpha)).cgColor
    }

    /// 清空并重建全部图层；所有改动都在禁用隐式动画的事务里完成
    private func rebuild() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        root.sublayers = nil
        bands = []
        breath = nil
        motes = []
        builtSize = bounds.size
        guard let palette, bounds.width > 1, bounds.height > 1 else { return }
        let w = width, h = height

        // 三条斜向光带：两端透明、中间最亮
        let specs: [(MotionPalette.RGB, Double, Double, Double)] = [
            (palette.band, 0.15, 0.9 * w, -0.24),
            (palette.band, 0.11, 0.7 * w, 0.17),
            (palette.counter, 0.10, 0.55 * w, -0.10),
        ]
        for (rgb, alpha, bandWidth, rotation) in specs where Self.debugParts.isEmpty || Self.debugParts.contains("bands") {
            let band = CAGradientLayer()
            band.startPoint = CGPoint(x: 0, y: 0.5)
            band.endPoint = CGPoint(x: 1, y: 0.5)
            band.colors = [
                color(rgb, 0), color(rgb, alpha * 0.30), color(rgb, alpha), color(rgb, alpha * 0.30), color(rgb, 0),
            ]
            band.locations = [0, 0.3, 0.5, 0.7, 1]
            band.bounds = CGRect(x: 0, y: 0, width: bandWidth, height: bandHeight)
            band.position = CGPoint(x: bandWidth / 2, y: h / 2)
            band.transform = CATransform3DMakeRotation(rotation, 0, 0, 1)
            root.addSublayer(band)
            bands.append(band)
        }

        // 右侧呼吸星云：圆心偏右，左侧文字区落在半径之外。
        // 径向光晕用 CoreGraphics 预先画成小位图再线性放大：本机上 CAGradientLayer 的 .radial
        // 整层只显示第一个颜色、没有衰减（见 M2 实现记录），位图方案的结果是确定的。
        let glow = CALayer()
        glow.name = "glow"
        glow.contents = Self.radialGlowImage(color: palette.glow)
        glow.contentsGravity = .resize
        glow.magnificationFilter = .linear
        glow.minificationFilter = .linear
        let side = 0.95 * w
        glow.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        glow.position = CGPoint(x: 0.78 * w, y: 0.52 * h)
        if Self.debugParts.isEmpty || Self.debugParts.contains("glow") {
            root.addSublayer(glow)
            breath = glow
        }

        // 上浮微粒：颜色在三个主题色之间轮换
        let slots = [palette.band, palette.counter, palette.glow]
        for seed in moteSeeds where Self.debugParts.isEmpty || Self.debugParts.contains("motes") {
            let mote = CALayer()
            mote.bounds = CGRect(x: 0, y: 0, width: seed.diameter, height: seed.diameter)
            mote.cornerRadius = CGFloat(seed.diameter / 2)
            mote.backgroundColor = color(slots[seed.slot], 1)
            mote.position = CGPoint(x: seed.x * w, y: h)
            root.addSublayer(mote)
            motes.append((mote, seed))
        }

        if !paused { installAnimations() }
    }

    /// 径向光晕位图（256×256，预乘 alpha）：中心最亮，向外衰减到透明
    static func radialGlowImage(color: MotionPalette.RGB, size: Int = 256, peakAlpha: CGFloat = 0.17) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        func stop(_ alpha: CGFloat) -> CGColor {
            NSColor(srgbRed: CGFloat(color.r), green: CGFloat(color.g), blue: CGFloat(color.b), alpha: alpha).cgColor
        }
        guard let gradient = CGGradient(colorsSpace: space, colors: [stop(peakAlpha), stop(peakAlpha * 0.3), stop(0)] as CFArray, locations: [0, 0.55, 1]) else {
            return nil
        }
        let half = CGFloat(size) / 2
        context.drawRadialGradient(
            gradient, startCenter: CGPoint(x: half, y: half), startRadius: 0,
            endCenter: CGPoint(x: half, y: half), endRadius: half, options: []
        )
        return context.makeImage()
    }

    // MARK: - 动画

    /// 安装全部循环动画；周期随流速缩放（流速 1 = 设计基准）
    private func installAnimations() {
        guard palette != nil, bounds.width > 1, bounds.height > 1 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let w = width, h = height

        // 光带匀速横穿画面；两端透明，循环跳回起点时不可见
        for (band, plan) in zip(bands, Self.bandPlans) {
            let outside = band.bounds.width / 2
            let drift = CABasicAnimation(keyPath: "position.x")
            if plan.forward {
                drift.fromValue = -outside
                drift.toValue = w + outside
            } else {
                drift.fromValue = w + outside
                drift.toValue = -outside
            }
            drift.duration = plan.period / speed
            drift.timeOffset = plan.phase * plan.period / speed
            drift.repeatCount = .infinity
            band.add(drift, forKey: "drift")
        }

        if let breath {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 0.45
            pulse.toValue = 1.0
            pulse.duration = 9 / speed
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breath.add(pulse, forKey: "pulse")
            let sway = CABasicAnimation(keyPath: "position.x")
            sway.fromValue = 0.76 * w
            sway.toValue = 0.80 * w
            sway.duration = 13 / speed
            sway.autoreverses = true
            sway.repeatCount = .infinity
            sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breath.add(sway, forKey: "sway")
        }

        for entry in motes {
            let period = entry.seed.period / speed
            let rise = CABasicAnimation(keyPath: "position.y")
            rise.fromValue = -8.0
            rise.toValue = h + 8.0
            rise.duration = period
            rise.timeOffset = entry.seed.phase * period
            rise.repeatCount = .infinity
            entry.layer.add(rise, forKey: "rise")
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 0.55, 0.55, 0]
            fade.keyTimes = [0, 0.12, 0.85, 1]
            fade.duration = period
            fade.timeOffset = entry.seed.phase * period
            fade.repeatCount = .infinity
            entry.layer.add(fade, forKey: "fade")
        }
    }
}
