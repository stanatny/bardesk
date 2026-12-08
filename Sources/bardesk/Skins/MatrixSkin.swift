import SwiftUI

// MARK: - B · 点阵刻度：点阵时钟 / 每核分段柱 / 内存亮格 / 百格磁盘 / 点阵网络图标

/// 5×7 点阵数字字模
enum DotFont {
    static let glyphs: [Character: [String]] = [
        "0": ["01110","10001","10011","10101","11001","10001","01110"],
        "1": ["00100","01100","00100","00100","00100","00100","01110"],
        "2": ["01110","10001","00001","00010","00100","01000","11111"],
        "3": ["11111","00010","00100","00010","00001","10001","01110"],
        "4": ["00010","00110","01010","10010","11111","00010","00010"],
        "5": ["11111","10000","11110","00001","00001","10001","01110"],
        "6": ["00110","01000","10000","11110","10001","10001","01110"],
        "7": ["11111","00001","00010","00100","01000","01000","01000"],
        "8": ["01110","10001","10001","01110","10001","10001","01110"],
        "9": ["01110","10001","10001","01111","00001","00010","01100"],
        ":": ["00000","00100","00100","00000","00100","00100","00000"],
    ]
}

/// 点阵文字（由 5×7 字模拼成）
struct DotMatrixText: View {
    let text: String
    let dot: CGFloat          // 单个点的大小
    let gap: CGFloat
    let color: Color

    var body: some View {
        HStack(alignment: .top, spacing: gap * 2 + dot) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, ch in
                if let rows = DotFont.glyphs[ch] {
                    VStack(alignment: .leading, spacing: gap) {
                        ForEach(0..<7, id: \.self) { r in
                            HStack(alignment: .top, spacing: gap) {
                                ForEach(0..<5, id: \.self) { c in
                                    let on = Array(rows[r])[c] == "1"
                                    RoundedRectangle(cornerRadius: dot * 0.2)
                                        .fill(on ? color : color.opacity(0.14))
                                        .frame(width: dot, height: dot)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// 点阵图标（位图字符串）
struct DotMatrixIcon: View {
    let rows: [String]
    let dot: CGFloat
    let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: dot * 0.3) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: dot * 0.3) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, ch in
                        RoundedRectangle(cornerRadius: dot * 0.22)
                            .fill(ch == "1" ? color : .clear)
                            .frame(width: dot, height: dot)
                    }
                }
            }
        }
        .shadow(color: color.opacity(0.5), radius: dot * 0.6)
    }

    static func bitmap(for icon: NetworkState.Icon) -> [String] {
        switch icon {
        case .wifi: return ["...1111111111...", "..111111111111..", ".11..........11.", "....11111111....", "...1111111111...", "..11........11..", ".....111111.....", "....11111111....", ".......11......."]
        case .wired: return [".11111111111111.", "11..11.11.11..11", "11..11.11.11..11", "1111111111111111", ".11111111111111.", "......1111......", "......1111......", "....11111111....", "..111111111111.."]
        case .cellular: return ["......11........", "......22........", "......11........", "..11..22..11....", "..11..22..11....", "..11..22..11....", "..11..22..11....", "................"]
        case .other: return ["....11111111....", "..111111111111..", ".11....11....11.", "11.....11.....11", "11.....11.....11", ".11....11....11.", "..111111111111..", "....11111111...."]
        case .waiting: return ["....11111111....", "..11........11..", ".11..........11.", ".11....11....11.", ".11....11....11.", ".11..........11.", "..11........11..", "....11111111...."]
        case .detecting: return ["....11111111....", "..11........11..", ".11..........11.", ".11....11....11.", ".11....11....11.", ".11..........11.", "..11........11..", "....11111111...."]
        case .disconnected: return ["11............11", ".11..........11.", "..11........11..", "...11......11...", "....11....11....", ".....11..11.....", "......1111......", ".....11..11.....", "....11......11.."]
        }
    }
}

/// 点阵时钟 + 24 小时标尺
struct MatrixClock: View {
    let date: Date
    let dot: CGFloat
    let showRuler: Bool
    var body: some View {
        let cal = Calendar.current
        let h = cal.component(.hour, from: date), m = cal.component(.minute, from: date)
        VStack(alignment: .leading, spacing: dot * 2.4) {
            DotMatrixText(text: String(format: "%02d:%02d", h, m), dot: dot, gap: dot * 0.34, color: Color(red: 0.95, green: 0.96, blue: 0.9))
            if showRuler { Ruler24(date: date, height: dot * 1.6) }
        }
    }
}

