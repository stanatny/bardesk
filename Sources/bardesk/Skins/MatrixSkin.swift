import SwiftUI

// MARK: - B · 点阵刻度：严格复刻 `matrix-compact.html` + `matrix-compact-aurora.png` / `matrix-regular-nebula.png` / `network-states.png`

/// 5×7 点阵数字字模（对齐 `matrix-compact.html` 锐利白点阵）
enum DotFont {
    static let glyphs: [Character: [String]] = [
        "0": ["11111", "10001", "10001", "10001", "10001", "10001", "11111"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["11111", "00001", "00001", "11111", "10000", "10000", "11111"],
        "3": ["11111", "00001", "00001", "11111", "00001", "00001", "11111"],
        "4": ["10001", "10001", "10001", "11111", "00001", "00001", "00001"],
        "5": ["11111", "10000", "10000", "11111", "00001", "00001", "11111"],
        "6": ["11111", "10000", "10000", "11111", "10001", "10001", "11111"],
        "7": ["11111", "00001", "00001", "00010", "00100", "00100", "00100"],
        "8": ["11111", "10001", "10001", "11111", "10001", "10001", "11111"],
        "9": ["11111", "10001", "10001", "11111", "00001", "00001", "11111"],
        ":": ["00000", "00000", "00100", "00000", "00100", "00000", "00000"],
    ]
}

/// 单 Path 绘制点阵时钟（对齐 `matrix-compact.html`：宽方点、无杂乱暗格、水平填满舞台）
private struct DotMatrixTextShape: Shape {
    let text: String

    func path(in rect: CGRect) -> Path {
        let chars = Array(text)
        guard !chars.isEmpty else { return Path() }
        // 对应设计稿 viewBox 248.5 × 68.5（5 列/字，冒号 2 列，间隔 1 列 → 总 26 列 × 7 行）
        let colCounts: [Int] = chars.map { $0 == ":" ? 2 : 5 }
        let totalCols = colCounts.reduce(0, +) + max(0, chars.count - 1)
        let pitchX = rect.width / CGFloat(max(totalCols, 1))
        let pitchY = rect.height / 7.0
        let pitch = min(pitchX, pitchY)
        let dot = max(2, pitch * 0.85)
        let totalH = 7.0 * pitch - (pitch - dot)
        let startX = rect.minX
        let startY = rect.minY + (rect.height - totalH) * 0.5

        var p = Path()
        var colCursor = 0
        for (idx, ch) in chars.enumerated() {
            let cols = colCounts[idx]
            if let rows = DotFont.glyphs[ch] {
                for r in 0..<min(7, rows.count) {
                    let rowChars = Array(rows[r])
                    if ch == ":" {
                        if rowChars.count > 2, rowChars[2] == "1" {
                            let x = startX + (CGFloat(colCursor) + 0.5) * pitch
                            let y = startY + CGFloat(r) * pitch
                            p.addRect(CGRect(x: x, y: y, width: dot, height: dot))
                        }
                    } else {
                        for c in 0..<cols where c < rowChars.count && rowChars[c] == "1" {
                            let x = startX + CGFloat(colCursor + c) * pitch
                            let y = startY + CGFloat(r) * pitch
                            p.addRect(CGRect(x: x, y: y, width: dot, height: dot))
                        }
                    }
                }
            }
            colCursor += cols + 1
        }
        return p
    }
}

/// 点阵时钟视图（按分钟 Equatable）
struct MatrixClock: View, Equatable {
    let hour: Int
    let minute: Int
    let color: Color

    static func == (lhs: MatrixClock, rhs: MatrixClock) -> Bool {
        lhs.hour == rhs.hour && lhs.minute == rhs.minute
    }

    var body: some View {
        DotMatrixTextShape(text: String(format: "%02d:%02d", hour, minute))
            .fill(color)
    }
}

/// 24 小时标尺刻度（97 根向上直立刻度，按已过/未到分 4 桶确保凌晨 00:xx 时未来刻度依然清晰锐利）
private struct Ruler24TicksShape: Shape {
    let elapsedTicks: Int
    enum Kind { case pastMajor, pastMinor, futureMajor, futureMinor }
    let kind: Kind

    func path(in rect: CGRect) -> Path {
        let totalTicks = 96
        let baseY = rect.maxY
        var p = Path()
        for i in 0...totalTicks {
            let past = i <= elapsedTicks
            let major = (i % 4 == 0)
            let match: Bool = {
                switch kind {
                case .pastMajor: return past && major
                case .pastMinor: return past && !major
                case .futureMajor: return !past && major
                case .futureMinor: return !past && !major
                }
            }()
            if !match { continue }
            let x = rect.minX + rect.width * CGFloat(i) / CGFloat(totalTicks)
            let h = rect.height * (major ? 0.96 : 0.48)
            p.move(to: CGPoint(x: x, y: baseY))
            p.addLine(to: CGPoint(x: x, y: baseY - h))
        }
        return p
    }
}

/// 24 小时标尺（与设计稿一致的向上直立精细刻度 + 绿色倒三角指示标 + 严控边界的 00 / 12 / 24）
struct Ruler24: View, Equatable {
    let hour: Int
    let minute: Int
    let labelSize: CGFloat

    static func == (lhs: Ruler24, rhs: Ruler24) -> Bool {
        lhs.hour == rhs.hour && lhs.minute == rhs.minute && abs(lhs.labelSize - rhs.labelSize) < 0.5
    }

    var body: some View {
        let frac = max(0, min(1, (Double(hour) * 60.0 + Double(minute)) / 1440.0))
        let elapsedTicks = Int((frac * 96.0).rounded())

        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geo in
                let w = max(10, geo.size.width)
                let tickH = max(15, geo.size.height - 9)
                let markerX = w * CGFloat(frac)
                ZStack(alignment: .topLeading) {
                    Triangle()
                        .fill(MatrixPalette.green)
                        .frame(width: 9, height: 6)
                        .offset(x: max(0, min(w - 9, markerX - 4.5)), y: 0)

                    Ruler24TicksShape(elapsedTicks: elapsedTicks, kind: .pastMajor)
                        .stroke(MatrixPalette.clockWhite, lineWidth: 1.6)
                        .frame(width: w, height: tickH)
                        .offset(y: 8)
                    Ruler24TicksShape(elapsedTicks: elapsedTicks, kind: .pastMinor)
                        .stroke(MatrixPalette.clockWhite.opacity(0.85), lineWidth: 1.0)
                        .frame(width: w, height: tickH)
                        .offset(y: 8)
                    Ruler24TicksShape(elapsedTicks: elapsedTicks, kind: .futureMajor)
                        .stroke(Color.white.opacity(0.46), lineWidth: 1.4)
                        .frame(width: w, height: tickH)
                        .offset(y: 8)
                    Ruler24TicksShape(elapsedTicks: elapsedTicks, kind: .futureMinor)
                        .stroke(Color.white.opacity(0.28), lineWidth: 1.0)
                        .frame(width: w, height: tickH)
                        .offset(y: 8)
                }
            }
            .frame(height: 28)

