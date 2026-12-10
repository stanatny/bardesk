import SwiftUI

// MARK: - v0.2.0 皮肤 A 新增组件（几何与配色严格对齐 design/v0.2/dial-v2.js 与 docs/assets/design/v0.2/01、03）
// 全部使用原生 Shape / Path 绘制，零 Canvas、零逐格阴影；每个组件按显示量预量化后遵循 Equatable。

/// 皮肤 A · v0.2.0 组件配色
enum DialV2Palette {
    static let green = Color(red: 0.451, green: 0.894, blue: 0.725)     // #73e4b9
    static let yellow = Color(red: 1.000, green: 0.808, blue: 0.447)    // #ffce72
    static let red = Color(red: 1.000, green: 0.565, blue: 0.541)       // #ff908a
    static let cyan = Color(red: 0.369, green: 0.894, blue: 0.965)      // #5ee4f6
    static let sky = Color(red: 0.494, green: 0.788, blue: 0.910)       // #7ec9e8
    static let orange = Color(red: 1.000, green: 0.722, blue: 0.471)    // #ffb878
    static let violet = Color(red: 0.788, green: 0.655, blue: 1.000)    // #c9a7ff
    static let faceFill = Color(red: 0.078, green: 0.110, blue: 0.180).opacity(0.72)
    static let faceStroke = Color(red: 0.447, green: 0.529, blue: 0.624).opacity(0.28)
    static let track = Color(red: 0.220, green: 0.275, blue: 0.376)     // rgba(56,70,96,·)
    static let tickMajor = Color(red: 0.769, green: 0.827, blue: 0.902) // #c4d3e6
    static let tickMinor = Color(red: 0.337, green: 0.416, blue: 0.522) // #566a85
    static let needle = Color.white
    static let label = Color(red: 0.714, green: 0.780, blue: 0.871)     // #b6c7de
    static let labelDim = Color(red: 0.439, green: 0.514, blue: 0.620)  // #70839e

    /// 负载着色：< 60% 绿，60–85% 黄，≥ 85% 红
    static func load(_ percent: Double) -> Color {
        let p = max(0, min(100, percent))
        if p >= 85 { return red }
        if p >= 60 { return yellow }
        return green
    }

    /// 温度着色：< 65°C 绿，65–85°C 黄，≥ 85°C 红
    static func temperature(_ celsius: Double) -> Color {
        if celsius >= 85 { return red }
        if celsius >= 65 { return yellow }
        return green
    }

    /// 电量着色：> 40% 绿，20–40% 黄，≤ 20% 红
    static func battery(_ percent: Int) -> Color {
        if percent <= 20 { return red }
        if percent <= 40 { return yellow }
        return green
    }

    /// 功耗着色（合并态右弧）：≥ 75 W 红，≥ 45 W 黄，其余紫
    static func powerTone(_ watts: Double) -> Color {
        if watts >= 75 { return red }
        if watts >= 45 { return yellow }
        return violet
    }

    /// 功耗着色（独立瓦特表）：≥ 70 W 红，≥ 45 W 黄，其余橙
    static func powerGauge(_ watts: Double) -> Color {
        if watts >= 70 { return red }
        if watts >= 45 { return yellow }
        return orange
    }
}

/// 设计稿坐标系到实际矩形的等比映射（设计稿 300×220；角度 0° 指向正上方、顺时针递增）
struct DialDesignSpace {
    let k: CGFloat
    let ox: CGFloat
    let oy: CGFloat

    init(size: CGSize) {
        let base = CGSize(width: 300.0, height: 220.0)
        k = max(0.01, min(size.width / base.width, size.height / base.height))
        ox = (size.width - base.width * k) / 2
        oy = (size.height - base.height * k) / 2
    }

    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: ox + CGFloat(x) * k, y: oy + CGFloat(y) * k)
    }

    /// 设计稿极坐标：deg = 0 指向正上方，顺时针为正
    func polar(_ cx: Double, _ cy: Double, _ radius: Double, _ deg: Double) -> CGPoint {
        let rad = deg * .pi / 180
        return point(cx + radius * sin(rad), cy - radius * cos(rad))
    }

    func len(_ value: Double) -> CGFloat { CGFloat(value) * k }

    /// 设计稿字号换算；表内微型注记下限 11 px（与 v0.1.2 表盘注记一致）
    func font(_ designSize: Double, floor: CGFloat = 11) -> CGFloat {
        max(floor, CGFloat(designSize) * k)
    }
}

/// 把若干设计稿图元合并为一条 Path，减少 Shape 实例数量。
/// Shape 需要 Sendable，而绘图闭包只在主线程绘制时调用，因此用受检容器包装。
struct DesignPath: Shape {
    private let draw: DrawClosure

    init(_ draw: @escaping (DialDesignSpace, inout Path) -> Void) {
        self.draw = DrawClosure(closure: draw)
    }

    func path(in rect: CGRect) -> Path {
        let space = DialDesignSpace(size: rect.size)
        var path = Path()
        draw.closure(space, &path)
        return path
    }
}

private struct DrawClosure: @unchecked Sendable {
    let closure: (DialDesignSpace, inout Path) -> Void
}

/// 按设计稿坐标放置的单行文字：x 为锚点（start / middle / end），y 为基线
struct DesignText: View {
    enum Anchor { case start, middle, end }

    let text: String
    let color: Color
    let size: CGSize
    let space: DialDesignSpace
    let x: Double
    let baseline: Double
    let anchor: Anchor
    var designSize: Double = 12
    var weight: Font.Weight = .medium
    var floor: CGFloat = 11
    var tracking: CGFloat = 0

    var body: some View {
        let fontSize = space.font(designSize, floor: floor)
        let px = space.point(x, baseline).x
        let centerY = space.point(x, baseline).y - fontSize * 0.36
        let (alignment, dx): (Alignment, CGFloat) = {
            switch anchor {
            case .start: return (.leading, px)
            case .middle: return (.center, px - size.width / 2)
            case .end: return (.trailing, px - size.width)
            }
        }()
        return Text(text)
            .font(SkinText.caption(fontSize, weight))
            .tracking(tracking * space.k)
            .foregroundColor(color)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(width: size.width, height: fontSize * 1.25, alignment: alignment)
            // ZStack 会把这个全宽子视图居中，需要按容器中心而不是子视图自身高度换算纵向偏移
            .offset(x: dx, y: centerY - size.height / 2)
    }
}

// MARK: 设计稿图元辅助

private func circleRect(_ s: DialDesignSpace, _ cx: Double, _ cy: Double, _ radius: Double) -> CGRect {
    let center = s.point(cx, cy)
    let r = max(0.5, s.len(radius))
    return CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
}