struct Ruler24: View {
    let date: Date
    let height: CGFloat
    var body: some View {
        let cal = Calendar.current
        let frac = (Double(cal.component(.hour, from: date)) + Double(cal.component(.minute, from: date)) / 60) / 24
        return GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                // 刻度：96 格，每 4 小时加长并标注
                ForEach(0..<96, id: \.self) { i in
                    let major = i % 16 == 0
                    Rectangle().fill(Theme.text.opacity(major ? 0.9 : 0.45))
                        .frame(width: 1, height: height * (major ? 0.55 : 0.32))
                        .offset(x: w * CGFloat(i) / 96, y: 0)
                }
                HStack(spacing: 0) {
                    ForEach([0, 12, 24], id: \.self) { hh in
                        Text(String(format: "%02d", hh)).font(SkinText.caption(height * 0.55)).foregroundColor(Theme.textMuted)
                            .frame(width: w / 2, alignment: hh == 0 ? .leading : (hh == 24 ? .trailing : .center))
                    }
                }
                .offset(y: height * 0.6)
                Triangle().fill(LoadColor.green).frame(width: height * 0.5, height: height * 0.35).offset(x: w * CGFloat(frac) - height * 0.25, y: -height * 0.05)
            }
            .frame(height: height * 1.4, alignment: .top)
        }
        .frame(height: height * 1.5)
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path(); p.move(to: CGPoint(x: rect.minX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY)); p.closeSubpath(); return p
    }
}

/// 每核一根分段柱（8 段），按负载点亮并变色
struct MatrixCPU: View {
    let loads: [Double]
    let rows: Int
    let height: CGFloat
    var body: some View {
        let n = max(loads.count, 1)
        let cellH = max((height - CGFloat(rows - 1) * 2) / CGFloat(rows), 2)
        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<n, id: \.self) { i in
                let load = i < loads.count ? loads[i] : 0
                let lit = Int((load * Double(rows)).rounded())
                VStack(spacing: 2) {
                    ForEach(0..<rows, id: \.self) { r in
                        let on = (rows - 1 - r) < lit
                        RoundedRectangle(cornerRadius: 1)
                            .fill(on ? LoadColor.color(for: load) : Theme.text.opacity(0.14))
                            .frame(maxWidth: .infinity).frame(height: cellH)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// 内存亮格：按总量划格，亮格 = 已用
struct MatrixMemory: View {
    let usedGB: Double
    let totalGB: Double
    let perRow: Int
    let height: CGFloat
    var body: some View {
        let total = max(Int(totalGB.rounded()), 1)
        let used = min(Int(usedGB.rounded()), total)
        let ratio = totalGB > 0 ? usedGB / totalGB : 0
        let level = LoadColor.color(for: ratio)
        let rows = Int(ceil(Double(total) / Double(perRow)))
        let cellH = max((height - CGFloat(rows - 1) * 4) / CGFloat(rows), 4)
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: 3) {
                    ForEach(0..<perRow, id: \.self) { c in
                        let idx = r * perRow + c
                        if idx < total {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(idx < used ? level : Theme.text.opacity(0.16))
                                .frame(maxWidth: .infinity).frame(height: cellH)
                        }
                    }
                }
            }
        }
    }
}

/// 百格磁盘：10×10，亮格 = 百分比
struct MatrixDisk: View {
    let ratio: Double
    let height: CGFloat
    var body: some View {
        let pct = Int((ratio * 100).rounded())
        let level = LoadColor.color(for: ratio)
        let cellH = max((height - 9 * 3) / 10, 3)
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(0..<10, id: \.self) { r in
                HStack(spacing: 3) {
                    ForEach(0..<10, id: \.self) { c in
                        RoundedRectangle(cornerRadius: 1)
                            .fill((r * 10 + c) < pct ? level : Theme.text.opacity(0.16))
                            .frame(maxWidth: .infinity).frame(height: cellH)
                    }
                }
            }
        }
    }
}

// MARK: - B 皮肤布局

struct MatrixSkinPage: View {
    @ObservedObject var metrics: MetricsService
    let layout: LayoutMode
    let unit: CGFloat
    let size: CGSize

    var body: some View {
        switch layout {
        case .compact: compact
        default: regular
        }
    }

    private var s: MetricsSnapshot { metrics.snapshot }
    private var hour: Int { Calendar.current.component(.hour, from: s.date) }
    private var minute: Int { Calendar.current.component(.minute, from: s.date) }
    private var cores: [Double] { s.perCore.count > 1 ? s.perCore : Array(repeating: s.cpuTotal, count: 16) }
    private var memRatio: Double { s.memoryTotalGB > 0 ? s.memoryUsedGB / s.memoryTotalGB : 0 }
    private var diskRatio: Double { s.diskTotalGB > 0 ? s.diskUsedGB / s.diskTotalGB : 0 }
    private var memColor: Color { LoadColor.color(for: memRatio) }
    private var diskColor: Color { LoadColor.color(for: diskRatio) }
    private var netColor: Color { s.networkState.isAlarm ? LoadColor.red : Color(red: 0.78, green: 0.75, blue: 0.98) }

