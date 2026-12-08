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
    let labelSize: CGFloat

    init(downHistory: [Double], upHistory: [Double], state: NetworkState, labelSize: CGFloat) {
        let downCeiling = NetRateFormat.niceCeiling(values: downHistory)
        let upCeiling = NetRateFormat.niceCeiling(values: upHistory)
        let effUpCeiling = max(upCeiling, downCeiling * 0.25)
        self.downQuantized = Self.quantize(downHistory, ceiling: downCeiling)
        self.upQuantized = Self.quantize(upHistory, ceiling: effUpCeiling)
        self.shortLabel = state.shortLabel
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
                Text("−30 秒")
                Spacer()
                Text("现在")
            }
            .font(SkinText.caption(max(14, labelSize), .medium))
            .foregroundColor(Color(red: 0.65, green: 0.67, blue: 0.61))
        }
    }
}

/// 皮肤 B 配色表（严格对齐 `matrix-compact.html` 与 `docs/assets/design/skins/matrix-*.png`）
private enum MatrixPalette {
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

struct MatrixSkinPage: View {
    @ObservedObject var metrics: MetricsService
    let layout: LayoutMode
    let unit: CGFloat
    var scale: CGFloat = 1.0
    let size: CGSize
    var networkPreference: NetworkDisplayPreference = .auto

    var body: some View {
        switch layout {
        case .compact: compact
        default: regular
        }
    }

    private var baseU: CGFloat { size.height / (layout == .regular ? 40 : 24) }
    private var textScale: CGFloat { max(0.75, min(scale, 1.45)) }

    private func netCaption(for s: MetricsSnapshot, showLiveNet: Bool) -> String {
        if showLiveNet {
            if let iface = s.networkInterface { return "\(s.networkState.title) · \(iface)" }
            return s.networkState.title
        }
        return s.inboundCounterStalled ? "接口入站计数不可用" : ""
    }