/// 设计稿圆弧（顺时针为正；负扫角自动改为逆时针）
private func addDesignArc(_ p: inout Path, _ s: DialDesignSpace, cx: Double, cy: Double, radius: Double, from: Double, to: Double) {
    guard abs(to - from) > 0.1 else { return }
    p.addArc(center: s.point(cx, cy), radius: max(0.5, s.len(radius)),
             startAngle: .degrees(from - 90), endAngle: .degrees(to - 90), clockwise: to < from)
}

private func addRadial(_ p: inout Path, _ s: DialDesignSpace, cx: Double, cy: Double, inner: Double, outer: Double, deg: Double) {
    p.move(to: s.polar(cx, cy, inner, deg))
    p.addLine(to: s.polar(cx, cy, outer, deg))
}

private func rectPath(_ s: DialDesignSpace, _ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
    let origin = s.point(x, y)
    return CGRect(x: origin.x, y: origin.y, width: s.len(width), height: s.len(height))
}

/// 设计稿五叶风扇叶轮（二次贝塞尔叶片）
private func addFanBlades(_ p: inout Path, _ s: DialDesignSpace, cx: Double, fcy: Double, far: Double, near: Double, startDeg: Double) {
    let center = s.point(cx, fcy)
    for blade in 0..<5 {
        let angle = startDeg + Double(blade) * 72
        p.move(to: center)
        p.addQuadCurve(to: s.polar(cx, fcy, near, angle + 42), control: s.polar(cx, fcy, far, angle))
        p.closeSubpath()
    }
}

private func clampRatio(_ value: Double) -> Double {
    value.isFinite ? max(0, min(1, value)) : 0
}

// MARK: - 图形处理器 GPU（270° 双轨同心环 + 中央 4×4 核心硅片阵列）

struct DialGPUView: View, Equatable {
    let devicePercent: Int      // 0...100
    let tilerPercent: Int
    let vramText: String
    let size: CGSize

    static func == (lhs: DialGPUView, rhs: DialGPUView) -> Bool {
        lhs.devicePercent == rhs.devicePercent && lhs.tilerPercent == rhs.tilerPercent
            && lhs.vramText == rhs.vramText
            && abs(lhs.size.width - rhs.size.width) < 0.5 && abs(lhs.size.height - rhs.size.height) < 0.5
    }

    var body: some View {
        let s = DialDesignSpace(size: size)
        let cx = 150.0, cy = 112.0, start = -135.0, sweep = 270.0
        let device = max(0, min(100, Double(devicePercent)))
        let tiler = max(0, min(100, Double(tilerPercent)))
        let deviceColor = DialV2Palette.load(device)
        let needleDeg = start + sweep * device / 100
        let lit = Int((16 * device / 100).rounded())
        let chip = 64.0
        let ox = cx - chip / 2, oy = cy - chip / 2
        let pad = 9.0, gap = 3.5
        let cell = (chip - pad * 2 - gap * 3) / 4

        ZStack {
            // 深海仪表面底
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx, cy, 90))
            }
            .fill(DialV2Palette.faceFill)
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx, cy, 90))
            }
            .stroke(DialV2Palette.faceStroke, lineWidth: max(0.8, s.len(0.9)))

            // 外圈 55 根精细刻度
            DesignPath { s, p in
                for i in 0..<55 where i % 9 == 0 {
                    addRadial(&p, s, cx: cx, cy: cy, inner: 85, outer: 93, deg: start + Double(i) * sweep / 54)
                }
            }
            .stroke(DialV2Palette.tickMajor, lineWidth: max(1, s.len(1.4)))
            DesignPath { s, p in
                for i in 0..<55 where i % 9 != 0 {
                    addRadial(&p, s, cx: cx, cy: cy, inner: 88, outer: 93, deg: start + Double(i) * sweep / 54)
                }
            }
            .stroke(DialV2Palette.tickMinor, lineWidth: max(0.8, s.len(0.9)))

            // 外环：Device / Renderer 总负载
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 76, from: start, to: start + sweep)
            }
            .stroke(DialV2Palette.track.opacity(0.68), lineWidth: max(1, s.len(8.5)))
            if device > 0 {
                DesignPath { s, p in
                    addDesignArc(&p, s, cx: cx, cy: cy, radius: 76, from: start, to: start + sweep * device / 100)
                }
                .stroke(deviceColor, style: StrokeStyle(lineWidth: max(1, s.len(8.5)), lineCap: .round))
            }

            // 内环：Tiler 几何管线负载
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 62, from: start, to: start + sweep)
            }
            .stroke(DialV2Palette.track.opacity(0.55), lineWidth: max(1, s.len(4.2)))
            if tiler > 0 {
                DesignPath { s, p in
                    addDesignArc(&p, s, cx: cx, cy: cy, radius: 62, from: start, to: start + sweep * tiler / 100)
                }
                .stroke(DialV2Palette.cyan, style: StrokeStyle(lineWidth: max(1, s.len(4.2)), lineCap: .round))
            }

            // 顶部外沿亮针 + 光点
            DesignPath { s, p in
                addRadial(&p, s, cx: cx, cy: cy, inner: 68, outer: 84, deg: needleDeg)
            }
            .stroke(DialV2Palette.needle, style: StrokeStyle(lineWidth: max(1.2, s.len(2.2)), lineCap: .round))
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx + 76 * sin(needleDeg * .pi / 180), cy - 76 * cos(needleDeg * .pi / 180), 3.2))
            }
            .fill(DialV2Palette.needle)

            // 中央芯片引脚
            DesignPath { s, p in
                for k in 0..<4 {
                    let off = 12.0 + Double(k) * 13
                    p.move(to: s.point(ox + off, oy - 5)); p.addLine(to: s.point(ox + off, oy))
                    p.move(to: s.point(ox + off, oy + chip)); p.addLine(to: s.point(ox + off, oy + chip + 5))
                    p.move(to: s.point(ox - 5, oy + off)); p.addLine(to: s.point(ox, oy + off))
                    p.move(to: s.point(ox + chip, oy + off)); p.addLine(to: s.point(ox + chip + 5, oy + off))
                }
            }
            .stroke(Color(red: 0.392, green: 0.478, blue: 0.600), lineWidth: max(0.8, s.len(1.5)))

            // 芯片封装
            DesignPath { s, p in
                p.addRoundedRect(in: rectPath(s, ox, oy, chip, chip), cornerSize: CGSize(width: s.len(8), height: s.len(8)))
            }
            .fill(Color(red: 0.090, green: 0.125, blue: 0.204))
            DesignPath { s, p in
                p.addRoundedRect(in: rectPath(s, ox, oy, chip, chip), cornerSize: CGSize(width: s.len(8), height: s.len(8)))
            }
            .stroke(Color(red: 0.647, green: 0.725, blue: 0.843).opacity(0.45), lineWidth: max(0.8, s.len(1.2)))

            // 4×4 发光核心阵列：未点亮 / 三档亮度
            DesignPath { s, p in
                for idx in lit..<16 {
                    let r = Double(idx / 4), c = Double(idx % 4)
                    p.addRoundedRect(in: rectPath(s, ox + pad + c * (cell + gap), oy + pad + r * (cell + gap), cell, cell), cornerSize: CGSize(width: s.len(1.8), height: s.len(1.8)))
                }
            }
            .fill(Color(red: 0.169, green: 0.216, blue: 0.314).opacity(0.85))
            ForEach(0..<3, id: \.self) { tone in
                let opacity = 0.78 + Double(tone) * 0.08
                DesignPath { s, p in
                    for idx in 0..<lit where idx % 3 == tone {
                        let r = Double(idx / 4), c = Double(idx % 4)
                        p.addRoundedRect(in: rectPath(s, ox + pad + c * (cell + gap), oy + pad + r * (cell + gap), cell, cell), cornerSize: CGSize(width: s.len(1.8), height: s.len(1.8)))
                    }
                }
                .fill(deviceColor.opacity(opacity))
            }

            // 底部开口双标签（避开 ±135° 刻度线）
            DesignText(text: "VRAM \(vramText)", color: DialV2Palette.label, size: size, space: s, x: cx, baseline: cy + 84, anchor: .middle, designSize: 12.5)
            DesignText(text: "0", color: DialV2Palette.labelDim, size: size, space: s, x: cx - 72, baseline: cy + 78, anchor: .end, designSize: 11)
            DesignText(text: "100", color: DialV2Palette.labelDim, size: size, space: s, x: cx + 72, baseline: cy + 78, anchor: .start, designSize: 11)
        }
        .frame(width: size.width, height: size.height)
    }
}