    /// 紧凑布局：等宽五列，每列顶部一条彩色细线
    private var compact: some View {
        let u = unit
        return HStack(alignment: .top, spacing: 0) {
            column("本地时间", "24H", LoadColor.green, caption: "\(s.date.monthDayZh) \(s.date.weekdayZh)") {
                MatrixClock(date: s.date, dot: u * 0.42, showRuler: true)
            } readout: {
                EmptyView()
            }
            sep
            column("处理器", "CPU", LoadColor.green, caption: "\(cores.count) 核平均负载") {
                VStack(spacing: u * 0.25) {
                    MatrixCPU(loads: cores, rows: 8, height: u * 7.0)
                    axis("01", "核心", "\(cores.count)")
                }
            } readout: {
                Readout(value: String(format: "%.0f", s.cpuTotal * 100), unit: "%", color: LoadColor.color(for: s.cpuTotal), numberSize: u * 2.6)
            }
            sep
            column("内存", "RAM", LoadColor.yellow, caption: "已用容量 · \(Int(memRatio * 100))%") {
                VStack(spacing: u * 0.25) {
                    MatrixMemory(usedGB: s.memoryUsedGB, totalGB: s.memoryTotalGB, perRow: perRowCells, height: u * 7.0)
                    axis("0", "", "\(Int(s.memoryTotalGB)) GB")
                }
            } readout: {
                Readout(value: String(format: "%.0f", s.memoryUsedGB), unit: "/ \(Int(s.memoryTotalGB)) GB", color: memColor, numberSize: u * 2.6)
            }
            sep
            column("网络", "NET", Color(red: 0.78, green: 0.75, blue: 0.98), caption: nil) {
                DotMatrixIcon(rows: DotMatrixIcon.bitmap(for: s.networkState.icon), dot: u * 0.42, color: netColor).frame(maxWidth: .infinity)
            } readout: {
                Text(s.networkState.title).font(SkinText.zh(u * 1.9, .bold)).glow(netColor)
            }
            sep
            column("存储", "SSD", diskColor, caption: "\(s.diskName) · 已用容量") {
                VStack(spacing: u * 0.25) {
                    MatrixDisk(ratio: diskRatio, height: u * 7.0)
                    axis("0%", "", "100%")
                }
            } readout: {
                Readout(value: String(format: "%.0f", diskRatio * 100), unit: "%", color: diskColor, numberSize: u * 2.6)
            }
        }
        .padding(.horizontal, u * 1.6).padding(.top, u * 1.2)
    }

    private var perRowCells: Int {
        let total = Int(s.memoryTotalGB.rounded())
        return total <= 16 ? 8 : (total <= 48 ? 16 : 32)
    }