            HStack {
                Text("00")
                Spacer()
                Text("12")
                Spacer()
                Text("24")
            }
            .font(SkinText.caption(max(14, labelSize), .medium))
            .foregroundColor(Color(red: 0.65, green: 0.67, blue: 0.61))
        }
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// 量化后的单核 LED 柱状态（按可见格数 + 语义色比较，空闲微小波动不触发重绘）
private struct MatrixCoreBar: Equatable {
    let lit: UInt8     // 0...rows
    let level: UInt8   // 0=green, 1=yellow, 2=red
}

/// CPU 静态全暗底格（cols × rows，启动时绘制一次后由 Equatable 长期复用）
private struct MatrixCPUStaticGridShape: Shape {
    let cols: Int
    let rows: Int

    func path(in rect: CGRect) -> Path {
        let cCount = max(cols, 1)
        let gapX: CGFloat = cCount > 16 ? 2.5 : 4.2
        let gapY: CGFloat = 2.4
        let cellW = max(2, (rect.width - CGFloat(cCount - 1) * gapX) / CGFloat(cCount))
        let cellH = max(2, (rect.height - CGFloat(rows - 1) * gapY) / CGFloat(rows))

        var p = Path()
        for c in 0..<cCount {
            let x = rect.minX + CGFloat(c) * (cellW + gapX)
            for r in 0..<rows {
                let y = rect.minY + CGFloat(r) * (cellH + gapY)
                p.addRect(CGRect(x: x, y: y, width: cellW, height: cellH))
            }
        }
        return p
    }
}

private struct MatrixCPUStaticBackdrop: View, Equatable {
    let cols: Int
    let rows: Int

    var body: some View {
        MatrixCPUStaticGridShape(cols: cols, rows: rows)
            .fill(Color(red: 0.204, green: 0.227, blue: 0.196).opacity(0.82))
    }
}

/// CPU 点亮段（仅绘制当前色桶的实心点亮 LED 格，直接覆盖在静态底格之上）
private struct MatrixCPULitShape: Shape {
    let bars: [MatrixCoreBar]
    let rows: Int
    let level: UInt8

    func path(in rect: CGRect) -> Path {
        let cols = max(bars.count, 1)
        let gapX: CGFloat = cols > 16 ? 2.5 : 4.2
        let gapY: CGFloat = 2.4
        let cellW = max(2, (rect.width - CGFloat(cols - 1) * gapX) / CGFloat(cols))
        let cellH = max(2, (rect.height - CGFloat(rows - 1) * gapY) / CGFloat(rows))

        var p = Path()
        for c in 0..<bars.count {
            let bar = bars[c]
            guard bar.level == level, bar.lit > 0 else { continue }
            let x = rect.minX + CGFloat(c) * (cellW + gapX)
            let litCount = min(Int(bar.lit), rows)
            for rowFromBottom in 0..<litCount {
                let r = rows - 1 - rowFromBottom
                let y = rect.minY + CGFloat(r) * (cellH + gapY)
                p.addRect(CGRect(x: x, y: y, width: cellW, height: cellH))
            }
        }
        return p
    }
}

struct MatrixCPU: View, Equatable {
    private let bars: [MatrixCoreBar]
    let rows: Int
    private let hasGreen: Bool
    private let hasYellow: Bool
    private let hasRed: Bool

    init(loads: [Double], rows: Int = 14) {
        self.rows = rows
        var g = false, y = false, r = false
        self.bars = loads.map { raw in
            let load = max(0, min(1, raw))
            let lit = load > 0.015 ? max(1, min(rows, Int((load * Double(rows)).rounded()))) : 0
            let level: UInt8 = load < 0.60 ? 0 : (load < 0.85 ? 1 : 2)
            if lit > 0 {
                if level == 0 { g = true } else if level == 1 { y = true } else { r = true }
            }
            return MatrixCoreBar(lit: UInt8(lit), level: level)
        }
        self.hasGreen = g
        self.hasYellow = y
        self.hasRed = r
    }

    static func == (lhs: MatrixCPU, rhs: MatrixCPU) -> Bool {
        lhs.rows == rhs.rows && lhs.bars == rhs.bars
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                MatrixCPUStaticBackdrop(cols: max(bars.count, 1), rows: rows)
                    .equatable()
                if hasGreen {
                    MatrixCPULitShape(bars: bars, rows: rows, level: 0)
                        .fill(MatrixPalette.green)
                }
                if hasYellow {
                    MatrixCPULitShape(bars: bars, rows: rows, level: 1)
                        .fill(MatrixPalette.yellow)
                }
                if hasRed {
                    MatrixCPULitShape(bars: bars, rows: rows, level: 2)
                        .fill(MatrixPalette.red)
                }
            }
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1)
        }
    }
}

/// 4 排纤细 DIMM 内存静态底座（托槽 + 底部金手指 + 全暗存储格，结构固定仅在档位变化时绘制）
private struct MatrixMemoryStaticShape: Shape {
    let perRow: Int
    enum Part { case tray, pins, unlit }
    let part: Part

    func path(in rect: CGRect) -> Path {
        let rows = 4
        let cols = max(perRow, 16)
        let rowGap: CGFloat = max(6, rect.height * 0.065)
        let rowH = max(12, (rect.height - CGFloat(rows - 1) * rowGap) / CGFloat(rows))
        let trayH = rowH * 0.86
        let padX: CGFloat = 4
        let innerW = max(10, rect.width - padX * 2)
        let cellGap: CGFloat = cols >= 28 ? 2.0 : 2.6
        let cellW = max(1.8, (innerW - CGFloat(cols - 1) * cellGap) / CGFloat(cols))
        let cellH = max(6, trayH * 0.66)

        var p = Path()
        for r in 0..<rows {
            let rowY = rect.minY + CGFloat(r) * (rowH + rowGap)
            switch part {
            case .tray:
                p.addRect(CGRect(x: rect.minX, y: rowY, width: rect.width, height: trayH))
            case .pins:
                let pinCount = 22
                let pinW = max(3.0, min(7.0, innerW / CGFloat(pinCount) * 0.62))
                let pinStep = innerW / CGFloat(pinCount)
                for k in 0..<pinCount {
                    if k == 9 { continue } // DIMM 防呆缺口
                    let px = rect.minX + padX + CGFloat(k) * pinStep + (pinStep - pinW) * 0.5
                    p.addRect(CGRect(x: px, y: rowY + trayH - 1.2, width: pinW, height: 2.5))
                }
            case .unlit:
                let cellY = rowY + (trayH - cellH) * 0.42
                for c in 0..<cols {
                    let cx = rect.minX + padX + CGFloat(c) * (cellW + cellGap)
                    p.addRect(CGRect(x: cx, y: cellY, width: cellW, height: cellH))
                }
            }
        }
        return p
    }
}

private struct MatrixMemoryStaticBackdrop: View, Equatable {
    let perRow: Int
    let pinColor: Color

    var body: some View {
        ZStack {
            MatrixMemoryStaticShape(perRow: perRow, part: .tray)
                .fill(Color(red: 0.149, green: 0.157, blue: 0.133).opacity(0.86))
            MatrixMemoryStaticShape(perRow: perRow, part: .pins)
                .fill(pinColor.opacity(0.45))
            MatrixMemoryStaticShape(perRow: perRow, part: .unlit)
                .fill(Color(red: 0.278, green: 0.275, blue: 0.231).opacity(0.82))
        }
    }
}