// MARK: - 电池（顶部标尺 + 圆角精密电池舱 + 10 格能量单元 + 充电徽章 + 健康度细条）

/// 电池十格能量格的换算：每格 10%，末格按余数部分填充。
/// v0.2.0-M1 里这里误写成 `min(10, percent) / 10`，10% 以上的电量都只亮一格；对照设计稿时发现，已改正。
enum BatteryLevelCells {
    static func split(percent: Int) -> (full: Int, partial: Double) {
        let level = max(0, min(100, percent))
        return (level / 10, Double(level % 10) / 10)
    }
}

struct DialBatteryView: View, Equatable {
    let percent: Int                 // 0...100
    let isCharging: Bool
    let isFull: Bool
    let isOnAC: Bool
    let hasBattery: Bool
    let healthPercent: Int?
    let healthText: String
    let size: CGSize

    static func == (lhs: DialBatteryView, rhs: DialBatteryView) -> Bool {
        lhs.percent == rhs.percent && lhs.isCharging == rhs.isCharging && lhs.isFull == rhs.isFull
            && lhs.isOnAC == rhs.isOnAC && lhs.hasBattery == rhs.hasBattery && lhs.healthPercent == rhs.healthPercent
            && lhs.healthText == rhs.healthText
            && abs(lhs.size.width - rhs.size.width) < 0.5 && abs(lhs.size.height - rhs.size.height) < 0.5
    }

