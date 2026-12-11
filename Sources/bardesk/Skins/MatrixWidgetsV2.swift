import SwiftUI

// MARK: - v0.2.0 皮肤 B 新增组件（几何与配色严格对齐 design/v0.2/matrix-v2.js 与 docs/assets/design/v0.2/02、04）
// 工业 LED 阵列全部用单条 Path 合并绘制（静态暗底 + 按色桶合并的点亮层），零逐格阴影。

extension MatrixPalette {
    static let cyan = Color(red: 0.494, green: 0.910, blue: 1.000)        // #7ee8ff
    static let unlitCpu = Color(red: 0.204, green: 0.227, blue: 0.196).opacity(0.82)
    static let unlitMem = Color(red: 0.278, green: 0.275, blue: 0.231).opacity(0.82)
    static let tray = Color(red: 0.149, green: 0.157, blue: 0.133).opacity(0.88)
    static let axis = Color(red: 0.651, green: 0.671, blue: 0.612)        // #a6ab9c
    static let gridLine = Color(red: 0.239, green: 0.259, blue: 0.239).opacity(0.88)
    static let barBody = Color(red: 0.581, green: 0.490, blue: 0.290).opacity(0.85)   // rgba(148,125,74,0.85)

    /// 温度着色：< 65°C 绿，65–85°C 黄，≥ 85°C 红
    static func temperatureColor(_ celsius: Double) -> Color {
        if celsius >= 85 { return red }
        if celsius >= 65 { return yellow }
        return green
    }

    /// 电量着色：≤ 20% 红，≤ 40% 黄，其余绿
    static func batteryColor(_ percent: Int) -> Color {
        if percent <= 20 { return red }
        if percent <= 40 { return yellow }
        return green
    }
}

/// 皮肤 B 设计稿坐标系到实际矩形的等比映射（设计稿 320×160）
struct MatrixDesignSpace {
    let k: CGFloat
    let ox: CGFloat
    let oy: CGFloat

    init(size: CGSize) {
        let base = CGSize(width: 320.0, height: 160.0)
        k = max(0.01, min(size.width / base.width, size.height / base.height))
        ox = (size.width - base.width * k) / 2
        oy = (size.height - base.height * k) / 2
    }

    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: ox + CGFloat(x) * k, y: oy + CGFloat(y) * k)
    }

    func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
        let origin = point(x, y)
        return CGRect(x: origin.x, y: origin.y, width: CGFloat(width) * k, height: CGFloat(height) * k)
    }

    /// 长度换算
    func len(_ value: Double) -> CGFloat { CGFloat(value) * k }

    /// 设计稿字号换算；表内微型注记下限 11 px，坐标轴与脚注由调用方指定 14 px 下限
    func font(_ designSize: Double, floor: CGFloat = 11) -> CGFloat {
        max(floor, CGFloat(designSize) * k)
    }
}

struct MatrixDesignPath: Shape {
    private let draw: MatrixDrawClosure

    init(_ draw: @escaping (MatrixDesignSpace, inout Path) -> Void) {
        self.draw = MatrixDrawClosure(closure: draw)
    }

    func path(in rect: CGRect) -> Path {
        let space = MatrixDesignSpace(size: rect.size)
        var path = Path()
        draw.closure(space, &path)
        return path
    }
}

/// Shape 需要 Sendable，而绘图闭包只在主线程绘制时调用，因此用受检容器包装
private struct MatrixDrawClosure: @unchecked Sendable {
    let closure: (MatrixDesignSpace, inout Path) -> Void
}

/// 按设计稿坐标放置的单行文字：x 为锚点（start / middle / end），y 为基线
struct MatrixDesignText: View {
    enum Anchor { case start, middle, end }

    let text: String
    let color: Color
    let size: CGSize
    let space: MatrixDesignSpace
    let x: Double
    let baseline: Double
    let anchor: Anchor
    var designSize: Double = 12.5
    var weight: Font.Weight = .medium
    var mono = true
    var floor: CGFloat = 11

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
            .font(mono ? SkinText.caption(fontSize, weight) : SkinText.zh(fontSize, weight))
            .foregroundColor(color)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(width: size.width, height: fontSize * 1.25, alignment: alignment)
            // ZStack 会把这个全宽子视图居中，需要按容器中心而不是子视图自身高度换算纵向偏移
            .offset(x: dx, y: centerY - size.height / 2)
    }
}