/// 4 排 DIMM 内存点亮格（仅绘制前 litCells 格，覆盖于静态暗格之上）
private struct MatrixMemoryLitShape: Shape {
    let litCells: Int
    let perRow: Int

    func path(in rect: CGRect) -> Path {
        let rows = 4
        let cols = max(perRow, 16)
        let clamped = max(0, min(rows * cols, litCells))
        guard clamped > 0 else { return Path() }
        let rowGap: CGFloat = max(6, rect.height * 0.065)
        let rowH = max(12, (rect.height - CGFloat(rows - 1) * rowGap) / CGFloat(rows))
        let trayH = rowH * 0.86
        let padX: CGFloat = 4
        let innerW = max(10, rect.width - padX * 2)
        let cellGap: CGFloat = cols >= 28 ? 2.0 : 2.6
        let cellW = max(1.8, (innerW - CGFloat(cols - 1) * cellGap) / CGFloat(cols))
        let cellH = max(6, trayH * 0.66)

        var p = Path()
        for idx in 0..<clamped {
            let r = idx / cols
            let c = idx % cols
            let rowY = rect.minY + CGFloat(r) * (rowH + rowGap)
            let cellY = rowY + (trayH - cellH) * 0.42
            let cx = rect.minX + padX + CGFloat(c) * (cellW + cellGap)
            p.addRect(CGRect(x: cx, y: cellY, width: cellW, height: cellH))
        }
        return p
    }
}

struct MatrixMemory: View, Equatable {
    let usedGBInt: Int
    let totalGBInt: Int

    static func == (lhs: MatrixMemory, rhs: MatrixMemory) -> Bool {
        lhs.usedGBInt == rhs.usedGBInt && lhs.totalGBInt == rhs.totalGBInt
    }

    var body: some View {
        let ratio = totalGBInt > 0 ? Double(usedGBInt) / Double(totalGBInt) : 0
        let color = MatrixPalette.loadColor(for: ratio)
        let perRow = totalGBInt >= 96 ? 32 : 24
        let litCells = Int((max(0, min(1, ratio)) * Double(4 * perRow)).rounded())
        ZStack {
            MatrixMemoryStaticBackdrop(perRow: perRow, pinColor: color)
                .equatable()
            MatrixMemoryLitShape(litCells: litCells, perRow: perRow)
                .fill(color)
        }
    }
}

/// 百格磁盘静态暗底格（5×20 固定网格）
private struct MatrixDiskStaticBackdrop: View, Equatable {
    private struct GridShape: Shape {
        func path(in rect: CGRect) -> Path {
            let rows = 5, cols = 20
            let gapX: CGFloat = 2.6, gapY: CGFloat = 4.5
            let cellW = max(2, (rect.width - CGFloat(cols - 1) * gapX) / CGFloat(cols))
            let cellH = max(5, (rect.height - CGFloat(rows - 1) * gapY) / CGFloat(rows))
            var p = Path()
            for r in 0..<rows {
                let y = rect.minY + CGFloat(r) * (cellH + gapY)
                for c in 0..<cols {
                    let x = rect.minX + CGFloat(c) * (cellW + gapX)
                    p.addRect(CGRect(x: x, y: y, width: cellW, height: cellH))
                }
            }
            return p
        }
    }

    var body: some View {
        GridShape()
            .fill(Color(red: 0.231, green: 0.212, blue: 0.196).opacity(0.84))
    }
}

/// 百格磁盘点亮层与 2px 顶部亮帽
private struct MatrixDiskLitShape: Shape {
    let litCount: Int
    let highlightOnly: Bool

    func path(in rect: CGRect) -> Path {
        let rows = 5, cols = 20
        let clamped = max(0, min(rows * cols, litCount))
        guard clamped > 0 else { return Path() }
        let gapX: CGFloat = 2.6, gapY: CGFloat = 4.5
        let cellW = max(2, (rect.width - CGFloat(cols - 1) * gapX) / CGFloat(cols))
        let cellH = max(5, (rect.height - CGFloat(rows - 1) * gapY) / CGFloat(rows))

        var p = Path()
        for idx in 0..<clamped {
            let r = idx / cols
            let c = idx % cols
            let x = rect.minX + CGFloat(c) * (cellW + gapX)
            let y = rect.minY + CGFloat(r) * (cellH + gapY)
            p.addRect(CGRect(x: x, y: y, width: cellW, height: highlightOnly ? 2.0 : cellH))
        }
        return p
    }
}

struct MatrixDisk: View, Equatable {
    let pct: Int

    static func == (lhs: MatrixDisk, rhs: MatrixDisk) -> Bool {
        lhs.pct == rhs.pct
    }

    var body: some View {
        let clamped = max(0, min(100, pct))
        let color = MatrixPalette.loadColor(for: Double(clamped) / 100.0)
        ZStack {
            MatrixDiskStaticBackdrop()
                .equatable()
            MatrixDiskLitShape(litCount: clamped, highlightOnly: false)
                .fill(color)
            MatrixDiskLitShape(litCount: clamped, highlightOnly: true)
                .fill(Color.white.opacity(0.24))
        }
    }
}

/// 点阵网络状态图标（对齐 `docs/assets/design/skins/network-states.png` 精细像素密度与比例）
private struct DotMatrixIconShape: Shape {
    let rows: [String]

    func path(in rect: CGRect) -> Path {
        let rowCount = max(rows.count, 1)
        let colCount = max(rows.map(\.count).max() ?? 1, 1)
        let pitch = min(rect.width / CGFloat(colCount), rect.height / CGFloat(rowCount))
        let dot = max(2, pitch * 0.80)
        let totalW = CGFloat(colCount) * pitch - (pitch - dot)
        let totalH = CGFloat(rowCount) * pitch - (pitch - dot)
        let ox = rect.minX + (rect.width - totalW) * 0.5
        let oy = rect.minY + (rect.height - totalH) * 0.5

        var p = Path()
        for (r, row) in rows.enumerated() {
            for (c, ch) in row.enumerated() where ch == "1" {
                p.addRect(CGRect(x: ox + CGFloat(c) * pitch, y: oy + CGFloat(r) * pitch, width: dot, height: dot))
            }
        }
        return p
    }
}

struct DotMatrixIcon: View, Equatable {
    let icon: NetworkState.Icon
    let color: Color

    var body: some View {
        DotMatrixIconShape(rows: Self.bitmap(for: icon))
            .fill(color)
            .shadow(color: color.opacity(0.28), radius: 4)
    }