    var body: some View {
        let s = DialDesignSpace(size: size)
        let cx = 150.0, cy = 104.0
        let bw = 186.0, bh = 86.0
        let bx = cx - bw / 2 - 4, by = cy - bh / 2
        let color = hasBattery ? DialV2Palette.battery(percent) : Color(red: 0.737, green: 0.957, blue: 0.522).opacity(0.55)
        let (fullCells, partial) = BatteryLevelCells.split(percent: percent)
        let cells = 10
        let padX = 11.0, padY = 12.0, gap = 4.5
        let cw = (bw - padX * 2 - gap * Double(cells - 1)) / Double(cells)
        let ch = bh - padY * 2

        ZStack {
            // 顶部标尺刻度与 0 / 50 / 100
            DesignPath { s, p in
                for i in 0...20 where i % 10 == 0 {
                    let x = bx + 10 + (bw - 20) * Double(i) / 20
                    p.move(to: s.point(x, by - 14)); p.addLine(to: s.point(x, by - 22))
                }
            }
            .stroke(Color(red: 0.710, green: 0.776, blue: 0.867), lineWidth: max(1, s.len(1.4)))
            DesignPath { s, p in
                for i in 0...20 where i % 10 != 0 {
                    let x = bx + 10 + (bw - 20) * Double(i) / 20
                    p.move(to: s.point(x, by - 14)); p.addLine(to: s.point(x, by - 18))
                }
            }
            .stroke(Color(red: 0.333, green: 0.408, blue: 0.510), lineWidth: max(0.8, s.len(1)))
            DesignText(text: "0%", color: DialV2Palette.labelDim, size: size, space: s, x: bx + 10, baseline: by - 27, anchor: .start, designSize: 11)
            DesignText(text: "50%", color: DialV2Palette.labelDim, size: size, space: s, x: bx + bw / 2, baseline: by - 27, anchor: .middle, designSize: 11)
            DesignText(text: "100%", color: DialV2Palette.labelDim, size: size, space: s, x: bx + bw - 10, baseline: by - 27, anchor: .end, designSize: 11)

            // 电池精密外壳 + 正极柱
            DesignPath { s, p in
                p.addRoundedRect(in: rectPath(s, bx, by, bw, bh), cornerSize: CGSize(width: s.len(14), height: s.len(14)))
            }
            .fill(Color(red: 0.086, green: 0.122, blue: 0.196).opacity(0.92))
            .overlay(
                DesignPath { s, p in
                    p.addRoundedRect(in: rectPath(s, bx, by, bw, bh), cornerSize: CGSize(width: s.len(14), height: s.len(14)))
                }
                .stroke(color.opacity(0.72), lineWidth: max(1.2, s.len(2)))
            )
            DesignPath { s, p in
                p.addRoundedRect(in: rectPath(s, bx + 4, by + 4, bw - 8, bh - 8), cornerSize: CGSize(width: s.len(10), height: s.len(10)))
            }
            .stroke(Color(red: 0.647, green: 0.737, blue: 0.855).opacity(0.18), lineWidth: max(0.7, s.len(0.9)))
            DesignPath { s, p in
                p.addRoundedRect(in: rectPath(s, bx + bw + 4, cy - 17, 9, 34), cornerSize: CGSize(width: s.len(4), height: s.len(4)))
            }
            .fill(Color(red: 0.086, green: 0.122, blue: 0.196).opacity(0.9))
            .overlay(
                DesignPath { s, p in
                    p.addRoundedRect(in: rectPath(s, bx + bw + 4, cy - 17, 9, 34), cornerSize: CGSize(width: s.len(4), height: s.len(4)))
                }
                .stroke(color.opacity(0.72), lineWidth: max(1, s.len(1.8)))
            )

            // 10 格分立能量单元（每格 10%，末格部分填充）
            DesignPath { s, p in
                for i in 0..<cells {
                    let x = bx + padX + Double(i) * (cw + gap)
                    p.addRoundedRect(in: rectPath(s, x, by + padY, cw, ch), cornerSize: CGSize(width: s.len(3), height: s.len(3)))
                }
            }
            .fill(Color(red: 0.137, green: 0.184, blue: 0.275))
            if hasBattery {
                DesignPath { s, p in
                    for i in 0..<fullCells {
                        let x = bx + padX + Double(i) * (cw + gap)
                        p.addRoundedRect(in: rectPath(s, x, by + padY, cw, ch), cornerSize: CGSize(width: s.len(3), height: s.len(3)))
                    }
                }
                .fill(color.opacity(0.92))
                DesignPath { s, p in
                    for i in 0..<fullCells {
                        let x = bx + padX + Double(i) * (cw + gap)
                        p.addRoundedRect(in: rectPath(s, x, by + padY, cw, 3), cornerSize: CGSize(width: s.len(1.5), height: s.len(1.5)))
                    }
                }
                .fill(Color(red: 0.937, green: 1.0, blue: 0.973).opacity(0.55))
                if partial > 0.05 {
                    let ph = ch * partial
                    DesignPath { s, p in
                        let x = bx + padX + Double(fullCells) * (cw + gap)
                        p.addRoundedRect(in: rectPath(s, x, by + padY + ch - ph, cw, ph), cornerSize: CGSize(width: s.len(2.5), height: s.len(2.5)))
                    }
                    .fill(color.opacity(0.58))
                }
            }

            // 中央徽章：充电闪电 / 已充满对勾 / 无内置电池插头
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx - 4, cy, 17))
            }
            .fill(Color(red: 0.071, green: 0.102, blue: 0.165).opacity(0.92))
            .overlay(
                DesignPath { s, p in
                    p.addEllipse(in: circleRect(s, cx - 4, cy, 17))
                }
                .stroke(color, lineWidth: max(1, s.len(1.5)))
            )
            if hasBattery {
                if isCharging && !isFull {
                    DesignPath { s, p in
                        p.move(to: s.point(cx - 2, cy - 10))
                        p.addLine(to: s.point(cx - 10, cy + 1))
                        p.addLine(to: s.point(cx - 3.5, cy + 1))
                        p.addLine(to: s.point(cx - 6, cy + 10))
                        p.addLine(to: s.point(cx + 3, cy - 1.5))
                        p.addLine(to: s.point(cx - 3.5, cy - 1.5))
                        p.closeSubpath()
                    }
                    .fill(Color(red: 0.914, green: 1.0, blue: 0.965))
                } else if isFull || isOnAC {
                    // 外接电源且已充满：对勾
                    DesignPath { s, p in
                        p.move(to: s.point(cx - 10, cy))
                        p.addLine(to: s.point(cx - 5, cy + 5))
                        p.addLine(to: s.point(cx + 4, cy - 5))
                    }
                    .stroke(Color(red: 0.914, green: 1.0, blue: 0.965), style: StrokeStyle(lineWidth: max(1.4, s.len(2.4)), lineCap: .round, lineJoin: .round))
                }
            } else {
                // 无内置电池：外接电源插头
                DesignPath { s, p in
                    p.move(to: s.point(cx - 9, cy + 1)); p.addLine(to: s.point(cx + 1, cy + 1))
                    p.move(to: s.point(cx - 4, cy + 1)); p.addLine(to: s.point(cx - 4, cy + 8))
                    p.move(to: s.point(cx - 7, cy - 8)); p.addLine(to: s.point(cx - 7, cy - 3))
                    p.move(to: s.point(cx - 1, cy - 8)); p.addLine(to: s.point(cx - 1, cy - 3))
                    p.addRoundedRect(in: rectPath(s, cx - 10, cy - 3, 12, 5), cornerSize: CGSize(width: s.len(2), height: s.len(2)))
                }
                .stroke(Color(red: 0.914, green: 1.0, blue: 0.965), style: StrokeStyle(lineWidth: max(1.2, s.len(1.8)), lineCap: .round, lineJoin: .round))
            }

            // 下方健康度细条
            if hasBattery, let healthPercent {
                DesignText(text: healthText, color: Color(red: 0.612, green: 0.690, blue: 0.796), size: size, space: s, x: bx + 2, baseline: by + bh + 28, anchor: .start, designSize: 12)
                let barX = bx + 78, barW = bw - 78
                DesignPath { s, p in
                    p.addRoundedRect(in: rectPath(s, barX, by + bh + 21, barW, 5), cornerSize: CGSize(width: s.len(2.5), height: s.len(2.5)))
                }
                .fill(Color(red: 0.149, green: 0.200, blue: 0.290))
                DesignPath { s, p in
                    let fill = barW * Double(max(0, min(100, healthPercent))) / 100
                    p.addRoundedRect(in: rectPath(s, barX, by + bh + 21, fill, 5), cornerSize: CGSize(width: s.len(2.5), height: s.len(2.5)))
                }
                .fill(Color(red: 0.494, green: 0.788, blue: 0.910))
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

// MARK: - 功耗与温度（合并单格：左右对称双 130° 半圆航空表 + 中央风扇涡轮）

struct DialThermalPowerView: View, Equatable {
    let tempCelsius: Double?
    let watts: Double?
    let history: [Double]
    let historyLabel: String
    let peakText: String
    let pastLabel: String
    let nowLabel: String
    let rpm: Int?
    let maxRpm: Int?
    let statusText: String
    let statusColor: Color
    let size: CGSize

    private static let muted = Color(red: 0.439, green: 0.514, blue: 0.620)

    static func == (lhs: DialThermalPowerView, rhs: DialThermalPowerView) -> Bool {
        lhs.tempCelsius == rhs.tempCelsius && lhs.watts == rhs.watts && lhs.history == rhs.history
            && lhs.historyLabel == rhs.historyLabel && lhs.peakText == rhs.peakText
            && lhs.pastLabel == rhs.pastLabel && lhs.nowLabel == rhs.nowLabel && lhs.rpm == rhs.rpm
            && lhs.maxRpm == rhs.maxRpm && lhs.statusText == rhs.statusText && lhs.statusColor == rhs.statusColor
            && abs(lhs.size.width - rhs.size.width) < 0.5 && abs(lhs.size.height - rhs.size.height) < 0.5
    }

    var body: some View {
        VStack(spacing: 2) {
            gauge
            historyChart
                .frame(height: max(1, size.height * 0.28 - 2))
        }
        .frame(width: size.width, height: size.height)
    }

    private var historyChart: some View {
        let color = watts.map { DialV2Palette.powerTone($0) } ?? Self.muted
        let values = Array(history.suffix(30))
        let ceiling = max(30, ceil((values.max() ?? 0) / 30) * 30)
        let labelSize = min(14, max(11, size.width / 26))
        return VStack(spacing: 3) {
            HStack(spacing: 4) {
                Text(historyLabel).lineLimit(1)
                Spacer(minLength: 4)
                Text(peakText).lineLimit(1)
            }
            .font(SkinText.caption(labelSize, .medium))
            .foregroundColor(DialV2Palette.label)
            ZStack(alignment: .bottom) {
                Rectangle().fill(DialV2Palette.track.opacity(0.55)).frame(height: 1)
                PowerHistorySparkline(values: values, ceiling: ceiling, closesArea: true)
                    .fill(LinearGradient(colors: [color.opacity(0.3), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                PowerHistorySparkline(values: values, ceiling: ceiling)
                    .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            HStack {
                Text(pastLabel)
                Spacer()
                Text(nowLabel)
            }
            .font(SkinText.caption(labelSize, .medium))
            .foregroundColor(DialV2Palette.labelDim)
        }
        .padding(.horizontal, max(8, size.width * 0.08))
    }

    private var gauge: some View {
        let size = CGSize(width: self.size.width, height: max(1, self.size.height * 0.72))
        let s = DialDesignSpace(size: size)
        let cx = 150.0, cy = 114.0
        let tempColor = tempCelsius.map { DialV2Palette.temperature($0) } ?? Self.muted
        let powerColor = watts.map { DialV2Palette.powerTone($0) } ?? Self.muted
        let tempRatio = tempCelsius.map { clampRatio(($0 - 20) / 85) } ?? 0
        let powerRatio = watts.map { clampRatio($0 / 90) } ?? 0
        // 左半圆：温度弧（底左 -155° → 顶左 -25°）；右半圆：功耗弧（底右 155° → 顶右 25°）
        let tempStart = -155.0, tempEnd = -25.0
        let powerStart = 155.0, powerEnd = 25.0
        let tempTip = tempStart + (tempEnd - tempStart) * tempRatio
        let powerCurrent = powerStart - (powerStart - powerEnd) * powerRatio
        let fanRatio: Double = {
            guard let rpm, let maxRpm, maxRpm > 0 else { return 0 }
            return clampRatio(Double(rpm) / Double(maxRpm))
        }()
        let fanCenterY = cy - 6

        return ZStack {
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx, cy, 88))
            }
            .fill(DialV2Palette.faceFill)
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx, cy, 88))
            }
            .stroke(DialV2Palette.faceStroke, lineWidth: max(0.8, s.len(0.9)))

            // 温度弧（左）
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 74, from: tempStart, to: tempEnd)
            }
            .stroke(DialV2Palette.track.opacity(0.7), lineWidth: max(1, s.len(9)))
            if tempRatio > 0 {
                DesignPath { s, p in
                    addDesignArc(&p, s, cx: cx, cy: cy, radius: 74, from: tempStart, to: tempTip)
                }
                .stroke(tempColor, lineWidth: max(1, s.len(9)))
            }
            DesignPath { s, p in
                for i in 0..<17 {
                    let major = i % 4 == 0
                    addRadial(&p, s, cx: cx, cy: cy, inner: major ? 83 : 86, outer: 91, deg: tempStart + Double(i) * (tempEnd - tempStart) / 16)
                }
            }
            .stroke(DialV2Palette.tickMinor, lineWidth: max(0.8, s.len(0.9)))
            DesignPath { s, p in
                for i in stride(from: 0, to: 17, by: 4) {
                    addRadial(&p, s, cx: cx, cy: cy, inner: 83, outer: 91, deg: tempStart + Double(i) * (tempEnd - tempStart) / 16)
                }
            }
            .stroke(DialV2Palette.tickMajor, lineWidth: max(1, s.len(1.3)))
            DesignPath { s, p in
                addRadial(&p, s, cx: cx, cy: cy, inner: 67, outer: 81, deg: tempTip)
            }
            .stroke(DialV2Palette.needle, style: StrokeStyle(lineWidth: max(1.1, s.len(2)), lineCap: .round))

            // 功耗弧（右，逆时针向上扫）
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 74, from: powerEnd, to: powerStart)
            }
            .stroke(DialV2Palette.track.opacity(0.7), lineWidth: max(1, s.len(9)))
            if powerRatio > 0 {
                DesignPath { s, p in
                    addDesignArc(&p, s, cx: cx, cy: cy, radius: 74, from: powerCurrent, to: powerStart)
                }
                .stroke(powerColor, lineWidth: max(1, s.len(9)))
            }
            DesignPath { s, p in
                for i in 0..<17 {
                    let major = i % 4 == 0
                    addRadial(&p, s, cx: cx, cy: cy, inner: major ? 83 : 86, outer: 91, deg: powerStart - Double(i) * (powerStart - powerEnd) / 16)
                }
            }
            .stroke(DialV2Palette.tickMinor, lineWidth: max(0.8, s.len(0.9)))
            DesignPath { s, p in
                for i in stride(from: 0, to: 17, by: 4) {
                    addRadial(&p, s, cx: cx, cy: cy, inner: 83, outer: 91, deg: powerStart - Double(i) * (powerStart - powerEnd) / 16)
                }
            }
            .stroke(DialV2Palette.tickMajor, lineWidth: max(1, s.len(1.3)))
            DesignPath { s, p in
                addRadial(&p, s, cx: cx, cy: cy, inner: 67, outer: 81, deg: powerCurrent)
            }
            .stroke(DialV2Palette.needle, style: StrokeStyle(lineWidth: max(1.1, s.len(2)), lineCap: .round))

            // 顶部左右符号标识（居中开口内）
            DesignText(text: "°C", color: tempColor, size: size, space: s, x: cx - 20, baseline: cy - 83, anchor: .end, designSize: 12, weight: .semibold)
            DesignText(text: "W", color: powerColor, size: size, space: s, x: cx + 20, baseline: cy - 83, anchor: .start, designSize: 12, weight: .semibold)

            // 中央风扇叶轮 + 转速环
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx, cy, 42))
            }
            .fill(Color(red: 0.071, green: 0.102, blue: 0.165).opacity(0.95))
            .overlay(
                DesignPath { s, p in
                    p.addEllipse(in: circleRect(s, cx, cy, 42))
                }
                .stroke(Color(red: 0.569, green: 0.659, blue: 0.776).opacity(0.28), lineWidth: max(0.8, s.len(1)))
            )
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 38, from: -135, to: 135)
            }
            .stroke(Color(red: 0.255, green: 0.314, blue: 0.416).opacity(0.5), lineWidth: max(1, s.len(3)))
            if fanRatio > 0 {
                DesignPath { s, p in
                    addDesignArc(&p, s, cx: cx, cy: cy, radius: 38, from: -135, to: -135 + 270 * fanRatio)
                }
                .stroke(DialV2Palette.sky, style: StrokeStyle(lineWidth: max(1, s.len(3)), lineCap: .round))
            }
            DesignPath { s, p in
                addFanBlades(&p, s, cx: cx, fcy: fanCenterY, far: 15, near: 10, startDeg: -18)
            }
            .fill(Color(red: 0.608, green: 0.761, blue: 0.875).opacity(0.82))
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx, fanCenterY, 3.6))
            }
            .fill(Color(red: 0.094, green: 0.129, blue: 0.208))
            .overlay(
                DesignPath { s, p in
                    p.addEllipse(in: circleRect(s, cx, fanCenterY, 3.6))
                }
                .stroke(Color(red: 0.831, green: 0.910, blue: 0.984), lineWidth: max(0.8, s.len(1.3)))
            )
            DesignText(text: rpm.map(String.init) ?? "—", color: Color(red: 0.847, green: 0.906, blue: 0.973), size: size, space: s, x: cx, baseline: cy + 23, anchor: .middle, designSize: 12.5, weight: .semibold)
            DesignText(text: "RPM", color: Color(red: 0.514, green: 0.596, blue: 0.710), size: size, space: s, x: cx, baseline: cy + 35, anchor: .middle, designSize: 9)

            // 底部刻度说明与热压力标识
            DesignText(text: "20°", color: DialV2Palette.labelDim, size: size, space: s, x: cx - 48, baseline: cy + 91, anchor: .end, designSize: 10.5)
            DesignText(text: statusText, color: statusColor, size: size, space: s, x: cx, baseline: cy + 87, anchor: .middle, designSize: 10.5, tracking: 1.2)
            DesignText(text: "0W", color: DialV2Palette.labelDim, size: size, space: s, x: cx + 48, baseline: cy + 91, anchor: .start, designSize: 10.5)
        }
        .frame(width: size.width, height: size.height)
    }
}

