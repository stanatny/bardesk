import SwiftUI

/// CPU 芯片：圆角外框 + 上下引脚 + 核心格（纯 SwiftUI 形状；阴影只加在整个网格一层，避免逐格模糊效果）
struct ChipView: View {
    let loads: [Double]
    let accent: Color
    let size: CGFloat

    private var columns: Int { loads.count <= 9 ? 3 : (loads.count <= 16 ? 4 : (loads.count <= 36 ? 6 : 8)) }
    private var rows: Int { Int(ceil(Double(max(loads.count, 1)) / Double(columns))) }
    private var grid: [Double] { loads + Array(repeating: 0.0, count: max(rows * columns - loads.count, 0)) }

    var body: some View {
        let pinLength = size * 0.06
        let gap = size * 0.045
        let padding = size * 0.09
        VStack(spacing: pinLength + gap * 0.1) {
            pinRow(count: columns * 3, pinLength: pinLength)
            HStack(spacing: pinLength + gap * 0.1) {
                pinColumn(count: 6, pinLength: pinLength)
                VStack(spacing: gap) {
                    ForEach(0..<rows, id: \.self) { r in
                        HStack(spacing: gap) {
                            ForEach(0..<columns, id: \.self) { c in
                                CoreCell(load: grid[r * columns + c], accent: accent)
                            }
                        }
                    }
                }
                .padding(padding)
                .background(RoundedRectangle(cornerRadius: size * 0.15, style: .continuous).fill(Color.white.opacity(0.03)))
                .overlay(RoundedRectangle(cornerRadius: size * 0.15, style: .continuous).strokeBorder(accent.opacity(0.55), lineWidth: 1.5))
                .shadow(color: accent.opacity(0.25), radius: size * 0.06)
                pinColumn(count: 6, pinLength: pinLength)
            }
            pinRow(count: columns * 3, pinLength: pinLength)
        }
        .frame(width: size, height: size)
    }

    private func pinRow(count: Int, pinLength: CGFloat) -> some View {
        HStack(spacing: pinLength * 1.4) {
            ForEach(0..<count, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 1).fill(accent.opacity(0.5)).frame(width: pinLength * 0.45, height: pinLength)
            }
        }
    }

    private func pinColumn(count: Int, pinLength: CGFloat) -> some View {
        VStack(spacing: pinLength * 1.6) {
            ForEach(0..<count, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 1).fill(accent.opacity(0.5)).frame(width: pinLength, height: pinLength * 0.45)
            }
        }
    }
}

/// 单个核心格：底部液面（无阴影；发光由整块一层承担）
struct CoreCell: View {
    let load: Double
    let accent: Color
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: geo.size.width * 0.18, style: .continuous).fill(accent.opacity(0.12))
                RoundedRectangle(cornerRadius: geo.size.width * 0.18, style: .continuous)
                    .fill(LoadColor.color(for: load))
                    .frame(height: max(geo.size.height * load, 1.5))
            }
            .overlay(RoundedRectangle(cornerRadius: geo.size.width * 0.18, style: .continuous).strokeBorder(accent.opacity(0.30), lineWidth: 1))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// 内存 DIMM 条：每格固定容量，亮 = 已用（纯形状）
struct DimmView: View {
    let usedGB: Double
    let totalGB: Double
    let sticks: Int
    let accent: Color
    let cellSize: CGFloat

    var body: some View {
        let cellsPerStick = 12
        let totalCells = sticks * cellsPerStick
        let usedCells = totalGB > 0 ? min(Int((usedGB / totalGB * Double(totalCells)).rounded(.down)), totalCells) : 0
        let ratio = totalGB > 0 ? usedGB / totalGB : 0
        let lit = LoadColor.color(for: ratio)
        return VStack(spacing: cellSize * 0.35) {
            ForEach(0..<sticks, id: \.self) { s in
                HStack(spacing: cellSize * 0.2) {
                    ForEach(0..<cellsPerStick, id: \.self) { c in
                        let index = s * cellsPerStick + c
                        RoundedRectangle(cornerRadius: 2)
                            .fill(index < usedCells ? lit : accent.opacity(0.12))
                            .frame(width: cellSize * 0.78, height: cellSize)
                    }
                }
                .padding(cellSize * 0.3)
                .background(RoundedRectangle(cornerRadius: cellSize * 0.25, style: .continuous).fill(accent.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: cellSize * 0.25, style: .continuous).strokeBorder(accent.opacity(0.35), lineWidth: 1))
                .shadow(color: usedCells > s * cellsPerStick ? lit.opacity(0.25) : .clear, radius: cellSize * 0.5)
            }
        }
    }
}