    /// 紧凑布局：严格复刻 `matrix-compact.html` 垂直居中四段节奏（头 43 / 2:1 舞台 ~176 / 大数字 90 / 注解 27，上下留白呼吸感）
    private var compact: some View {
        let s = metrics.snapshot
        let dateEntry = CachedDateFormatters.entry(for: s.date)
        let hour = dateEntry.hour
        let minute = dateEntry.minute
        let cores = s.perCore.count > 1 ? s.perCore : Array(repeating: s.cpuTotal, count: 16)
        let memRatio = s.memoryTotalGB > 0 ? s.memoryUsedGB / s.memoryTotalGB : 0
        let diskRatio = s.diskTotalGB > 0 ? s.diskUsedGB / s.diskTotalGB : 0
        let cpuColor = MatrixPalette.loadColor(for: s.cpuTotal)
        let memColor = MatrixPalette.loadColor(for: memRatio)
        let diskColor = MatrixPalette.loadColor(for: diskRatio)
        let netColor = s.networkState.isAlarm ? MatrixPalette.red : MatrixPalette.netAccent
        let showLiveNet = s.shouldShowLiveTraffic(preference: networkPreference)
        let captionNet = netCaption(for: s, showLiveNet: showLiveNet)

        let u = baseU
        // 严格对齐设计稿：480 高时主体内容区高 ~350 px，上下留出 ~65 px 呼吸空间；舞台锁定 ~170 px 横向比例
        let stageH = min(size.height * 0.355, u * 8.6)
        let numSize = u * 3.45 * min(textScale, 1.24)
        let axisSize = max(14, u * 0.72 * min(textScale, 1.15))

        return HStack(alignment: .center, spacing: 0) {
            // 列 1：本地时间
            compactColumn("本地时间", "24H", MatrixPalette.clockWhite, stageH: stageH, caption: "\(dateEntry.compactMonthDayZh) \(dateEntry.weekdayZh)", captionSize: axisSize) {
                MatrixClock(hour: hour, minute: minute, color: MatrixPalette.clockWhite)
                    .equatable()
                    .frame(height: stageH * 0.56)
            } readout: {
                Ruler24(hour: hour, minute: minute, labelSize: axisSize)
                    .equatable()
            }
            verticalDivider

            // 列 2：处理器
            compactColumn("处理器", "CPU", cpuColor, stageH: stageH, caption: "\(cores.count) 核平均负载", captionSize: axisSize) {
                VStack(spacing: 5) {
                    MatrixCPU(loads: cores, rows: 14)
                        .equatable()
                    axis("01", "核心", "\(cores.count)", size: axisSize)
                }
            } readout: {
                Readout(value: String(format: "%.0f", s.cpuTotal * 100), unit: "%", color: cpuColor, numberSize: numSize, alignment: .leading, matrixStyle: true)
                    .equatable()
            }
            verticalDivider

            // 列 3：内存（恒定 4 排纤细 DIMM 阵列）
            compactColumn("内存", "RAM", memColor, stageH: stageH, caption: "已用容量 · \(Int((memRatio * 100).rounded()))%", captionSize: axisSize) {
                VStack(spacing: 6) {
                    MatrixMemory(usedGBInt: Int(s.memoryUsedGB.rounded()), totalGBInt: Int(s.memoryTotalGB.rounded()))
                        .equatable()
                    axis("0", "", "\(Int(s.memoryTotalGB)) GB", size: axisSize)
                }
            } readout: {
                Readout(value: String(format: "%.0f", s.memoryUsedGB), unit: "/ \(Int(s.memoryTotalGB)) GB", color: memColor, numberSize: numSize, alignment: .leading, matrixStyle: true)
                    .equatable()
            }
            verticalDivider

            // 列 4：网络
            compactColumn("网络", "NET", netColor, stageH: stageH, caption: captionNet, captionSize: axisSize) {
                if showLiveNet {
                    MatrixNetworkTrafficChart(
                        downHistory: s.netDownHistory,
                        upHistory: s.netUpHistory,
                        state: s.networkState,
                        labelSize: axisSize
                    )
                    .equatable()
                } else {
                    DotMatrixIcon(icon: s.networkState.icon, color: netColor)
                        .equatable()
                        .frame(width: min(stageH * 1.12, u * 10.2), height: stageH * 0.78)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } readout: {
                if showLiveNet {
                    NetworkRateReadout(
                        downBytesPerSec: s.netDownBytesPerSec,
                        upBytesPerSec: s.netUpBytesPerSec,
                        numberSize: numSize * 0.45,
                        alignment: .leading,
                        matrixStyle: true,
                        downColor: MatrixPalette.netAccent,
                        upColor: Color(red: 0.96, green: 0.62, blue: 0.78)
                    )
                    .equatable()
                } else {
                    Text(s.networkState.title)
                        .font(SkinText.zh(u * 2.05 * min(textScale, 1.22), .bold))
                        .glow(netColor, radius: 5)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            verticalDivider

            // 列 5：存储（5×20 百格）
            compactColumn("存储", "SSD", diskColor, stageH: stageH, caption: "\(s.diskName) · 已用容量", captionSize: axisSize) {
                VStack(spacing: 6) {
                    MatrixDisk(pct: Int((diskRatio * 100).rounded()))
                        .equatable()
                    axis("0%", "", "100%", size: axisSize)
                }
            } readout: {
                Readout(value: String(format: "%.0f", diskRatio * 100), unit: "%", color: diskColor, numberSize: numSize, alignment: .leading, matrixStyle: true)
                    .equatable()
            }
        }
        .padding(.horizontal, u * 1.55)
        .padding(.vertical, u * 1.6)
    }

    /// 常规布局：严格对齐 `matrix-regular-nebula.png`
    private var regular: some View {
        let s = metrics.snapshot
        let dateEntry = CachedDateFormatters.entry(for: s.date)
        let hour = dateEntry.hour
        let minute = dateEntry.minute
        let cores = s.perCore.count > 1 ? s.perCore : Array(repeating: s.cpuTotal, count: 16)
        let memRatio = s.memoryTotalGB > 0 ? s.memoryUsedGB / s.memoryTotalGB : 0
        let diskRatio = s.diskTotalGB > 0 ? s.diskUsedGB / s.diskTotalGB : 0
        let cpuColor = MatrixPalette.loadColor(for: s.cpuTotal)
        let memColor = MatrixPalette.loadColor(for: memRatio)
        let diskColor = MatrixPalette.loadColor(for: diskRatio)
        let netColor = s.networkState.isAlarm ? MatrixPalette.red : MatrixPalette.netAccent
        let showLiveNet = s.shouldShowLiveTraffic(preference: networkPreference)
        let captionNet = netCaption(for: s, showLiveNet: showLiveNet)

        let u = baseU
        let stageH = min(size.height * 0.175, u * 6.8)
        let numSize = u * 2.65 * min(textScale, 1.24)
        let axisSize = max(14, u * 0.56 * min(textScale, 1.15))

        return VStack(alignment: .leading, spacing: 0) {
            // Hero 页首（严格对齐 `matrix-regular-nebula.png`：左侧大点阵时钟，右侧清爽“本地时间”+24H标尺）
            HStack(alignment: .bottom, spacing: u * 3.0) {
                VStack(alignment: .leading, spacing: u * 0.45) {
                    Text("\(dateEntry.compactMonthDayZh) \(dateEntry.weekdayZh)")
                        .font(SkinText.zh(max(16, u * 0.78 * min(textScale, 1.15)), .semibold))
                        .foregroundColor(Color(red: 0.82, green: 0.84, blue: 0.78))
                    MatrixClock(hour: hour, minute: minute, color: MatrixPalette.clockWhite)
                        .equatable()
                        .frame(width: min(size.width * 0.36, u * 21.5), height: u * 5.8)
                }
                Spacer(minLength: u * 2)
                VStack(alignment: .leading, spacing: u * 0.50) {
                    Text("本地时间")
                        .font(SkinText.zh(max(17, u * 0.85), .bold))
                        .foregroundColor(MatrixPalette.clockWhite)
                    Ruler24(hour: hour, minute: minute, labelSize: axisSize)
                        .equatable()
                }
                .frame(maxWidth: min(size.width * 0.32, u * 18.5))
                .padding(.bottom, u * 0.35)
            }
            .padding(.horizontal, u * 2.3)
            .padding(.top, u * 1.5)
            .padding(.bottom, u * 1.1)

            Rectangle().fill(Color(red: 0.40, green: 0.42, blue: 0.36).opacity(0.7)).frame(height: 1).padding(.horizontal, u * 2.3)

            // 第一行：4 项实时指标
            HStack(alignment: .center, spacing: 0) {
                regularCell("处理器", "CPU", cpuColor, stageH: stageH, caption: "\(cores.count) 核平均负载", captionSize: axisSize) {
                    VStack(spacing: 5) {
                        MatrixCPU(loads: cores, rows: 14)
                            .equatable()
                        axis("01", "核心", "\(cores.count)", size: axisSize)
                    }
                } readout: {
                    Readout(value: String(format: "%.0f", s.cpuTotal * 100), unit: "%", color: cpuColor, numberSize: numSize, alignment: .leading, matrixStyle: true)
                        .equatable()
                }
                gridVerticalDivider
                regularCell("内存", "RAM", memColor, stageH: stageH, caption: "已用容量 · \(Int((memRatio * 100).rounded()))%", captionSize: axisSize) {
                    VStack(spacing: 6) {
                        MatrixMemory(usedGBInt: Int(s.memoryUsedGB.rounded()), totalGBInt: Int(s.memoryTotalGB.rounded()))
                            .equatable()
                        axis("0", "", "\(Int(s.memoryTotalGB)) GB", size: axisSize)
                    }
                } readout: {
                    Readout(value: String(format: "%.0f", s.memoryUsedGB), unit: "/ \(Int(s.memoryTotalGB)) GB", color: memColor, numberSize: numSize, alignment: .leading, matrixStyle: true)
                        .equatable()
                }
                gridVerticalDivider
                regularCell("网络", "NET", netColor, stageH: stageH, caption: captionNet, captionSize: axisSize) {
                    if showLiveNet {
                        MatrixNetworkTrafficChart(
                            downHistory: s.netDownHistory,
                            upHistory: s.netUpHistory,
                            state: s.networkState,
                            labelSize: axisSize
                        )
                        .equatable()
                    } else {
                        DotMatrixIcon(icon: s.networkState.icon, color: netColor)
                            .equatable()
                            .frame(width: min(stageH * 1.15, u * 8.4), height: stageH * 0.80)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } readout: {
                    if showLiveNet {
                        NetworkRateReadout(
                            downBytesPerSec: s.netDownBytesPerSec,
                            upBytesPerSec: s.netUpBytesPerSec,
                            numberSize: numSize * 0.48,
                            alignment: .leading,
                            matrixStyle: true,
                            downColor: MatrixPalette.netAccent,
                            upColor: Color(red: 0.96, green: 0.62, blue: 0.78)
                        )
                        .equatable()
                    } else {
                        Text(s.networkState.title)
                            .font(SkinText.zh(u * 1.70 * min(textScale, 1.22), .bold))
                            .glow(netColor, radius: 5)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                gridVerticalDivider
                regularCell("存储", "SSD", diskColor, stageH: stageH, caption: "\(s.diskName) · 已用容量", captionSize: axisSize) {
                    VStack(spacing: 6) {
                        MatrixDisk(pct: Int((diskRatio * 100).rounded()))
                            .equatable()
                        axis("0%", "", "100%", size: axisSize)
                    }
                } readout: {
                    Readout(value: String(format: "%.0f", diskRatio * 100), unit: "%", color: diskColor, numberSize: numSize, alignment: .leading, matrixStyle: true)
                        .equatable()
                }
            }
            .padding(.horizontal, u * 1.5)
            .frame(maxHeight: .infinity)

            Rectangle().fill(Color(red: 0.45, green: 0.50, blue: 0.43).opacity(0.35)).frame(height: 1).padding(.horizontal, u * 2.3)

            // 第二行：4 项第二阶段占位（严格对齐 `matrix-regular-nebula.png`：空心线框电池、三点预留框）
            HStack(alignment: .top, spacing: 0) {
                matrixGhost("图形处理器", "GPU") {
                    Image(systemName: "square.grid.3x3")
                        .font(.system(size: u * 2.7, weight: .ultraLight))
                        .foregroundColor(.white.opacity(0.30))
                }
                gridVerticalDivider
                matrixGhost("电池", "BAT") {
                    OutlineBatteryGlyph()
                        .stroke(.white.opacity(0.34), style: StrokeStyle(lineWidth: 2.0, lineJoin: .round))
                        .frame(width: u * 4.6, height: u * 3.1)
                }
                gridVerticalDivider
                matrixGhost("功耗与温度", "PWR") {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: u * 2.8, weight: .ultraLight))
                        .foregroundColor(.white.opacity(0.30))
                }
                gridVerticalDivider
                matrixGhost("预留", "—") {
                    OutlineMoreBoxGlyph(size: u * 2.8, color: .white.opacity(0.34))
                }
            }
            .padding(.horizontal, u * 1.5)
            .padding(.bottom, u * 0.9)
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: 辅助容器

    private var verticalDivider: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.clear, Color(red: 0.66, green: 0.68, blue: 0.59).opacity(0.24), .clear], startPoint: .top, endPoint: .bottom))
            .frame(width: 1)
            .padding(.vertical, baseU * 1.6)
    }

    private var gridVerticalDivider: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.clear, Color(red: 0.66, green: 0.68, blue: 0.59).opacity(0.22), .clear], startPoint: .top, endPoint: .bottom))
            .frame(width: 1)
            .padding(.vertical, baseU * 0.8)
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
        .foregroundColor(Color(red: 0.65, green: 0.67, blue: 0.61))
        .lineLimit(1)
    }

    private func compactColumn<G: View, R: View>(
        _ zh: String,
        _ en: String,
        _ rule: Color,
        stageH: CGFloat,
        caption: String,
        captionSize: CGFloat,
        @ViewBuilder graphic: () -> G,
        @ViewBuilder readout: () -> R
    ) -> some View {
        VStack(alignment: .leading, spacing: baseU * 0.52) {
            MatrixColumnHeader(zh: zh, en: en, ruleColor: rule, baseUnit: baseU)
                .equatable()
            graphic()
                .frame(maxWidth: .infinity)
                .frame(height: stageH, alignment: .center)
            readout()
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: max(baseU * 3.1, baseU * 3.5 * min(textScale, 1.25)), alignment: .bottomLeading)
            Text(caption.isEmpty ? " " : caption)
                .font(SkinText.zh(captionSize, .medium))
                .foregroundColor(Color(red: 0.71, green: 0.73, blue: 0.67))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, baseU * 1.1)
    }

    private func regularCell<G: View, R: View>(
        _ zh: String,
        _ en: String,
        _ rule: Color,
        stageH: CGFloat,
        caption: String,
        captionSize: CGFloat,
        @ViewBuilder graphic: () -> G,
        @ViewBuilder readout: () -> R
    ) -> some View {
        VStack(alignment: .leading, spacing: baseU * 0.42) {
            MatrixColumnHeader(zh: zh, en: en, ruleColor: rule, baseUnit: baseU * 0.88)
                .equatable()
            graphic()
                .frame(maxWidth: .infinity)
                .frame(height: stageH, alignment: .center)
            readout()
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: max(baseU * 2.4, baseU * 2.75 * min(textScale, 1.25)), alignment: .bottomLeading)
            Text(caption.isEmpty ? " " : caption)
                .font(SkinText.zh(captionSize, .medium))
                .foregroundColor(Color(red: 0.71, green: 0.73, blue: 0.67))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, baseU * 1.05)
        .padding(.vertical, baseU * 0.65)
    }

    private func matrixGhost<Icon: View>(_ zh: String, _ en: String, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(alignment: .leading, spacing: baseU * 0.42) {
            MatrixColumnHeader(zh: zh, en: en, ruleColor: Color(red: 0.36, green: 0.39, blue: 0.34), baseUnit: baseU * 0.88, muted: true)
            icon()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 3) {
                Text("第二阶段")
                    .font(SkinText.zh(max(16, baseU * 0.92), .semibold))
                    .foregroundColor(Color(red: 0.58, green: 0.61, blue: 0.54))
                Text("尚未启用")
                    .font(SkinText.zh(max(13, baseU * 0.56), .regular))
                    .foregroundColor(Color(red: 0.55, green: 0.58, blue: 0.52).opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, baseU * 1.05)
        .padding(.vertical, baseU * 0.65)
    }
}

/// 皮肤 B 列标题：顶部 2 px 彩色规则线 + 中文靠左 + 英文靠右（≥ 14 px）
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
                Text(en)
                    .font(SkinText.caption(max(14, baseUnit * 0.68), .medium))
                    .foregroundColor(muted ? Color(red: 0.52, green: 0.55, blue: 0.49) : Color(red: 0.71, green: 0.73, blue: 0.67))
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
