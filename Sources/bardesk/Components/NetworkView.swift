import SwiftUI
import AppKit

/// 速率格式化：自动选择单位
enum RateFormatter {
    static func string(_ bytesPerSec: Double) -> (value: String, unit: String) {
        let kb = bytesPerSec / 1024, mb = kb / 1024, gb = mb / 1024
        if gb >= 1 { return (String(format: "%.1f", gb), "GB/s") }
        if mb >= 1 { return (String(format: mb >= 100 ? "%.0f" : "%.1f", mb), "MB/s") }
        if kb >= 1 { return (String(format: "%.0f", kb), "KB/s") }
        return (String(format: "%.0f", bytesPerSec), "B/s")
    }
}

/// 网络：表头（下行左 / 上行右）+ 三条数据车道光点 + 30 秒波形（纯形状绘制，不使用 Canvas）
struct NetworkView: View {
    let down: Double
    let up: Double
    let history: [Double]
    let rateFontSize: CGFloat
    let height: CGFloat
    var tick: Date = Date()

    var inboundUnavailable: Bool = false

    var body: some View {
        let d = RateFormatter.string(down), u = RateFormatter.string(up)
        VStack(alignment: .leading, spacing: height * 0.06) {
            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("▼").font(.system(size: rateFontSize * 0.45, weight: .bold)).foregroundColor(inboundUnavailable ? Theme.textMuted : Theme.netDown)
                    if inboundUnavailable {
                        // 系统/驱动不上报入站计数：显示占位而不是误导性的 0
                        Text("—").font(Theme.number(rateFontSize)).foregroundColor(Theme.textMuted)
                    } else {
                        Text(d.value).font(Theme.number(rateFontSize)).glow(Theme.netDown)
                        Text(d.unit).font(Theme.mono(rateFontSize * 0.47)).foregroundColor(Theme.textMuted)
                    }
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("▲").font(.system(size: rateFontSize * 0.4, weight: .bold)).foregroundColor(Theme.netUp)
                    Text(u.value).font(Theme.number(rateFontSize * 0.95)).glow(Theme.netUp)
                    Text(u.unit).font(Theme.mono(rateFontSize * 0.45)).foregroundColor(Theme.netUp.opacity(0.8))
                }
            }
            NetworkLanes(down: inboundUnavailable ? 0 : down, up: up, history: inboundUnavailable ? [] : history, tick: tick, showDown: !inboundUnavailable)
                .frame(height: height * 0.66)
        }
        .padding(.horizontal, 10)
    }
}