// MARK: - 整机功耗（独立格：180° 瓦特表 + 30 秒功耗走势微图）

struct DialPowerView: View, Equatable {
    let watts: Double?
    /// 最近 30 秒、每格 1 秒的功耗（W）
    let history: [Double]
    let size: CGSize

    static func == (lhs: DialPowerView, rhs: DialPowerView) -> Bool {
        lhs.watts == rhs.watts && lhs.history == rhs.history
            && abs(lhs.size.width - rhs.size.width) < 0.5 && abs(lhs.size.height - rhs.size.height) < 0.5
    }

    var body: some View {
        let s = DialDesignSpace(size: size)
        let cx = 150.0, cy = 126.0, start = -90.0, sweep = 180.0, maxWatts = 90.0
        let ratio = watts.map { clampRatio($0 / maxWatts) } ?? 0
        let color = watts.map { DialV2Palette.powerGauge($0) } ?? Color(red: 0.439, green: 0.514, blue: 0.620)
        let needleDeg = start + sweep * ratio
        // 走势微图区域：满量程 60 W
        let x0 = 36.0, x1 = 264.0, y0 = 152.0, y1 = 192.0, chartMax = 60.0
        let values = history.isEmpty ? Array(repeating: 0, count: 30) : history

        ZStack {
            // 刻度
            DesignPath { s, p in
                for i in 0...36 {
                    let major = i % 6 == 0
                    addRadial(&p, s, cx: cx, cy: cy, inner: major ? 86 : 90, outer: 96, deg: start + Double(i) * sweep / 36)
                }
            }
            .stroke(DialV2Palette.tickMinor, lineWidth: max(0.8, s.len(0.9)))
            DesignPath { s, p in
                for i in stride(from: 0, through: 36, by: 6) {
                    addRadial(&p, s, cx: cx, cy: cy, inner: 86, outer: 96, deg: start + Double(i) * sweep / 36)
                }
            }
            .stroke(DialV2Palette.tickMajor, lineWidth: max(1, s.len(1.4)))

            // 瓦特表弧
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 76, from: start, to: start + sweep)
            }
            .stroke(DialV2Palette.track.opacity(0.68), lineWidth: max(1, s.len(10)))
            if ratio > 0 {
                DesignPath { s, p in
                    addDesignArc(&p, s, cx: cx, cy: cy, radius: 76, from: start, to: start + sweep * ratio)
                }
                .stroke(color, lineWidth: max(1, s.len(10)))
            }
            // 分段阈值提示弧（60% / 85%）
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 65, from: start + sweep * 0.60, to: start + sweep * 0.85)
            }
            .stroke(DialV2Palette.yellow.opacity(0.32), lineWidth: max(1, s.len(2)))
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 65, from: start + sweep * 0.85, to: start + sweep)
            }
            .stroke(DialV2Palette.red.opacity(0.40), lineWidth: max(1, s.len(2)))

            // 指针与轴点
            DesignPath { s, p in
                addRadial(&p, s, cx: cx, cy: cy, inner: -6, outer: 82, deg: needleDeg)
            }
            .stroke(Color(red: 1.0, green: 0.961, blue: 0.922), style: StrokeStyle(lineWidth: max(1.2, s.len(2.4)), lineCap: .round))
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx, cy, 6.5))
            }
            .fill(Color(red: 0.137, green: 0.165, blue: 0.239))
            .overlay(
                DesignPath { s, p in
                    p.addEllipse(in: circleRect(s, cx, cy, 6.5))
                }
                .stroke(color, lineWidth: max(1, s.len(2)))
            )
            DesignText(text: "0W", color: DialV2Palette.labelDim, size: size, space: s, x: cx - 88, baseline: cy + 14, anchor: .middle, designSize: 11)
            DesignText(text: "45W", color: DialV2Palette.labelDim, size: size, space: s, x: cx, baseline: cy - 102, anchor: .middle, designSize: 11)
            DesignText(text: "90W", color: DialV2Palette.labelDim, size: size, space: s, x: cx + 88, baseline: cy + 14, anchor: .middle, designSize: 11)

            // 30 秒走势微图：基线 + 面积 + 折线
            DesignPath { s, p in
                p.move(to: s.point(x0, y1)); p.addLine(to: s.point(x1, y1))
            }
            .stroke(Color(red: 0.706, green: 0.784, blue: 0.902).opacity(0.22), lineWidth: max(0.7, s.len(0.9)))
            DesignPath { s, p in
                addHistoryLine(&p, s, values: values, x0: x0, x1: x1, yTop: y0, yBottom: y1, ceiling: chartMax)
                p.addLine(to: s.point(x1, y1))
                p.addLine(to: s.point(x0, y1))
                p.closeSubpath()
            }
            .fill(
                LinearGradient(colors: [color.opacity(0.35), color.opacity(0.02)], startPoint: .top, endPoint: .bottom)
            )
            DesignPath { s, p in
                addHistoryLine(&p, s, values: values, x0: x0, x1: x1, yTop: y0, yBottom: y1, ceiling: chartMax)
            }
            .stroke(color, style: StrokeStyle(lineWidth: max(1, s.len(1.9)), lineCap: .round, lineJoin: .round))
            DesignText(text: "−30 s", color: DialV2Palette.labelDim, size: size, space: s, x: x0, baseline: 206, anchor: .start, designSize: 10.5)
            DesignText(text: "NOW", color: DialV2Palette.labelDim, size: size, space: s, x: x1, baseline: 206, anchor: .end, designSize: 10.5)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// 功耗微图：复用单条 Path 画历史曲线，按可用矩形缩放，不创建逐帧计时器。