    static func bitmap(for icon: NetworkState.Icon) -> [String] {
        switch icon {
        case .wifi:
            // 19×12 精细弧形 Wi-Fi 波纹，完全贴合 `network-states.png`
            return [
                "....11111111111....",
                "..111111111111111..",
                ".111...........111.",
                "...................",
                ".....111111111.....",
                "...1111111111111...",
                "..11...........11..",
                "...................",
                ".......11111.......",
                "......1111111......",
                "...................",
                ".........1.........",
                ".........1.........",
            ]
        case .wired:
            // 13×12 精细 RJ45 以太网接口，完全贴合 `network-states.png` 中间图
            return [
                "1111111111111",
                "11.1.1.1.1.11",
                "11.1.1.1.1.11",
                "11.1.1.1.1.11",
                "11.........11",
                "11.........11",
                "111.......111",
                "..11.....11..",
                "..111111111..",
                "......1......",
                "......1......",
                "..111111111..",
            ]
        case .disconnected:
            // 11×11 对称粗体红叉，完全贴合 `network-states.png` 右图
            return [
                "11.......11",
                ".11.....11.",
                "..11...11..",
                "...11.11...",
                "....111....",
                "...11.11...",
                "..11...11..",
                ".11.....11.",
                "11.......11",
            ]
        case .cellular:
            return [
                "..........11",
                "..........11",
                ".......11.11",
                ".......11.11",
                "....11.11.11",
                "....11.11.11",
                ".11.11.11.11",
                ".11.11.11.11",
            ]
        case .other:
            return [
                "...11111...",
                ".11..1..11.",
                "1....1....1",
                "11111111111",
                "1....1....1",
                ".11..1..11.",
                "...11111...",
            ]
        case .waiting, .detecting:
            return [
                "111111111",
                ".1.....1.",
                "..1...1..",
                "...1.1...",
                "....1....",
                "...1.1...",
                "..1...1..",
                ".1.....1.",
                "111111111",
            ]
        }
    }
}

/// 皮肤 B 流量图静态水平参考线（4 条固定横线，Equatable 避免每秒重绘）
private struct MatrixNetStaticGrid: View, Equatable {
    private struct LinesShape: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            for idx in 0..<4 {
                let y = rect.minY + rect.height * CGFloat(idx) / 3.0
                p.move(to: CGPoint(x: rect.minX, y: y))
                p.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
            return p
        }
    }

    var body: some View {
        LinesShape()
            .stroke(Color(red: 0.239, green: 0.259, blue: 0.239).opacity(0.85), lineWidth: 1)
    }
}

/// 皮肤 B 实时 30 秒流量柱图（预量化高度 + 合并亮帽与最新柱为单层，减少 Shape 数量与 pow 计算）
private struct MatrixNetBarsShape: Shape {
    /// 0 表示流量为 0，1...255 表示有流量且归一化高度为 (q - 1) / 254.0
    let quantized: [UInt8]
    enum Mode { case body, accent }
    let mode: Mode

    func path(in rect: CGRect) -> Path {
        let count = max(quantized.count, 1)
        let gap: CGFloat = 2.6
        let barW = max(2, (rect.width - CGFloat(count - 1) * gap) / CGFloat(count))
        var p = Path()
        for (i, q) in quantized.enumerated() {
            let isLast = (i == quantized.count - 1)
            let hasVal = q > 0
            let ratio = hasVal ? CGFloat(q - 1) / 254.0 : 0
            let h = max(hasVal ? 4.0 : 2.0, ratio * rect.height)
            let x = rect.minX + CGFloat(i) * (barW + gap)
            let y = rect.maxY - h
            switch mode {
            case .body:
                if !isLast { p.addRect(CGRect(x: x, y: y, width: barW, height: h)) }
            case .accent:
                if isLast {
                    p.addRect(CGRect(x: x, y: y, width: barW, height: h))
                } else if hasVal {
                    p.addRect(CGRect(x: x, y: y, width: barW, height: 2.2))
                }
            }
        }
        return p
    }
}

/// 皮肤 B 上行折线 Shape（消除 GeometryReader 引起的每秒额外布局）
private struct MatrixNetUplinkShape: Shape {
    let quantized: [UInt8]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard quantized.count >= 2, rect.width > 2, rect.height > 2 else { return p }
        let stepX = rect.width / CGFloat(quantized.count - 1)
        for (i, q) in quantized.enumerated() {
            let ratio = q > 0 ? CGFloat(q - 1) / 254.0 : 0
            let x = rect.minX + CGFloat(i) * stepX
            let y = rect.maxY - ratio * rect.height
            if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
        }
        return p
    }
}

private struct MatrixNetworkTrafficChart: View, Equatable {
    let downQuantized: [UInt8]
    let upQuantized: [UInt8]
    let shortLabel: String
    let ceilingText: String
    let pastLabel: String
    let nowLabel: String
    let labelSize: CGFloat

    init(downHistory: [Double], upHistory: [Double], state: NetworkState, shortLabel: String, labelSize: CGFloat, pastLabel: String, nowLabel: String) {
        let downCeiling = NetRateFormat.niceCeiling(values: downHistory)
        let upCeiling = NetRateFormat.niceCeiling(values: upHistory)
        let effUpCeiling = max(upCeiling, downCeiling * 0.25)
        self.downQuantized = Self.quantize(downHistory, ceiling: downCeiling)
        self.upQuantized = Self.quantize(upHistory, ceiling: effUpCeiling)
        self.shortLabel = shortLabel
        self.pastLabel = pastLabel
        self.nowLabel = nowLabel
        self.ceilingText = "↓ " + NetRateFormat.ceilingLabel(downCeiling)
        self.labelSize = labelSize
    }

    private static func quantize(_ values: [Double], ceiling: Double) -> [UInt8] {
        values.map { v in
            guard v > 0, ceiling > 0 else { return 0 }
            let r = NetRateFormat.visualRatio(value: v, ceiling: ceiling)
            return UInt8(1 + min(254, max(0, Int((r * 254.0).rounded()))))
        }
    }

    static func == (lhs: MatrixNetworkTrafficChart, rhs: MatrixNetworkTrafficChart) -> Bool {
        lhs.downQuantized == rhs.downQuantized
            && lhs.upQuantized == rhs.upQuantized
            && lhs.shortLabel == rhs.shortLabel
            && lhs.ceilingText == rhs.ceilingText
            && lhs.pastLabel == rhs.pastLabel
            && lhs.nowLabel == rhs.nowLabel
            && abs(lhs.labelSize - rhs.labelSize) < 0.25
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Text(shortLabel)
                    .font(SkinText.zh(max(13, labelSize * 0.92), .semibold))
                    .foregroundColor(MatrixPalette.netAccent)
                Spacer(minLength: 4)
                Text(ceilingText)
                    .font(SkinText.caption(max(13, labelSize * 0.92), .medium))
                    .foregroundColor(Color(red: 0.65, green: 0.67, blue: 0.61))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            ZStack {
                MatrixNetStaticGrid()
                    .equatable()

                // 下行 30 根薰衣草紫柱体 + 合并亮帽与最新柱
                MatrixNetBarsShape(quantized: downQuantized, mode: .body)
                    .fill(Color(red: 0.467, green: 0.439, blue: 0.561).opacity(0.88))
                MatrixNetBarsShape(quantized: downQuantized, mode: .accent)
                    .fill(MatrixPalette.netAccent)

                // 上行细折线叠加（柔和暖粉，区分上下行且不抢紫柱视觉主体）
                MatrixNetUplinkShape(quantized: upQuantized)
                    .stroke(Color(red: 0.96, green: 0.62, blue: 0.78).opacity(0.85), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                Text(pastLabel)
                Spacer()
                Text(nowLabel)
            }
            .font(SkinText.caption(max(14, labelSize), .medium))
            .foregroundColor(Color(red: 0.65, green: 0.67, blue: 0.61))
        }
    }
}