/// 在设计稿坐标里画一排等宽 LED 分段：返回需要点亮的前 lit 段与暗底段
private func addSegments(_ p: inout Path, _ s: MatrixDesignSpace, x: Double, y: Double, count: Int, segmentWidth: Double, gap: Double, height: Double, lit: Int, range: Range<Int>) {
    guard lit > 0 else { return }
    for i in range {
        guard i < lit else { break }
        p.addRect(s.rect(x + Double(i) * (segmentWidth + gap), y, segmentWidth, height))
    }
}

private func addSegmentBackdrop(_ p: inout Path, _ s: MatrixDesignSpace, x: Double, y: Double, count: Int, segmentWidth: Double, gap: Double, height: Double, from: Int) {
    for i in from..<count {
        p.addRect(s.rect(x + Double(i) * (segmentWidth + gap), y, segmentWidth, height))
    }
}

private func clampRatio(_ value: Double) -> Double {
    value.isFinite ? max(0, min(1, value)) : 0
}

// MARK: - 图形处理器 GPU（4×8 着色器计算瓦片矩阵 + RND / TLR 双管线 LED 条）

struct MatrixGPUView: View, Equatable {
    let devicePercent: Int
    let tilerPercent: Int
    let vramText: String
    let size: CGSize

    static func == (lhs: MatrixGPUView, rhs: MatrixGPUView) -> Bool {
        lhs.devicePercent == rhs.devicePercent && lhs.tilerPercent == rhs.tilerPercent
            && lhs.vramText == rhs.vramText
            && abs(lhs.size.width - rhs.size.width) < 0.5 && abs(lhs.size.height - rhs.size.height) < 0.5
    }

    var body: some View {
        let s = MatrixDesignSpace(size: size)
        let device = max(0, min(100, Double(devicePercent)))
        let color = MatrixPalette.loadColor(for: device / 100)
        let rows = 4, cols = 8
        let gap: Double = 4.5
        let cellW = (316.0 - Double(cols - 1) * gap) / Double(cols)
        let cellH = (88.0 - Double(rows - 1) * gap) / Double(rows)
        let lit = Int((32 * device / 100).rounded())

        ZStack {
            // 瓦片暗底 + 点亮层 + 亮帽
            MatrixDesignPath { s, p in
                for r in 0..<rows {
                    for c in 0..<cols {
                        p.addRect(s.rect(2 + Double(c) * (cellW + gap), 6 + Double(r) * (cellH + gap), cellW, cellH))
                    }
                }
            }
            .fill(MatrixPalette.unlitCpu)
            MatrixDesignPath { s, p in
                for idx in 0..<lit {
                    let r = Double(idx / cols), c = Double(idx % cols)
                    p.addRect(s.rect(2 + c * (cellW + gap), 6 + r * (cellH + gap), cellW, cellH))
                }
            }
            .fill(color)
            MatrixDesignPath { s, p in
                for idx in 0..<lit {
                    let c = Double(idx % cols), r = Double(idx / cols)
                    p.addRect(s.rect(2 + c * (cellW + gap), 6 + r * (cellH + gap), cellW, 2))
                }
            }
            .fill(Color.white.opacity(0.28))

            // 底部双管线细分条：RND（渲染）与 TLR（瓦片）
            miniBar(y: 106, label: "RND", percent: Int(device), color: color, axisColor: MatrixPalette.axis)
            miniBar(y: 123, label: "TLR", percent: max(0, min(100, tilerPercent)), color: MatrixPalette.cyan, axisColor: MatrixPalette.axis)

            // 舞台很小时（如 8 列窄格）省略装饰性脚注，避免与 RND / TLR 标签挤在一起
            if s.k >= 0.75 {
                MatrixDesignText(text: "SHADERS", color: MatrixPalette.axis, size: size, space: s, x: 2, baseline: 157, anchor: .start, designSize: 13.5, floor: 14)
            }
            MatrixDesignText(text: "VRAM \(vramText)", color: MatrixPalette.axis, size: size, space: s, x: 318, baseline: 157, anchor: .end, designSize: 13.5, floor: 14)
        }
        .frame(width: size.width, height: size.height)
    }

