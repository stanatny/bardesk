import SwiftUI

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

    var body: some View {
        let d = RateFormatter.string(down), u = RateFormatter.string(up)
        VStack(alignment: .leading, spacing: height * 0.06) {
            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("▼").font(.system(size: rateFontSize * 0.45, weight: .bold)).foregroundColor(Theme.netDown)
                    Text(d.value).font(Theme.number(rateFontSize)).glow(Theme.netDown)
                    Text(d.unit).font(Theme.mono(rateFontSize * 0.47)).foregroundColor(Theme.textMuted)
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("▲").font(.system(size: rateFontSize * 0.4, weight: .bold)).foregroundColor(Theme.netUp)
                    Text(u.value).font(Theme.number(rateFontSize * 0.95)).glow(Theme.netUp)
                    Text(u.unit).font(Theme.mono(rateFontSize * 0.45)).foregroundColor(Theme.netUp.opacity(0.8))
                }
            }
            NetworkLanes(down: down, up: up, history: history)
                .frame(height: height * 0.66)
        }
    }
}

/// 车道光点 + 波形
struct NetworkLanes: View {
    let down: Double
    let up: Double
    let history: [Double]

    /// 速率低于 50 KB/s 视为空闲：不驱动动画，避免持续重绘
    private var isActive: Bool { down + up > 50_000 }

    var body: some View {
        TimelineView(.animation(minimumInterval: isActive ? 0.25 : 1.0, paused: !isActive)) { timeline in
            let t = isActive ? timeline.date.timeIntervalSinceReferenceDate : 0
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let laneYs: [CGFloat] = [h * 0.08, h * 0.33, h * 0.58]
                ZStack(alignment: .topLeading) {
                    ForEach(laneYs, id: \.self) { y in
                        Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: w, y: y)) }
                            .stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [2, 6]))
                    }
                    dots(laneY: laneYs[0], count: 8, density: density(for: down), t: t, w: w, color: Theme.netDown, r: 3.2, speed: 60)
                    dots(laneY: laneYs[1], count: 7, density: density(for: down), t: t, w: w, color: Theme.netDown, r: 3.0, speed: 45)
                    dots(laneY: laneYs[2], count: 3, density: density(for: up) * 0.6, t: t, w: w, color: Theme.netUp, r: 2.4, speed: -30)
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

    private func density(for bytes: Double) -> Double {
        let mb = bytes / 1_048_576
        return min(max(0.15 + 0.35 * log2(1 + mb), 0.15), 1.0)
    }

    private func dots(laneY: CGFloat, count: Int, density: Double, t: TimeInterval, w: CGFloat, color: Color, r: CGFloat, speed: Double) -> some View {
        let visible = max(1, Int(Double(count) * density))
        let spacing = w / CGFloat(visible)
        let offset = CGFloat((t * speed).truncatingRemainder(dividingBy: Double(w)))
        return ForEach(0..<visible, id: \.self) { i in
            let x = (CGFloat(i) * spacing + offset).truncatingRemainder(dividingBy: w)
            Circle()
                .fill(color)
                .frame(width: r * 2, height: r * 2)
                .shadow(color: color.opacity(0.8), radius: r)
                .position(x: x, y: laneY)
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