/// 皮肤 B 配色表（严格对齐 `matrix-compact.html` 与 `docs/assets/design/skins/matrix-*.png`）
enum MatrixPalette {
    static let clockWhite = Color(red: 0.929, green: 0.929, blue: 0.867)  // #ececde
    static let green = Color(red: 0.737, green: 0.957, blue: 0.522)       // #bcf485
    static let yellow = Color(red: 1.000, green: 0.831, blue: 0.471)      // #ffd478
    static let red = Color(red: 1.000, green: 0.518, blue: 0.443)         // #ff8471
    static let netAccent = Color(red: 0.737, green: 0.675, blue: 1.000)   // #bcacff

    static func loadColor(for ratio: Double) -> Color {
        let r = max(0, min(1, ratio))
        if r < 0.60 { return green }
        if r < 0.85 { return yellow }
        return red
    }
}

// MARK: - B 皮肤布局

/// 皮肤 B 页面：（宽屏）页首点阵时钟 + 自由网格单元格。
/// 每个单元格保持「标题 / 舞台 / 大数字 / 注解」四段节奏，数值不变时各段跳过重绘。
struct MatrixSkinPage: View {
    @ObservedObject var metrics: MetricsService
    let layout: LayoutMode
    /// 单元格排版基准（以画布高度为基准按行数等分）
    let unit: CGFloat
    var scale: CGFloat = 1.0
    let size: CGSize
    var networkPreference: NetworkDisplayPreference = .auto
    let grid: GridLayout

    @Environment(\.l10n) private var l10n

    private var isRegular: Bool { layout == .regular }
    /// 每列宽度低于阈值时，组件标题改用短写
    private var narrowColumns: Bool { size.width / CGFloat(max(grid.columns, 1)) < WidgetDescriptor.narrowColumnWidth }
    /// 页首日期右侧的标签：「版本 · 列×行 · 信息密度」（设计板 04：v0.2.0 · 4×2 · 全量点亮）；
    /// 直接运行构建产物时读不到版本号，只剩后两段
    private var versionChip: String {
        var parts = AppVersion.short.map { ["v\($0)"] } ?? []
        parts += ["\(grid.columns)×\(grid.rows)", l10n.t(grid.density.titleKey)]
        return parts.joined(separator: " · ")
    }
    private var textScale: CGFloat { max(0.75, min(scale, 1.45)) }
    /// 画布基准单位：页首时钟等不按行数等分的元素使用
    private var heroUnit: CGFloat { grid.heroUnit(canvas: size, scale: Double(scale)) }
    private var rowFactor: CGFloat {
        isRegular ? min(1, 2 / CGFloat(max(grid.rows, 1))) : 1 / CGFloat(max(grid.rows, 1))
    }
    /// 舞台高度：沿用 v0.1.2 的画布比例，再按行数等分。
    /// 紧凑布局下窄列只收缩文字、不收缩舞台，LED 阵列保持足够高度。
    private var stageHeight: CGFloat {
        if isRegular {
            return min(size.height * 0.175 * rowFactor, unit * 6.8)
        }
        return size.height * 0.355 / CGFloat(max(grid.rows, 1))
    }
    private var numSize: CGFloat { unit * (isRegular ? 2.65 : 3.45) * min(textScale, 1.24) }
    private var axisSize: CGFloat { max(14, unit * (isRegular ? 0.56 : 0.72) * min(textScale, 1.15)) }
    private var readoutHeight: CGFloat {
        let base = unit * (isRegular ? max(2.4, 2.75 * min(textScale, 1.25)) : max(3.1, 3.5 * min(textScale, 1.25)))
        return max(base, numSize * 1.12)
    }
    private var showLiveNet: Bool { metrics.snapshot.shouldShowLiveTraffic(preference: networkPreference) }
    private var netColor: Color {
        let state = metrics.snapshot.networkState
        if state.isAlarm { return MatrixPalette.red }
        return state.isConnected ? MatrixPalette.netAccent : MatrixPalette.axis
    }

    var body: some View {
        if isRegular {
            regular
        } else {
            compact
        }
    }

    /// 紧凑布局：单行（或多行）等宽网格，上下留出呼吸空间
    private var compact: some View {
        tileGrid
            .padding(.horizontal, unit * 1.55)
            .padding(.vertical, unit * 1.6)
    }

    /// 常规布局：页首点阵时钟 + 4 列网格
    private var regular: some View {
        let h = heroUnit
        return VStack(alignment: .leading, spacing: 0) {
            if grid.heroClock {
                hero
                    .padding(.horizontal, h * 2.3)
                    .padding(.top, h * 1.5)
                    .padding(.bottom, h * 1.1)

                Rectangle().fill(Color(red: 0.40, green: 0.42, blue: 0.36).opacity(0.7)).frame(height: 1).padding(.horizontal, h * 2.3)
            }

            tileGrid
                .padding(.horizontal, h * 1.5)
                .padding(.bottom, h * 0.9)
                .frame(maxHeight: .infinity)
        }
    }