    /// 22 格细分条：左标签、中段条、右百分比
    private func miniBar(y: Double, label: String, percent: Int, color: Color, axisColor: Color) -> some View {
        let segments = 22
        let gap = 2.4
        let width = (242.0 - Double(segments - 1) * gap) / Double(segments)
        let lit = Int((Double(segments) * Double(percent) / 100).rounded())
        let space = MatrixDesignSpace(size: size)
        return ZStack {
            MatrixDesignPath { s, p in
                addSegmentBackdrop(&p, s, x: 38, y: y, count: segments, segmentWidth: width, gap: gap, height: 9.5, from: 0)
            }
            .fill(MatrixPalette.unlitCpu)
            MatrixDesignPath { s, p in
                addSegments(&p, s, x: 38, y: y, count: segments, segmentWidth: width, gap: gap, height: 9.5, lit: lit, range: 0..<segments)
            }
            .fill(color)
            MatrixDesignText(text: label, color: axisColor, size: size, space: space, x: 2, baseline: y + 9, anchor: .start, designSize: 11.5)
            MatrixDesignText(text: "\(percent)%", color: color, size: size, space: space, x: 318, baseline: y + 9, anchor: .end, designSize: 11.5, weight: .semibold)
        }
    }
}

// MARK: - 电池（工业外框 + 16 根竖直 LED 电量条 + 像素闪电 + 健康度底条）

struct MatrixBatteryView: View, Equatable {
    let percent: Int
    let isCharging: Bool
    let isFull: Bool
    let isOnAC: Bool
    let hasBattery: Bool
    let healthPercent: Int?
    let healthText: String
    let size: CGSize

    static func == (lhs: MatrixBatteryView, rhs: MatrixBatteryView) -> Bool {
        lhs.percent == rhs.percent && lhs.isCharging == rhs.isCharging && lhs.isFull == rhs.isFull
            && lhs.isOnAC == rhs.isOnAC && lhs.hasBattery == rhs.hasBattery && lhs.healthPercent == rhs.healthPercent
            && lhs.healthText == rhs.healthText
            && abs(lhs.size.width - rhs.size.width) < 0.5 && abs(lhs.size.height - rhs.size.height) < 0.5
    }