struct PowerHistorySparkline: Shape {
    let values: [Double]
    let ceiling: Double
    var closesArea = false

    func path(in rect: CGRect) -> Path {
        guard values.count >= 2, ceiling > 0 else { return Path() }
        var path = Path()
        let inset = min(1, rect.height / 2)
        let top = rect.minY + inset, bottom = rect.maxY - inset
        let step = rect.width / CGFloat(values.count - 1)
        for (index, value) in values.enumerated() {
            let point = CGPoint(x: rect.minX + CGFloat(index) * step, y: bottom - CGFloat(clampRatio(value / ceiling)) * (bottom - top))
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        if closesArea {
            path.addLine(to: CGPoint(x: rect.maxX, y: bottom))
            path.addLine(to: CGPoint(x: rect.minX, y: bottom))
            path.closeSubpath()
        }
        return path
    }
}

/// 在设计稿坐标里画一条等宽折线（history 旧 → 新）
private func addHistoryLine(_ p: inout Path, _ s: DialDesignSpace, values: [Double], x0: Double, x1: Double, yTop: Double, yBottom: Double, ceiling: Double) {
    guard values.count >= 2, ceiling > 0 else { return }
    let step = (x1 - x0) / Double(values.count - 1)
    for (i, value) in values.enumerated() {
        let x = x0 + Double(i) * step
        let y = yBottom - clampRatio(value / ceiling) * (yBottom - yTop)
        if i == 0 {
            p.move(to: s.point(x, y))
        } else {
            p.addLine(to: s.point(x, y))
        }
    }
}

// MARK: - 温度与风扇（独立格：270° 三色区 SoC 温控表 + 中央涡轮转速环）

struct DialThermalView: View, Equatable {
    let tempCelsius: Double?
    let peakCelsius: Double?
    let rpm: Int?
    let maxRpm: Int?
    let size: CGSize