    /// 页首：左侧日期 + 大点阵时钟，右侧本地时间与硬件摘要；窄画布改为上下排列。
    private var hero: some View {
        let e = entry()
        let h = heroUnit
        let narrow = size.width < 900
        let date = Text("\(e.yearMonthDay) / \(e.weekday)")
            .font(SkinText.zh(max(16, h * 0.78 * min(textScale, 1.15)), .semibold))
            .lineLimit(1)
            .foregroundColor(Color(red: 0.82, green: 0.84, blue: 0.78))
        let chip = TopBarChip(text: versionChip, tint: Color(red: 0.70, green: 0.76, blue: 0.68), baseUnit: h * 0.85)
        let clockBlock = VStack(alignment: .leading, spacing: h * 0.45) {
            // 长版本号可能挤掉日期和星期。按实际文字宽度决定是否将徽标移到下一行。
            ViewThatFits(in: .horizontal) {
                if !narrow {
                    HStack(alignment: .firstTextBaseline, spacing: h * 0.7) {
                        date.fixedSize(horizontal: true, vertical: false)
                        chip
                    }
                }
                VStack(alignment: .leading, spacing: h * 0.45) {
                    date
                    chip
                }
            }
            MatrixClock(hour: e.hour, minute: e.minute, color: MatrixPalette.clockWhite)
                .equatable()
                .frame(width: min(size.width * 0.36, h * 21.5), height: h * 5.8)
        }
        let summaryBlock = VStack(alignment: .leading, spacing: h * 0.42) {
            HStack(alignment: .firstTextBaseline) {
                Text(l10n.t(.localTime))
                    .font(SkinText.zh(max(17, h * 0.85), .bold))
                    .foregroundColor(MatrixPalette.clockWhite)
                Spacer(minLength: h * 1.0)
                Text(HostHardwareInfo.utcOffset)
                    .font(SkinText.caption(max(13, h * 0.64), .medium))
                    .foregroundColor(MatrixPalette.axis)
            }
            Ruler24(hour: e.hour, minute: e.minute, labelSize: axisSize)
                .equatable()
            Text("\(HostHardwareInfo.chipBrand) · \(HostHardwareInfo.memoryGB) GB · \(HostHardwareInfo.osLabel)")
                .font(SkinText.caption(max(13, h * 0.64), .medium))
                .foregroundColor(MatrixPalette.axis)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        return Group {
            if narrow {
                VStack(alignment: .leading, spacing: h) {
                    clockBlock
                    summaryBlock.frame(maxWidth: .infinity)
                }
            } else {
                HStack(alignment: .bottom, spacing: h * 3.0) {
                    clockBlock
                    Spacer(minLength: h * 2)
                    summaryBlock
                        .frame(maxWidth: min(size.width * 0.32, h * 18.5))
                        .padding(.bottom, h * 0.35)
                }
            }
        }
    }

    // MARK: 网格

    private var tileGrid: some View {
        TileGridLayout(columns: grid.columns, rows: grid.rows, placements: grid.placements) {
            ForEach(grid.placements) { placement in
                matrixCell(placement)
            }
        }
    }

    /// 单元格：顶部语义色条标题 / 舞台 / 左对齐大数字 / 注解
    private func matrixCellMetrics(_ placement: WidgetPlacement) -> some View {
        let descriptor = WidgetRegistry.descriptor(placement.widget)
        let u = unit
        let showCaption = grid.density != .minimal
        return VStack(alignment: .leading, spacing: isRegular ? u * 0.42 : u * 0.52) {
            // 列不够宽时标题用短写（设计板 05 的 6 列）；皮肤 B 的代号本来就是短的
            MatrixColumnHeader(
                zh: descriptor.title(l10n, narrow: narrowColumns),
                en: descriptor.code(for: .matrix, narrow: narrowColumns),
                ruleColor: ruleColor(placement.widget),
                baseUnit: isRegular ? u * 0.88 : u
            )
                .equatable()
            GeometryReader { geo in
                matrixStage(placement.widget, avail: geo.size)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
                    .help(placement.widget.canonical == .thermalPower ?
                        [ThermalMetrics.zoneSummary(metrics.snapshot.thermal.channels), l10n.t(.powerHistoryHelp)]
                            .filter { !$0.isEmpty }.joined(separator: "\n") : "")
            }
            .frame(maxWidth: .infinity)
            // 屏幕缩放后标题和读数需要更多高度，图表让出空间以免压到下一行。
            .frame(maxHeight: stageHeight)
            matrixReadout(placement.widget)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: readoutHeight, alignment: .bottomLeading)
            DashboardCaption(text: showCaption ? matrixCaption(placement.widget) : " ",
                             widget: placement.widget, snapshot: metrics.snapshot, l10n: l10n)
                .font(SkinText.zh(axisSize, .medium))
                .foregroundColor(MatrixPalette.axis)
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(min(1, 12 / axisSize))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        // 沿用 v0.1.2 的垂直居中：单元格占满整格高度，内容在格内居中
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .padding(.horizontal, isRegular ? u * 1.05 : u * 1.1)
        .padding(.vertical, isRegular ? u * 0.65 : 0)
    }

    @ViewBuilder
    private func matrixCell(_ placement: WidgetPlacement) -> some View {
        Group {
            if placement.widget == .aiQuota {
                // 与相邻组件共用标题线和读数基线，双表仍由一个来源标题统领。
                let height = stageHeight + readoutHeight + axisSize * 1.2 + unit * (isRegular ? 5 : 3.7)
                QuotaHost(span: placement.span, unit: unit, regular: isRegular, matrix: true,
                          contentMaxHeight: height)
            } else {
                GeometryReader { proxy in
                    if DashboardCellSizing.needsShortRow(height: proxy.size.height, unit: unit,
                                                          regular: isRegular, matrix: true,
                                                          readoutHeight: readoutHeight, captionSize: axisSize) {
                        DashboardShortRow(widget: placement.widget, snapshot: metrics.snapshot,
                                          caption: matrixCaption(placement.widget), rule: ruleColor(placement.widget)) {
                            matrixReadout(placement.widget, shortRow: true)
                        }
                    } else {
                        matrixCellMetrics(placement)
                    }
                }
            }
        }
        .overlay(alignment: .leading) {
            if placement.column > 0 {
                if isRegular {
                    gridVerticalDivider
                } else {
                    verticalDivider
                }
            }
        }
        .overlay(alignment: .top) {
            if isRegular && placement.row > 0 {
                Rectangle().fill(Color(red: 0.45, green: 0.50, blue: 0.43).opacity(0.35)).frame(height: 1)
            }
        }
    }

    /// 舞台：按组件 ID 分发到对应的工业 LED 图形
    @ViewBuilder
    private func matrixStage(_ id: WidgetID, avail: CGSize) -> some View {
        let s = metrics.snapshot
        switch id.canonical {
        case .aiQuota: EmptyView()
        case .clock:
            let e = entry()
            MatrixClock(hour: e.hour, minute: e.minute, color: MatrixPalette.clockWhite)
                .equatable()
                .frame(width: avail.width, height: avail.height * 0.56, alignment: .center)
        case .cpu:
            let cores = s.perCore.count > 1 ? s.perCore : Array(repeating: s.cpuTotal, count: 16)
            VStack(spacing: 5) {
                MatrixCPU(loads: cores, rows: 14)
                    .equatable()
                axis("01", l10n.t(.axisCores), "\(cores.count)", size: axisSize)
            }
            .frame(width: avail.width, height: avail.height, alignment: .center)
        case .memory:
            VStack(spacing: 6) {
                MatrixMemory(usedGBInt: Int(s.memoryUsedGB.rounded()), totalGBInt: Int(s.memoryTotalGB.rounded()))
                    .equatable()
                axis("0", "", "\(Int(s.memoryTotalGB)) GB", size: axisSize)
            }
            .frame(width: avail.width, height: avail.height, alignment: .center)
        case .network:
            if showLiveNet {
                MatrixNetworkTrafficChart(
                    downHistory: s.netDownHistory,
                    upHistory: s.netUpHistory,
                    state: s.networkState,
                    shortLabel: s.networkState.shortLabel(l10n),
                    labelSize: axisSize,
                    pastLabel: l10n.t(.chartPast),
                    nowLabel: l10n.t(.chartNow)
                )
                .equatable()
            } else {
                DotMatrixIcon(icon: s.networkState.icon, color: netColor)
                    .equatable()
                    .frame(width: min(avail.height * 1.12, unit * 10.2), height: avail.height * 0.78)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .disk:
            let ratio = s.diskTotalGB > 0 ? s.diskUsedGB / s.diskTotalGB : 0
            VStack(spacing: 6) {
                MatrixDisk(pct: Int((ratio * 100).rounded()))
                    .equatable()
                axis("0%", "", "100%", size: axisSize)
            }
            .frame(width: avail.width, height: avail.height, alignment: .center)
        case .gpu:
            MatrixGPUView(
                devicePercent: Int(s.gpu.devicePercent),
                tilerPercent: Int(s.gpu.tilerPercent),
                vramText: MetricFormat.bytesShort(s.gpu.vramInUseBytes, available: s.gpu.isAvailable),
                size: avail
            )
            .equatable()
        case .battery:
            MatrixBatteryView(
                battery: s.battery,
                l10n: l10n,
                size: avail
            )
            .equatable()
        case .thermalPower:
            MatrixThermalPowerView(
                tempCelsius: s.thermal.socCelsius,
                tempText: s.thermal.socCelsius.map { String(format: "%.0f°C", $0.rounded()) } ?? l10n.t(.unavailable),
                watts: s.power.watts,
                history: s.power.history,
                historyLabel: l10n.t(.powerHistoryLabel),
                peakText: s.power.watts == nil ? l10n.t(.powerHistoryNoPeak) :
                    (s.power.peak30s.map { l10n.f(.powerHistoryPeak, $0) } ?? l10n.t(.powerHistoryNoPeak)),
                pastLabel: l10n.t(.chartPast),
                nowLabel: l10n.t(.chartNow),
                rpm: s.fan.rpm.first,
                maxRpm: s.fan.maxRpm.first,
                rpmText: s.fan.rpm.first.map { "\($0) RPM" } ?? l10n.t(.unavailable),
                tempLabel: l10n.t(.matrixSocTemp),
                fanLabel: l10n.t(.matrixFanSpeed),
                statusText: s.thermal.pressure.label(l10n, compact: MatrixDesignSpace(size: avail).k < 0.8),
                statusColor: pressureColor(s.thermal.pressure),
                size: avail
            )
            .equatable()
        case .power:
            MatrixPowerView(
                watts: s.power.watts,
                history: s.power.history,
                sourceText: l10n.t(.powerCaptionNoPeak),
                pastLabel: l10n.t(.chartPast),
                nowLabel: l10n.t(.chartNow),
                size: avail
            )
            .equatable()
        case .thermal:
            MatrixThermalView(channels: s.thermal.channels, rpm: s.fan.rpm.first, maxRpm: s.fan.maxRpm.first, size: avail)
                .equatable()
        }
    }

    /// 读数行：左对齐宽体粗体数字
    @ViewBuilder
    private func matrixReadout(_ id: WidgetID, shortRow: Bool = false) -> some View {
        let s = metrics.snapshot
        let num = shortRow ? min(28, max(22, numSize)) : numSize
        switch id.canonical {
        case .aiQuota: EmptyView()
        case .clock:
            let e = entry()
            // 长条屏：舞台里已经是点阵时钟，读数区放 24 小时标尺（v0.1.2 的排法），不再把时间写第二遍
            if !isRegular && !shortRow {
                Ruler24(hour: e.hour, minute: e.minute, labelSize: axisSize)
                    .equatable()
            } else {
                Readout(value: String(format: "%02d:%02d", e.hour, e.minute), unit: "", color: MatrixPalette.clockWhite, numberSize: num, alignment: .leading, matrixStyle: true, centerTimeSeparator: true)
                    .equatable()
            }
        case .cpu:
            Readout(value: String(format: "%.0f", s.cpuTotal * 100), unit: "%", color: MatrixPalette.loadColor(for: s.cpuTotal), numberSize: num, alignment: .leading, matrixStyle: true)
                .equatable()
        case .memory:
            Readout(value: String(format: "%.0f", s.memoryUsedGB), unit: "/ \(Int(s.memoryTotalGB)) GB", color: MatrixPalette.loadColor(for: s.memoryTotalGB > 0 ? s.memoryUsedGB / s.memoryTotalGB : 0), numberSize: num, alignment: .leading, matrixStyle: true)
                .equatable()
        case .network:
            if showLiveNet {
                // 列太窄时只留下行读数，上行速率写在注解里（与皮肤 A 的 6 列一致）
                NetworkRateReadout(
                    downBytesPerSec: s.netDownBytesPerSec,
                    upBytesPerSec: s.netUpBytesPerSec,
                    numberSize: num * 0.45,
                    alignment: .leading,
                    matrixStyle: true,
                    downColor: MatrixPalette.netAccent,
                    upColor: Color(red: 0.96, green: 0.62, blue: 0.78),
                    downloadOnly: narrowColumns
                )
                .equatable()
            } else {
                Text(s.networkState.title(l10n))
                    .font(SkinText.zh(unit * (isRegular ? 1.70 : 2.05) * min(textScale, 1.22), .bold))
                    .glow(netColor, radius: 5)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        case .disk:
            let ratio = s.diskTotalGB > 0 ? s.diskUsedGB / s.diskTotalGB : 0
            Readout(value: String(format: "%.0f", ratio * 100), unit: "%", color: MatrixPalette.loadColor(for: ratio), numberSize: num, alignment: .leading, matrixStyle: true)
                .equatable()
        case .gpu:
            Readout(
                value: s.gpu.isAvailable ? "\(Int(s.gpu.devicePercent))" : l10n.t(.unavailable),
                unit: s.gpu.isAvailable ? "%" : "",
                color: s.gpu.isAvailable ? MatrixPalette.loadColor(for: s.gpu.devicePercent / 100) : MatrixPalette.yellow,
                numberSize: num,
                alignment: .leading,
                matrixStyle: true
            )
            .equatable()
        case .battery:
            Readout(
                value: s.battery.displayedPercent.map(String.init) ?? l10n.t(.unavailable),
                unit: s.battery.displayedPercent != nil ? "%" : "",
                color: s.battery.displayedPercent != nil ? MatrixPalette.batteryColor(s.battery.percent) : MatrixPalette.green,
                numberSize: num,
                alignment: .leading,
                matrixStyle: true
            )
            .equatable()
        case .thermalPower:
            DualReadout(
                first: s.thermal.socCelsius.map { String(format: "%.0f", $0.rounded()) } ?? l10n.t(.unavailable),
                firstUnit: "°C",
                firstColor: s.thermal.socCelsius.map { MatrixPalette.temperatureColor($0) } ?? MatrixPalette.green,
                second: s.power.watts.map { String(format: "%.1f", $0) } ?? l10n.t(.unavailable),
                secondUnit: "W",
                secondColor: s.power.watts.map { powerBarColor($0) } ?? MatrixPalette.netAccent,
                numberSize: num * 0.75,
                matrixStyle: true,
                dividerColor: Color(red: 0.396, green: 0.420, blue: 0.365),
                unitColor: Color(red: 0.843, green: 0.851, blue: 0.800)
            )
            .equatable()
        case .power:
            Readout(
                value: s.power.watts.map { String(format: "%.1f", $0) } ?? l10n.t(.unavailable),
                unit: s.power.watts == nil ? "" : "W",
                color: MatrixPalette.yellow,
                numberSize: num,
                alignment: .leading,
                matrixStyle: true
            )
            .equatable()
        case .thermal:
            Readout(
                value: s.thermal.socCelsius.map { String(format: "%.0f", $0.rounded()) } ?? l10n.t(.unavailable),
                unit: s.thermal.socCelsius == nil ? "" : "°C",
                color: s.thermal.socCelsius.map { MatrixPalette.temperatureColor($0) } ?? MatrixPalette.green,
                numberSize: num,
                alignment: .leading,
                matrixStyle: true
            )
            .equatable()
        }
    }

    // MARK: 文案与颜色

    private func entry() -> CachedDateFormatters.MinuteEntry {
        CachedDateFormatters.entry(for: metrics.snapshot.date, lang: l10n.lang)
    }

    /// 标题顶部 2 px 语义色条
    private func ruleColor(_ id: WidgetID) -> Color {
        let s = metrics.snapshot
        switch id.canonical {
        case .aiQuota: return MatrixPalette.cyan
        case .clock:
            return MatrixPalette.clockWhite
        case .cpu:
            return MatrixPalette.loadColor(for: s.cpuTotal)
        case .memory:
            return MatrixPalette.loadColor(for: s.memoryTotalGB > 0 ? s.memoryUsedGB / s.memoryTotalGB : 0)
        case .network:
            return netColor
        case .disk:
            return MatrixPalette.loadColor(for: s.diskTotalGB > 0 ? s.diskUsedGB / s.diskTotalGB : 0)
        case .gpu:
            return s.gpu.isAvailable ? MatrixPalette.loadColor(for: s.gpu.devicePercent / 100) : MatrixPalette.yellow
        case .battery:
            return s.battery.displayedPercent != nil ? MatrixPalette.batteryColor(s.battery.percent) : MatrixPalette.green
        case .thermalPower:
            return MatrixPalette.green
        case .power:
            return MatrixPalette.yellow
        case .thermal:
            return MatrixPalette.cyan
        }
    }

    /// 功耗条颜色：≥ 70 W 红，≥ 45 W 黄，其余紫
    private func powerBarColor(_ watts: Double) -> Color {
        if watts >= 70 { return MatrixPalette.red }
        if watts >= 45 { return MatrixPalette.yellow }
        return MatrixPalette.netAccent
    }

    private func fanText(_ s: MetricsSnapshot) -> String {
        if let rpm = s.fan.rpm.first {
            return l10n.f(.fanCaption, rpm)
        }
        if s.fan.isAvailable && !s.fan.hasFan {
            return l10n.t(.fanless)
        }
        return l10n.t(.unavailable)
    }

    private func pressureColor(_ pressure: ThermalPressure) -> Color {
        switch pressure {
        case .nominal, .unknown: return MatrixPalette.green
        case .fair: return MatrixPalette.yellow
        case .serious, .critical: return MatrixPalette.red
        }
    }

    /// 单元格注解
    private func matrixCaption(_ id: WidgetID) -> String {
        let s = metrics.snapshot
        switch id.canonical {
        case .aiQuota: return ""
        case .clock:
            let e = entry()
            return "\(e.monthDay) · \(e.weekday)"
        case .cpu:
            return l10n.f(.cpuCaptionMatrix, s.perCore.count > 1 ? s.perCore.count : 16)
        case .memory:
            let ratio = s.memoryTotalGB > 0 ? s.memoryUsedGB / s.memoryTotalGB : 0
            return l10n.f(.memoryCaptionMatrix, Int((ratio * 100).rounded()))
        case .network:
            if showLiveNet {
                if case .connected = s.networkState {
                    if narrowColumns {
                        let up = NetRateFormat.split(s.netUpBytesPerSec)
                        return l10n.f(.netUploadFormat, s.networkState.shortLabel(l10n), up.value, up.unit)
                    }
                    return "\(s.networkState.kindTitle(l10n)) · \(l10n.t(.netLiveSuffix))"
                }
                return s.networkState.title(l10n)
            }
            return s.inboundCounterStalled ? l10n.t(.networkCaptionUnavailable) : ""
        case .disk:
            return l10n.f(.diskCaptionMatrix, s.diskName, DiskCapacityText.usedTotal(usedGB: s.diskUsedGB, totalGB: s.diskTotalGB))
        case .gpu:
            let vram = MetricFormat.bytesShort(s.gpu.vramInUseBytes, available: s.gpu.isAvailable)
            // 列不够宽时用紧凑注解（与皮肤 A 一致）
            if grid.density == .full && !narrowColumns {
                return l10n.f(.gpuCaptionMatrix, Int(s.gpu.rendererPercent), Int(s.gpu.tilerPercent), vram)
            }
            return l10n.f(.gpuCaptionCompact, vram, Int(s.gpu.tilerPercent))
        case .battery:
            return s.battery.caption(l10n)
        case .thermalPower:
            // 温度 / 风扇条与功耗历史共用一格，底部保留芯片分区。
            if !s.thermal.channels.isEmpty {
                return ThermalMetrics.zoneSummary(s.thermal.channels, limit: narrowColumns || grid.columns >= 5 ? 3 : 5)
            }
            if let peak = s.thermal.socPeakCelsius {
                return l10n.f(.thermalCaption, Int(peak.rounded()), fanText(s))
            }
            return fanText(s)
        case .power:
            if let peak = s.power.peak30s {
                return l10n.f(.powerCaption, peak)
            }
            return l10n.t(.powerCaptionNoPeak)
        case .thermal:
            guard s.thermal.socCelsius != nil else {
                return l10n.t(.thermalSourceFallback)
            }
            return l10n.f(.thermalCaptionMatrix, s.thermal.channels.count, fanText(s))
        }
    }

    // MARK: 辅助容器

    private var verticalDivider: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.clear, Color(red: 0.66, green: 0.68, blue: 0.59).opacity(0.24), .clear], startPoint: .top, endPoint: .bottom))
            .frame(width: 1)
            .padding(.vertical, unit * 1.6)
    }

    private var gridVerticalDivider: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.clear, Color(red: 0.66, green: 0.68, blue: 0.59).opacity(0.22), .clear], startPoint: .top, endPoint: .bottom))
            .frame(width: 1)
            .padding(.vertical, unit * 0.8)
    }

    private func axis(_ left: String, _ middle: String, _ right: String, size: CGFloat) -> some View {
        HStack {
            Text(left)
            Spacer()
            if !middle.isEmpty {
                Text(middle)
                Spacer()
            }
            Text(right)
        }
        .font(SkinText.caption(max(14, size), .medium))
        .foregroundColor(MatrixPalette.axis)
        .lineLimit(1)
    }
}