    var body: some View {
        let s = MatrixDesignSpace(size: size)
        let bx = 2.0, by = 18.0, bw = 298.0, bh = 88.0
        let color = hasBattery ? MatrixPalette.batteryColor(percent) : MatrixPalette.green.opacity(0.55)
        let segments = 16
        let pad = 9.0, gap = 3.6
        let segW = (bw - pad * 2 - Double(segments - 1) * gap) / Double(segments)
        let lit = hasBattery ? Int((Double(segments) * Double(max(0, min(100, percent))) / 100).rounded()) : 0
        let badgeX = bx + bw - 34, badgeY = by + bh / 2

        ZStack {
            // 顶部工业硬朗直角外框 + 右侧正极端子块
            MatrixDesignPath { s, p in
                p.addRect(s.rect(bx, by, bw, bh))
            }
            .fill(MatrixPalette.tray)
            .overlay(
                MatrixDesignPath { s, p in
                    p.addRect(s.rect(bx, by, bw, bh))
                }
                .stroke(color.opacity(0.65), lineWidth: max(1, s.len(2)))
            )
            MatrixDesignPath { s, p in
                p.addRect(s.rect(bx + bw + 3, by + 24, 13, 40))
            }
            .fill(color.opacity(0.72))

            // 16 根竖直 LED 电量条
            MatrixDesignPath { s, p in
                for i in 0..<segments {
                    p.addRect(s.rect(bx + pad + Double(i) * (segW + gap), by + pad, segW, bh - pad * 2))
                }
            }
            .fill(MatrixPalette.unlitMem)
            MatrixDesignPath { s, p in
                addSegments(&p, s, x: bx + pad, y: by + pad, count: segments, segmentWidth: segW, gap: gap, height: bh - pad * 2, lit: lit, range: 0..<segments)
            }
            .fill(color)
            MatrixDesignPath { s, p in
                addSegments(&p, s, x: bx + pad, y: by + pad, count: segments, segmentWidth: segW, gap: gap, height: 3, lit: lit, range: 0..<segments)
            }
            .fill(Color.white.opacity(0.32))

            // 右中暗底徽章：像素闪电（充电）/ 对勾（已充满）/ 插头（无内置电池）
            MatrixDesignPath { s, p in
                p.addRect(s.rect(badgeX - 17, badgeY - 20, 34, 40))
            }
            .fill(Color(red: 0.078, green: 0.090, blue: 0.075).opacity(0.92))
            .overlay(
                MatrixDesignPath { s, p in
                    p.addRect(s.rect(badgeX - 17, badgeY - 20, 34, 40))
                }
                .stroke(color, lineWidth: max(1, s.len(1.5)))
            )
            if hasBattery {
                if isCharging && !isFull {
                    MatrixDesignPath { s, p in
                        for (r, row) in MatrixBatteryView.bolt.enumerated() {
                            for (c, ch) in row.enumerated() where ch == "1" {
                                p.addRect(s.rect(badgeX - 10 + Double(c) * 4, badgeY - 12 + Double(r) * 4, 3.3, 3.3))
                            }
                        }
                    }
                    .fill(Color(red: 0.953, green: 1.0, blue: 0.941))
                } else if isFull || isOnAC {
                    MatrixDesignPath { s, p in
                        p.move(to: s.point(badgeX - 8, badgeY))
                        p.addLine(to: s.point(badgeX - 3, badgeY + 5))
                        p.addLine(to: s.point(badgeX + 8, badgeY - 5))
                    }
                    .stroke(Color(red: 0.953, green: 1.0, blue: 0.941), style: StrokeStyle(lineWidth: max(1.4, s.len(2.4)), lineCap: .round, lineJoin: .round))
                }
            } else {
                MatrixDesignPath { s, p in
                    p.move(to: s.point(badgeX - 9, badgeY + 1)); p.addLine(to: s.point(badgeX + 1, badgeY + 1))
                    p.move(to: s.point(badgeX - 4, badgeY + 1)); p.addLine(to: s.point(badgeX - 4, badgeY + 8))
                    p.move(to: s.point(badgeX - 7, badgeY - 8)); p.addLine(to: s.point(badgeX - 7, badgeY - 3))
                    p.move(to: s.point(badgeX - 1, badgeY - 8)); p.addLine(to: s.point(badgeX - 1, badgeY - 3))
                    p.addRect(s.rect(badgeX - 10, badgeY - 3, 12, 5))
                }
                .stroke(Color(red: 0.953, green: 1.0, blue: 0.941), style: StrokeStyle(lineWidth: max(1.2, s.len(1.8)), lineCap: .round, lineJoin: .round))
            }

            // 健康度像素细条（20 格青色）
            if hasBattery, let healthPercent {
                MatrixDesignText(text: healthText, color: MatrixPalette.axis, size: size, space: s, x: 2, baseline: 131, anchor: .start, designSize: 12.5, mono: false, floor: 12)
                let hSegments = 20, hGap = 2.2, hW = (214.0 - Double(hSegments - 1) * hGap) / Double(hSegments)
                let hLit = Int((Double(hSegments) * Double(max(0, min(100, healthPercent))) / 100).rounded())
                MatrixDesignPath { s, p in
                    addSegmentBackdrop(&p, s, x: 104, y: 122, count: hSegments, segmentWidth: hW, gap: hGap, height: 8, from: 0)
                }
                .fill(MatrixPalette.unlitCpu)
                MatrixDesignPath { s, p in
                    addSegments(&p, s, x: 104, y: 122, count: hSegments, segmentWidth: hW, gap: hGap, height: 8, lit: hLit, range: 0..<hSegments)
                }
                .fill(MatrixPalette.cyan)
            }

            MatrixDesignText(text: "0%", color: MatrixPalette.axis, size: size, space: s, x: 2, baseline: 157, anchor: .start, designSize: 14, floor: 14)
            MatrixDesignText(text: "50%", color: MatrixPalette.axis, size: size, space: s, x: 158, baseline: 157, anchor: .middle, designSize: 14, floor: 14)
            MatrixDesignText(text: "100%", color: MatrixPalette.axis, size: size, space: s, x: 318, baseline: 157, anchor: .end, designSize: 14, floor: 14)
        }
        .frame(width: size.width, height: size.height)
    }