    /// 常规布局：点阵时钟页首 + 等宽等高 4×2
    private var regular: some View {
        let u = unit
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: u * 3) {
                VStack(alignment: .leading, spacing: u * 0.6) {
                    Text("\(s.date.monthDayZh) \(s.date.weekdayZh)").font(SkinText.zh(u * 0.8, .medium)).foregroundColor(Theme.text)
                    MatrixClock(date: s.date, dot: u * 0.62, showRuler: false)
                }
                .fixedSize()
                Spacer(minLength: u * 2)
                VStack(alignment: .leading, spacing: u * 0.4) {
                    Text("本地时间").font(SkinText.zh(u * 0.9, .bold)).foregroundColor(Theme.text)
                    Ruler24(date: s.date, height: u * 1.4)
                }
                .frame(maxWidth: u * 20)
                .padding(.top, u * 1.0)
            }
            .padding(.horizontal, u * 2.2).padding(.top, u * 1.6).padding(.bottom, u * 1.0)
            Rectangle().fill(Theme.text.opacity(0.14)).frame(height: 1).padding(.horizontal, u * 2.2)
            HStack(alignment: .top, spacing: 0) {
                gridCell("处理器", "CPU", LoadColor.green, caption: "\(cores.count) 核平均负载") {
                    VStack(spacing: u * 0.25) {
                        MatrixCPU(loads: cores, rows: 8, height: u * 6.4)
                        axis("01", "核心", "\(cores.count)")
                    }
                } readout: {
                    Readout(value: String(format: "%.0f", s.cpuTotal * 100), unit: "%", color: LoadColor.color(for: s.cpuTotal), numberSize: u * 2.2)
                }
                gridCell("内存", "RAM", LoadColor.yellow, caption: "已用容量 · \(Int(memRatio * 100))%") {
                    VStack(spacing: u * 0.25) {
                        MatrixMemory(usedGB: s.memoryUsedGB, totalGB: s.memoryTotalGB, perRow: perRowCells, height: u * 6.4)
                        axis("0", "", "\(Int(s.memoryTotalGB)) GB")
                    }
                } readout: {
                    Readout(value: String(format: "%.0f", s.memoryUsedGB), unit: "/ \(Int(s.memoryTotalGB)) GB", color: memColor, numberSize: u * 2.2)
                }
                gridCell("网络", "NET", Color(red: 0.78, green: 0.75, blue: 0.98), caption: nil) {
                    DotMatrixIcon(rows: DotMatrixIcon.bitmap(for: s.networkState.icon), dot: u * 0.52, color: netColor).frame(maxWidth: .infinity)
                } readout: {
                    Text(s.networkState.title).font(SkinText.zh(u * 1.6, .bold)).glow(netColor)
                }
                gridCell("存储", "SSD", diskColor, caption: "\(s.diskName) · 已用容量") {
                    VStack(spacing: u * 0.25) {
                        MatrixDisk(ratio: diskRatio, height: u * 6.4)
                        axis("0%", "", "100%")
                    }
                } readout: {
                    Readout(value: String(format: "%.0f", diskRatio * 100), unit: "%", color: diskColor, numberSize: u * 2.2)
                }
            }
            Rectangle().fill(Theme.text.opacity(0.14)).frame(height: 1).padding(.horizontal, u * 2.2)
            HStack(alignment: .top, spacing: 0) {
                ghost("图形处理器", "GPU", "square.grid.3x3")
                ghost("电池", "BAT", "battery.100.bolt")
                ghost("功耗与温度", "PWR", "waveform.path.ecg")
                ghost("预留", "–", "rectangle.dashed")
            }
            .padding(.bottom, u * 1.2)
        }
    }

    private var sep: some View {
        Rectangle().fill(LinearGradient(colors: [.clear, Color.white.opacity(0.16), .clear], startPoint: .top, endPoint: .bottom)).frame(width: 1, height: size.height * 0.72)
    }

    private func axis(_ left: String, _ middle: String, _ right: String) -> some View {
        HStack { Text(left); Spacer(); Text(middle); Spacer(); Text(right) }
            .font(SkinText.caption(unit * 0.6)).foregroundColor(Theme.textMuted)
    }

    private func column<G: View, R: View>(_ zh: String, _ en: String, _ rule: Color, caption: String?, @ViewBuilder graphic: () -> G, @ViewBuilder readout: () -> R) -> some View {
        VStack(alignment: .leading, spacing: unit * 0.55) {
            SkinHeader(zh: zh, en: en, unit: unit * 0.75, ruleColor: rule)
            graphic().frame(maxWidth: .infinity).frame(height: unit * 10.6, alignment: .top)
            readout().frame(maxWidth: .infinity, alignment: .leading)
            if let caption { Text(caption).font(SkinText.zh(unit * 0.72, .medium)).foregroundColor(Theme.textMuted).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, unit * 1.0)
    }

    private func gridCell<G: View, R: View>(_ zh: String, _ en: String, _ rule: Color, caption: String?, @ViewBuilder graphic: () -> G, @ViewBuilder readout: () -> R) -> some View {
        VStack(alignment: .leading, spacing: unit * 0.45) {
            SkinHeader(zh: zh, en: en, unit: unit * 0.75, ruleColor: rule)
            graphic().frame(maxWidth: .infinity).frame(height: unit * 9.2, alignment: .top)
            readout().frame(maxWidth: .infinity, alignment: .leading)
            if let caption { Text(caption).font(SkinText.zh(unit * 0.72, .medium)).foregroundColor(Theme.textMuted).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, unit * 1.1).padding(.vertical, unit * 1.0)
    }

    private func ghost(_ zh: String, _ en: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: unit * 0.6) {
            SkinHeader(zh: zh, en: en, unit: unit * 0.75, ruleColor: Theme.text.opacity(0.4))
            Image(systemName: symbol).font(.system(size: unit * 3.4, weight: .light)).foregroundColor(.white.opacity(0.28)).frame(maxWidth: .infinity, maxHeight: .infinity)
            Text("第二阶段").font(SkinText.zh(unit * 0.95, .bold)).foregroundColor(Theme.textMuted)
            Text("尚未启用").font(SkinText.zh(unit * 0.7, .regular)).foregroundColor(Theme.textMuted.opacity(0.8))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .padding(.horizontal, unit * 1.1).padding(.vertical, unit * 1.0)
        .overlay(alignment: .top) { Rectangle().fill(Theme.text.opacity(0.14)).frame(height: 1) }
    }
}