private struct MatrixColumnHeader: View, Equatable {
    let zh: String
    let en: String
    let ruleColor: Color
    let baseUnit: CGFloat
    var muted: Bool = false

    static func == (lhs: MatrixColumnHeader, rhs: MatrixColumnHeader) -> Bool {
        lhs.zh == rhs.zh && lhs.en == rhs.en && lhs.ruleColor == rhs.ruleColor
            && abs(lhs.baseUnit - rhs.baseUnit) < 0.25 && lhs.muted == rhs.muted
    }

    var body: some View {
        VStack(alignment: .leading, spacing: baseUnit * 0.48) {
            Rectangle().fill(ruleColor).frame(height: muted ? 1 : 2)
            HStack(alignment: .firstTextBaseline) {
                Text(zh)
                    .font(SkinText.zh(max(19, baseUnit * 1.08), .bold))
                    .foregroundColor(muted ? Color(red: 0.58, green: 0.61, blue: 0.54) : MatrixPalette.clockWhite)
                Spacer(minLength: 6)
                if zh.caseInsensitiveCompare(en) != .orderedSame {
                    Text(en)
                        .font(SkinText.caption(max(14, baseUnit * 0.68), .medium))
                        .foregroundColor(muted ? Color(red: 0.52, green: 0.55, blue: 0.49) : Color(red: 0.71, green: 0.73, blue: 0.67))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