    /// 像素闪电字模
    private static let bolt = [
        "..11.",
        ".11..",
        "11111",
        "..11.",
        ".11..",
        "11...",
    ]
}

// MARK: - 功耗与温度（合并单格：温度 / 风扇 LED 条 + 30 秒功耗走势）

struct MatrixThermalPowerView: View, Equatable {
    let tempCelsius: Double?
    let tempText: String
    let watts: Double?
    let history: [Double]
    let historyLabel: String
    let peakText: String
    let pastLabel: String
    let nowLabel: String
    let rpm: Int?
    let maxRpm: Int?
    let rpmText: String
    let tempLabel: String
    let fanLabel: String
    let statusText: String
    let statusColor: Color
    let size: CGSize

    static func == (lhs: MatrixThermalPowerView, rhs: MatrixThermalPowerView) -> Bool {
        lhs.tempCelsius == rhs.tempCelsius && lhs.tempText == rhs.tempText && lhs.watts == rhs.watts
            && lhs.history == rhs.history && lhs.historyLabel == rhs.historyLabel && lhs.peakText == rhs.peakText
            && lhs.pastLabel == rhs.pastLabel && lhs.nowLabel == rhs.nowLabel
            && lhs.rpm == rhs.rpm && lhs.maxRpm == rhs.maxRpm
            && lhs.rpmText == rhs.rpmText && lhs.tempLabel == rhs.tempLabel
            && lhs.fanLabel == rhs.fanLabel && lhs.statusText == rhs.statusText && lhs.statusColor == rhs.statusColor
            && abs(lhs.size.width - rhs.size.width) < 0.5 && abs(lhs.size.height - rhs.size.height) < 0.5
    }

    var body: some View {
        let s = MatrixDesignSpace(size: size)
        let tempColor = tempCelsius.map { MatrixPalette.temperatureColor($0) } ?? MatrixPalette.axis
        let wattsValue = watts ?? 0
        let powerColor: Color = watts == nil ? MatrixPalette.axis : (wattsValue >= 70 ? MatrixPalette.red : (wattsValue >= 45 ? MatrixPalette.yellow : MatrixPalette.netAccent))
        let fanRatio: Double = {
            guard let rpm, let maxRpm, maxRpm > 0 else { return 0 }
            return clampRatio(Double(rpm) / Double(maxRpm))
        }()

        let values = Array(history.suffix(30))
        let chartTop = 109.0, chartBottom = 139.0
        let ceiling = max(30, ceil((values.max() ?? 0) / 30) * 30)
        let count = max(1, values.count)
        let gap = 2.4
        let barWidth = (316.0 - Double(count - 1) * gap) / Double(count)

        ZStack {
            strip(labelY: 14, barY: 22, barHeight: 16,
                  title: s.k < 0.8 ? statusText : tempLabel, value: tempText, valueColor: tempColor,
                  titleColor: s.k < 0.8 ? statusColor : nil,
                  ratio: tempCelsius.map { clampRatio(($0 - 20) / 85) } ?? 0,
                  lit: tempCelsius.map { Int((24 * clampRatio(($0 - 20) / 85)).rounded()) } ?? 0, graded: true)
            // 窄格把热压力并入温度行标题，避免字号下限导致它与风扇读数重叠。
            if s.k >= 0.8 {
                MatrixDesignText(text: statusText, color: statusColor, size: size, space: s, x: 318, baseline: 49, anchor: .end, designSize: 11.5, mono: false, floor: 11)
            }
            strip(labelY: 65, barY: 72, barHeight: 12,
                  title: fanLabel, value: rpmText, valueColor: MatrixPalette.cyan,
                  ratio: fanRatio, lit: rpm == nil ? 0 : Int((24 * fanRatio).rounded()), graded: false, solid: MatrixPalette.cyan)

            // 原实时功耗条改为 30 秒柱形走势，当前瓦数只保留在格子下方的大读数中。
            MatrixDesignText(text: historyLabel, color: MatrixPalette.axis, size: size, space: s, x: 2, baseline: 102, anchor: .start, designSize: 11.5, mono: false, floor: 11)
            MatrixDesignText(text: peakText, color: powerColor, size: size, space: s, x: 318, baseline: 102, anchor: .end, designSize: 11.5, floor: 11)
            MatrixDesignPath { s, p in
                p.move(to: s.point(2, chartBottom)); p.addLine(to: s.point(318, chartBottom))
            }
            .stroke(MatrixPalette.gridLine, lineWidth: max(0.8, s.len(0.8)))
            MatrixDesignPath { s, p in
                for (index, value) in values.enumerated() {
                    let height = max(1, clampRatio(value / ceiling) * (chartBottom - chartTop))
                    p.addRect(s.rect(2 + Double(index) * (barWidth + gap), chartBottom - height, barWidth, height))
                }
            }
            .fill(MatrixPalette.barBody)
            MatrixDesignPath { s, p in
                for (index, value) in values.enumerated() where value > 0 {
                    let height = max(1, clampRatio(value / ceiling) * (chartBottom - chartTop))
                    p.addRect(s.rect(2 + Double(index) * (barWidth + gap), chartBottom - height, barWidth, min(2, height)))
                }
            }
            .fill(powerColor)
            MatrixDesignText(text: pastLabel, color: MatrixPalette.axis, size: size, space: s, x: 2, baseline: 157, anchor: .start, designSize: 12, floor: 11)
            MatrixDesignText(text: nowLabel, color: MatrixPalette.axis, size: size, space: s, x: 318, baseline: 157, anchor: .end, designSize: 12, mono: false, floor: 11)
        }
        .frame(width: size.width, height: size.height)
    }