    private static let muted = Color(red: 0.439, green: 0.514, blue: 0.620)

    static func == (lhs: DialThermalView, rhs: DialThermalView) -> Bool {
        lhs.tempCelsius == rhs.tempCelsius && lhs.peakCelsius == rhs.peakCelsius && lhs.rpm == rhs.rpm
            && lhs.maxRpm == rhs.maxRpm
            && abs(lhs.size.width - rhs.size.width) < 0.5 && abs(lhs.size.height - rhs.size.height) < 0.5
    }

    var body: some View {
        let s = DialDesignSpace(size: size)
        let cx = 150.0, cy = 112.0, start = -135.0, sweep = 270.0
        let tempColor = tempCelsius.map { DialV2Palette.temperature($0) } ?? Self.muted
        let tempRatio = tempCelsius.map { clampRatio(($0 - 20) / 85) } ?? 0
        let peakRatio = peakCelsius.map { clampRatio(($0 - 20) / 85) } ?? tempRatio
        let peakDeg = start + sweep * peakRatio
        let currentDeg = start + sweep * tempRatio
        let fanRatio: Double = {
            guard let rpm, let maxRpm, maxRpm > 0 else { return 0 }
            return clampRatio(Double(rpm) / Double(maxRpm))
        }()
        let fanCenterY = cy - 7

        ZStack {
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx, cy, 90))
            }
            .fill(DialV2Palette.faceFill)
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx, cy, 90))
            }
            .stroke(DialV2Palette.faceStroke, lineWidth: max(0.8, s.len(0.9)))

            // 外圈三段色区细弧（绿 / 黄 / 红）
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 85, from: start, to: start + sweep * 0.53)
            }
            .stroke(DialV2Palette.green.opacity(0.45), lineWidth: max(1, s.len(2.2)))
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 85, from: start + sweep * 0.53, to: start + sweep * 0.76)
            }
            .stroke(DialV2Palette.yellow.opacity(0.55), lineWidth: max(1, s.len(2.2)))
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 85, from: start + sweep * 0.76, to: start + sweep)
            }
            .stroke(DialV2Palette.red.opacity(0.65), lineWidth: max(1, s.len(2.2)))

            // 主温度弧
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 72, from: start, to: start + sweep)
            }
            .stroke(DialV2Palette.track.opacity(0.68), lineWidth: max(1, s.len(9.5)))
            if tempRatio > 0 {
                DesignPath { s, p in
                    addDesignArc(&p, s, cx: cx, cy: cy, radius: 72, from: start, to: currentDeg)
                }
                .stroke(tempColor, lineWidth: max(1, s.len(9.5)))
            }

            // 刻度
            DesignPath { s, p in
                for i in 0...36 {
                    let major = i % 6 == 0
                    addRadial(&p, s, cx: cx, cy: cy, inner: major ? 88 : 90, outer: 94, deg: start + Double(i) * sweep / 36)
                }
            }
            .stroke(DialV2Palette.tickMinor, lineWidth: max(0.8, s.len(0.9)))
            DesignPath { s, p in
                for i in stride(from: 0, through: 36, by: 6) {
                    addRadial(&p, s, cx: cx, cy: cy, inner: 88, outer: 94, deg: start + Double(i) * sweep / 36)
                }
            }
            .stroke(DialV2Palette.tickMajor, lineWidth: max(1, s.len(1.3)))

            // 峰值游标（黄）与当前均温亮针（白）
            DesignPath { s, p in
                addRadial(&p, s, cx: cx, cy: cy, inner: 65, outer: 81, deg: peakDeg)
            }
            .stroke(DialV2Palette.yellow, style: StrokeStyle(lineWidth: max(1, s.len(2)), lineCap: .round))
            DesignPath { s, p in
                addRadial(&p, s, cx: cx, cy: cy, inner: 64, outer: 83, deg: currentDeg)
            }
            .stroke(DialV2Palette.needle, style: StrokeStyle(lineWidth: max(1.2, s.len(2.4)), lineCap: .round))

            // 中央风扇核心
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx, cy, 46))
            }
            .fill(Color(red: 0.067, green: 0.094, blue: 0.157).opacity(0.95))
            .overlay(
                DesignPath { s, p in
                    p.addEllipse(in: circleRect(s, cx, cy, 46))
                }
                .stroke(Color(red: 0.569, green: 0.659, blue: 0.776).opacity(0.25), lineWidth: max(0.8, s.len(1)))
            )
            DesignPath { s, p in
                addDesignArc(&p, s, cx: cx, cy: cy, radius: 41, from: -135, to: 135)
            }
            .stroke(Color(red: 0.255, green: 0.314, blue: 0.416).opacity(0.5), lineWidth: max(1, s.len(3.2)))
            if fanRatio > 0 {
                DesignPath { s, p in
                    addDesignArc(&p, s, cx: cx, cy: cy, radius: 41, from: -135, to: -135 + 270 * fanRatio)
                }
                .stroke(DialV2Palette.sky, style: StrokeStyle(lineWidth: max(1, s.len(3.2)), lineCap: .round))
            }
            DesignPath { s, p in
                addFanBlades(&p, s, cx: cx, fcy: fanCenterY, far: 17, near: 11, startDeg: -10)
            }
            .fill(Color(red: 0.608, green: 0.761, blue: 0.875).opacity(0.86))
            DesignPath { s, p in
                p.addEllipse(in: circleRect(s, cx, fanCenterY, 4))
            }
            .fill(Color(red: 0.094, green: 0.129, blue: 0.208))
            .overlay(
                DesignPath { s, p in
                    p.addEllipse(in: circleRect(s, cx, fanCenterY, 4))
                }
                .stroke(Color(red: 0.831, green: 0.910, blue: 0.984), lineWidth: max(0.8, s.len(1.4)))
            )
            DesignText(text: rpm.map { "\($0) RPM" } ?? "—", color: Color(red: 0.812, green: 0.886, blue: 0.969), size: size, space: s, x: cx, baseline: cy + 25, anchor: .middle, designSize: 11.5, weight: .semibold)
            DesignText(text: "20°", color: DialV2Palette.labelDim, size: size, space: s, x: cx - 72, baseline: cy + 78, anchor: .end, designSize: 11)
            DesignText(text: "SoC", color: Color(red: 0.612, green: 0.690, blue: 0.796), size: size, space: s, x: cx, baseline: cy + 84, anchor: .middle, designSize: 11.5)
            DesignText(text: "105°", color: DialV2Palette.labelDim, size: size, space: s, x: cx + 72, baseline: cy + 78, anchor: .start, designSize: 11)
        }
        .frame(width: size.width, height: size.height)
    }
}