/// 磁盘 SSD：液面 = 占用；百分比固定在下 1/3 处，与填充高度无关
struct SSDView: View {
    let usedGB: Double
    let totalGB: Double
    let name: String
    let accent: Color
    let width: CGFloat
    let height: CGFloat
    var pctFontSize: CGFloat = 40
    var showsCapacity: Bool = true

    private var ratio: Double { totalGB > 0 ? min(max(usedGB / totalGB, 0), 1) : 0 }

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: height * 0.1, style: .continuous)
                .fill(Color.white.opacity(0.03))
            // 液面
            GeometryReader { geo in
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    let level = LoadColor.color(for: ratio)
                    LinearGradient(colors: [level.opacity(0.05), level.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                        .frame(height: max(geo.size.height * ratio, 0))
                        .overlay(alignment: .top) {
                            Rectangle().fill(level).frame(height: 2).shadow(color: level.opacity(0.8), radius: 6)
                        }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: height * 0.1, style: .continuous))
            // 标签行
            VStack {
                HStack {
                    Text(name.uppercased()).font(Theme.caption(height * 0.085)).foregroundColor(Theme.textMuted)
                    Spacer()
                    Text(showsCapacity ? String(format: "%.0f / %.0f GB", usedGB, totalGB) : "AC").font(Theme.caption(height * 0.085)).foregroundColor(Theme.textMuted)
                }
                .padding(.horizontal, height * 0.1)
                .padding(.top, height * 0.08)
                Spacer()
            }
            // 百分比：固定在下 1/3
            VStack {
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(String(format: "%.0f", ratio * 100)).font(Theme.number(pctFontSize))
                    Text("%").font(Theme.number(pctFontSize * 0.45, weight: .semibold)).foregroundColor(Theme.textMuted)
                }
                .glow(.white, radius: 8)
                .frame(maxWidth: .infinity)
                .padding(.bottom, height * 0.11)
            }
        }
        .frame(width: width, height: height)
        .overlay(
            RoundedRectangle(cornerRadius: height * 0.1, style: .continuous)
                .strokeBorder(accent.opacity(0.55), lineWidth: 1.5)
        )
    }
}

/// 时间：大数字 + 日期 + 一天进度条
struct ClockView: View {
    let date: Date
    let numberSize: CGFloat
    let captionSize: CGFloat
    var showDayProgress = true

    var body: some View {
        let cal = Calendar.current
        let h = cal.component(.hour, from: date), m = cal.component(.minute, from: date)
        let dayProgress = (Double(h) * 3600 + Double(m) * 60) / 86400
        VStack(alignment: .leading, spacing: numberSize * 0.14) {
            Text(date, format: .dateTime.weekday(.abbreviated).day().month())
                .font(Theme.caption(captionSize)).foregroundColor(Theme.textMuted)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(String(format: "%02d", h)).font(Theme.number(numberSize)).foregroundColor(Theme.text)
                Text(":").font(Theme.number(numberSize)).foregroundColor(Theme.netDown)
                Text(String(format: "%02d", m)).font(Theme.number(numberSize)).foregroundColor(Theme.text)
            }
            .shadow(color: Theme.netDown.opacity(0.35), radius: numberSize * 0.26)
            if showDayProgress {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule().fill(LinearGradient(colors: [.clear, Theme.netDown], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * dayProgress)
                    }
                }
                .frame(height: 4)
                Text(String(format: "%.0f%% OF DAY", dayProgress * 100))
                    .font(Theme.caption(captionSize * 0.9)).foregroundColor(Theme.textMuted)
            }
        }
    }
}