    /// 24 格监控条：左标题、右读数、分段 LED（渐变色区或单色）
    private func strip(labelY: Double, barY: Double, barHeight: Double, title: String, value: String, valueColor: Color,
                       titleColor: Color? = nil, ratio: Double, lit: Int, graded: Bool, solid: Color? = nil) -> some View {
        let space = MatrixDesignSpace(size: size)
        let segments = 24, gap = 2.6
        let width = (316.0 - Double(segments - 1) * gap) / Double(segments)
        return ZStack {
            MatrixDesignPath { s, p in
                addSegmentBackdrop(&p, s, x: 2, y: barY, count: segments, segmentWidth: width, gap: gap, height: barHeight, from: 0)
            }
            .fill(MatrixPalette.unlitCpu)
            if graded {
                MatrixDesignPath { s, p in
                    addSegments(&p, s, x: 2, y: barY, count: segments, segmentWidth: width, gap: gap, height: barHeight, lit: min(lit, 13), range: 0..<13)
                }
                .fill(MatrixPalette.green)
                MatrixDesignPath { s, p in
                    addSegments(&p, s, x: 2, y: barY, count: segments, segmentWidth: width, gap: gap, height: barHeight, lit: min(lit, 19), range: 13..<19)
                }
                .fill(MatrixPalette.yellow)
                MatrixDesignPath { s, p in
                    addSegments(&p, s, x: 2, y: barY, count: segments, segmentWidth: width, gap: gap, height: barHeight, lit: lit, range: 19..<24)
                }
                .fill(MatrixPalette.red)
            } else {
                MatrixDesignPath { s, p in
                    addSegments(&p, s, x: 2, y: barY, count: segments, segmentWidth: width, gap: gap, height: barHeight, lit: lit, range: 0..<segments)
                }
                .fill(solid ?? valueColor)
            }
            // 点亮段顶部亮帽
            MatrixDesignPath { s, p in
                addSegments(&p, s, x: 2, y: barY, count: segments, segmentWidth: width, gap: gap, height: 2, lit: lit, range: 0..<segments)
            }
            .fill(Color.white.opacity(0.25))
            MatrixDesignText(text: title, color: titleColor ?? MatrixPalette.axis, size: size, space: space, x: 2, baseline: labelY, anchor: .start, designSize: 12.5, mono: false, floor: 12)
            MatrixDesignText(text: value, color: valueColor, size: size, space: space, x: 318, baseline: labelY, anchor: .end, designSize: 12.5, weight: .semibold, floor: 12)
        }
    }
}