// MARK: - 双主值读数（58°C | 28.4W）

/// 皮肤 A 居中 DIN、皮肤 B 左对齐宽体的双读数行；按显示字符串比较 Equatable。
struct DualReadout: View, Equatable {
    let first: String
    let firstUnit: String
    let firstColor: Color
    let second: String
    let secondUnit: String
    let secondColor: Color
    let numberSize: CGFloat
    var matrixStyle: Bool = false
    var dividerColor: Color = Theme.text.opacity(0.22)
    var unitColor: Color = Theme.textMuted

    static func == (lhs: DualReadout, rhs: DualReadout) -> Bool {
        lhs.first == rhs.first && lhs.firstUnit == rhs.firstUnit && lhs.firstColor == rhs.firstColor
            && lhs.second == rhs.second && lhs.secondUnit == rhs.secondUnit && lhs.secondColor == rhs.secondColor
            && abs(lhs.numberSize - rhs.numberSize) < 0.25 && lhs.matrixStyle == rhs.matrixStyle
            && lhs.dividerColor == rhs.dividerColor && lhs.unitColor == rhs.unitColor
    }

    var body: some View {
        let font = matrixStyle ? SkinText.matrixNumber(numberSize) : SkinText.dialNumber(numberSize)
        let unitFont = SkinText.caption(max(14, numberSize * 0.32), .semibold)
        let unitGap = matrixStyle ? max(9, numberSize * 0.20) : max(4, numberSize * 0.10)
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(first)
                .font(font)
                .monospacedDigit()
                .tracking(matrixStyle ? -numberSize * 0.035 : -numberSize * 0.02)
                .glow(firstColor, radius: matrixStyle ? numberSize * 0.14 : numberSize * 0.22)
                .fixedSize(horizontal: true, vertical: false)
            Text(firstUnit)
                .font(unitFont)
                .foregroundColor(unitColor)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.leading, unitGap)
            Rectangle()
                .fill(dividerColor)
                .frame(width: 1, height: numberSize * 0.62)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.bottom] - numberSize * 0.12 }
                .padding(.horizontal, matrixStyle ? numberSize * 0.22 : numberSize * 0.16)
            Text(second)
                .font(font)
                .monospacedDigit()
                .tracking(matrixStyle ? -numberSize * 0.035 : -numberSize * 0.02)
                .glow(secondColor, radius: matrixStyle ? numberSize * 0.14 : numberSize * 0.22)
                .fixedSize(horizontal: true, vertical: false)
            Text(secondUnit)
                .font(unitFont)
                .foregroundColor(unitColor)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.leading, unitGap)
        }
        .lineLimit(1)
    }
}