/// 车道光点 + 波形。
/// 光点由指标节拍（每秒一次的 date）驱动：位置随时间线性推进，用隐式动画在两次节拍间平滑插值；
/// 不使用 TimelineView，空闲时没有额外重绘。速度随速率大小变化；0 B/s 的车道不画点。
struct NetworkLanes: View {
    let down: Double
    let up: Double
    let history: [Double]
    var tick: Date = Date()
    var showDown = true

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let laneYs: [CGFloat] = [h * 0.08, h * 0.33, h * 0.58]
            ZStack(alignment: .topLeading) {
                ForEach(laneYs, id: \.self) { y in
                    Path { $0.move(to: CGPoint(x: 8, y: y)); $0.addLine(to: CGPoint(x: w - 8, y: y)) }
                        .stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [2, 6]))
                }
                if showDown {
                    DotsLane(rate: down, laneY: laneYs[0], count: 8, w: w, color: Theme.netDown, r: 3.2, baseSpeed: 42, tick: tick)
                    DotsLane(rate: down, laneY: laneYs[1], count: 7, w: w, color: Theme.netDown, r: 3.0, baseSpeed: 30, tick: tick)
                }
                DotsLane(rate: up, laneY: laneYs[2], count: 3, w: w, color: Theme.netUp, r: 2.4, baseSpeed: 22, tick: tick)
                let baseY = h * 1.0, waveTop = h * 0.68
                let maxV = max(history.max() ?? 1, 1)
                let points = history.enumerated().map { i, v in
                    CGPoint(x: w * CGFloat(i) / CGFloat(max(history.count - 1, 1)), y: baseY - CGFloat(v / maxV) * (baseY - waveTop))
                }
                if points.count >= 2 {
                    AreaShape(points: points, baseY: baseY)
                        .fill(LinearGradient(colors: [Theme.netDown.opacity(0.55), Theme.netDown.opacity(0.0)], startPoint: .init(x: 0, y: waveTop), endPoint: .init(x: 0, y: baseY)))
                    LineShape(points: points)
                        .stroke(Theme.netDown.opacity(0.5), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                    LineShape(points: points)
                        .stroke(Theme.netDown, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }
}

/// 一条车道上的光点：Core Animation 图层做无限位移动画，由窗口服务器合成，App 侧不重绘；
/// 速率变化只调整动画时长 / 显隐。
struct DotsLane: NSViewRepresentable {
    let rate: Double
    let laneY: CGFloat
    let count: Int
    let w: CGFloat
    let color: Color
    let r: CGFloat
    let baseSpeed: Double
    let tick: Date

    private var density: Double {
        guard rate > 0 else { return 0 }
        let mb = rate / 1_048_576
        return min(max(0.25 + 0.35 * log2(1 + mb), 0.25), 1.0)
    }

    func makeNSView(context: Context) -> DotLaneNSView { DotLaneNSView() }

    func updateNSView(_ view: DotLaneNSView, context: Context) {
        let visible = rate > 0 ? max(1, Int((Double(count) * density).rounded(.down))) : 0
        let speed = baseSpeed * (0.5 + density)
        view.configure(width: w, y: laneY, visible: visible, maxCount: count, color: NSColor(color), radius: r, speed: speed)
    }
}

final class DotLaneNSView: NSView {
    private var layers: [CALayer] = []
    private var appliedDuration: [Double] = []
    private var configuredCount = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(width: CGFloat, y: CGFloat, visible: Int, maxCount: Int, color: NSColor, radius: CGFloat, speed: Double) {
        guard width > 0, let host = layer else { return }
        if configuredCount != maxCount {
            layers.forEach { $0.removeFromSuperlayer() }
            layers = (0..<maxCount).map { _ in CALayer() }
            layers.forEach { host.addSublayer($0) }
            appliedDuration = Array(repeating: 0, count: maxCount)
            configuredCount = maxCount
        }
        let inset = radius * 2 + 4
        let lane = max(width - inset * 2, 1)
        let cg = color.cgColor
        for (i, dot) in layers.enumerated() {
            if i >= visible { dot.isHidden = true; continue }
            dot.isHidden = false
            dot.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
            dot.cornerRadius = radius
            dot.backgroundColor = cg
            dot.shadowColor = cg
            dot.shadowOpacity = 0.8
            dot.shadowRadius = radius
            dot.shadowOffset = .zero
            dot.position = CGPoint(x: inset, y: y)
            let duration = Double(lane / CGFloat(max(speed, 1)))
            // 仅在时长明显变化时重建动画，避免每秒重启动画
            if appliedDuration[i] == 0 || abs(duration - appliedDuration[i]) / appliedDuration[i] > 0.2 {
                dot.removeAnimation(forKey: "move")
                let anim = CABasicAnimation(keyPath: "position.x")
                anim.fromValue = inset
                anim.toValue = inset + lane
                anim.duration = max(duration, 0.5)
                anim.timeOffset = -anim.duration * Double(i) / Double(max(visible, 1))
                anim.repeatCount = .infinity
                anim.isRemovedOnCompletion = false
                dot.add(anim, forKey: "move")
                appliedDuration[i] = duration
            }
        }
    }
}

struct LineShape: Shape {
    let points: [CGPoint]
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (i, p) in points.enumerated() { if i == 0 { path.move(to: p) } else { path.addLine(to: p) } }
        return path
    }
}

struct AreaShape: Shape {
    let points: [CGPoint]
    let baseY: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = points.first, let last = points.last else { return path }
        path.move(to: CGPoint(x: first.x, y: baseY))
        for p in points { path.addLine(to: p) }
        path.addLine(to: CGPoint(x: last.x, y: baseY))
        path.closeSubpath()
        return path
    }
}