// MARK: - 整机功耗（独立格：30 柱琥珀色功耗直方图）

struct MatrixPowerView: View, Equatable {
    let watts: Double?
    /// 最近 30 秒、每格 1 秒的功耗（W）
    let history: [Double]
    let sourceText: String
    let pastLabel: String
    let nowLabel: String
    let size: CGSize

    static func == (lhs: MatrixPowerView, rhs: MatrixPowerView) -> Bool {
        lhs.watts == rhs.watts && lhs.history == rhs.history && lhs.sourceText == rhs.sourceText
            && lhs.pastLabel == rhs.pastLabel && lhs.nowLabel == rhs.nowLabel
            && abs(lhs.size.width - rhs.size.width) < 0.5 && abs(lhs.size.height - rhs.size.height) < 0.5
    }

    var body: some View {
        let s = MatrixDesignSpace(size: size)
        let top = 26.0, bottom = 136.0, maxWatts = 60.0
        let values = history.isEmpty ? Array(repeating: 0, count: 30) : history
        let count = values.count
        let gap = 2.6
        let barW = (316.0 - Double(count - 1) * gap) / Double(count)

        ZStack {
            MatrixDesignPath { s, p in
                for i in 0..<4 {
                    let y = top + (bottom - top) * Double(i) / 3
                    p.move(to: s.point(2, y)); p.addLine(to: s.point(318, y))
                }
            }
            .stroke(MatrixPalette.gridLine, lineWidth: 1)
            // 柱体（最新柱高亮）与柱顶亮帽
            MatrixDesignPath { s, p in
                for (i, value) in values.enumerated() where i != count - 1 {
                    let h = max(4, clampRatio(value / maxWatts) * (bottom - top))
                    p.addRect(s.rect(2 + Double(i) * (barW + gap), bottom - h, barW, h))
                }
            }
            .fill(MatrixPalette.barBody)
            MatrixDesignPath { s, p in
                for (i, value) in values.enumerated() where i != count - 1 && value > 0 {
                    let h = max(4, clampRatio(value / maxWatts) * (bottom - top))
                    p.addRect(s.rect(2 + Double(i) * (barW + gap), bottom - h, barW, 2.4))
                }
            }
            .fill(MatrixPalette.yellow)
            if let last = values.last {
                let h = max(4, clampRatio(last / maxWatts) * (bottom - top))
                MatrixDesignPath { s, p in
                    p.addRect(s.rect(2 + Double(count - 1) * (barW + gap), bottom - h, barW, h))
                }
                .fill(MatrixPalette.yellow)
            }
            MatrixDesignText(text: sourceText, color: MatrixPalette.yellow, size: size, space: s, x: 2, baseline: 14, anchor: .start, designSize: 13.5, weight: .semibold, mono: false, floor: 13)
            MatrixDesignText(text: "MAX 60 W", color: MatrixPalette.axis, size: size, space: s, x: 318, baseline: 14, anchor: .end, designSize: 13, floor: 13)
            MatrixDesignText(text: pastLabel, color: MatrixPalette.axis, size: size, space: s, x: 2, baseline: 157, anchor: .start, designSize: 14, floor: 14)
            MatrixDesignText(text: nowLabel, color: MatrixPalette.axis, size: size, space: s, x: 318, baseline: 157, anchor: .end, designSize: 14, mono: false, floor: 14)
        }
        .frame(width: size.width, height: size.height)
    }
}

// MARK: - 温度与风扇（独立格：6 路芯片分区温控矩阵）

struct MatrixThermalView: View, Equatable {
    let channels: [ThermalChannel]
    let rpm: Int?
    let maxRpm: Int?
    let size: CGSize

    static func == (lhs: MatrixThermalView, rhs: MatrixThermalView) -> Bool {
        lhs.channels == rhs.channels && lhs.rpm == rhs.rpm && lhs.maxRpm == rhs.maxRpm
            && abs(lhs.size.width - rhs.size.width) < 0.5 && abs(lhs.size.height - rhs.size.height) < 0.5
    }

    var body: some View {
        let s = MatrixDesignSpace(size: size)
        let showFan = rpm != nil
        let rows = channels.count + (showFan ? 1 : 0)
        let step = 21.5
        let top = rows > 0 ? 10 + max(0, (126 - Double(rows) * step) / 2) : 10
        let segments = 18, gap = 2.6
        let width = (212.0 - Double(segments - 1) * gap) / Double(segments)
        let fanRatio: Double = {
            guard let rpm, let maxRpm, maxRpm > 0 else { return 0 }
            return clampRatio(Double(rpm) / Double(maxRpm))
        }()

        ZStack {
            // 暗底：温度行 + 风扇行
            MatrixDesignPath { s, p in
                for r in 0..<rows {
                    for i in 0..<segments {
                        p.addRect(s.rect(54 + Double(i) * (width + gap), top + Double(r) * step, width, 12.5))
                    }
                }
            }
            .fill(MatrixPalette.unlitCpu)
            // 温度行：渐变色区（绿 / 黄 / 红）
            ForEach(Array(channels.enumerated()), id: \.offset) { index, channel in
                let lit = max(1, Int((Double(segments) * clampRatio((channel.celsius - 20) / 85)).rounded()))
                let y = top + Double(index) * step
                MatrixDesignPath { s, p in
                    addSegments(&p, s, x: 54, y: y, count: segments, segmentWidth: width, gap: gap, height: 12.5, lit: min(lit, 10), range: 0..<10)
                }
                .fill(MatrixPalette.green)
                MatrixDesignPath { s, p in
                    addSegments(&p, s, x: 54, y: y, count: segments, segmentWidth: width, gap: gap, height: 12.5, lit: min(lit, 14), range: 10..<14)
                }
                .fill(MatrixPalette.yellow)
                MatrixDesignPath { s, p in
                    addSegments(&p, s, x: 54, y: y, count: segments, segmentWidth: width, gap: gap, height: 12.5, lit: lit, range: 14..<18)
                }
                .fill(MatrixPalette.red)
                MatrixDesignText(text: channel.id, color: MatrixPalette.axis, size: size, space: s, x: 2, baseline: y + 10.5, anchor: .start, designSize: 12.5, floor: 12)
                MatrixDesignText(text: "\(Int(channel.celsius.rounded()))°", color: MatrixPalette.temperatureColor(channel.celsius), size: size, space: s, x: 318, baseline: y + 10.5, anchor: .end, designSize: 12.5, weight: .semibold, floor: 12)
            }
            if let rpm {
                let y = top + Double(channels.count) * step
                let lit = max(1, Int((Double(segments) * fanRatio).rounded()))
                MatrixDesignPath { s, p in
                    addSegments(&p, s, x: 54, y: y, count: segments, segmentWidth: width, gap: gap, height: 12.5, lit: lit, range: 0..<segments)
                }
                .fill(MatrixPalette.cyan)
                MatrixDesignText(text: "FAN", color: MatrixPalette.axis, size: size, space: s, x: 2, baseline: y + 10.5, anchor: .start, designSize: 12.5, floor: 12)
                MatrixDesignText(text: "\(rpm)", color: MatrixPalette.cyan, size: size, space: s, x: 318, baseline: y + 10.5, anchor: .end, designSize: 12.5, weight: .semibold, floor: 12)
            }
            MatrixDesignText(text: "20°C", color: MatrixPalette.axis, size: size, space: s, x: 2, baseline: 157, anchor: .start, designSize: 13.5, floor: 14)
            MatrixDesignText(text: "60°C", color: MatrixPalette.axis, size: size, space: s, x: 160, baseline: 157, anchor: .middle, designSize: 13.5, floor: 14)
            MatrixDesignText(text: "105°C", color: MatrixPalette.axis, size: size, space: s, x: 318, baseline: 157, anchor: .end, designSize: 13.5, floor: 14)
        }
        .frame(width: size.width, height: size.height)
    }
}
