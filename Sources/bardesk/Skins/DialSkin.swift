import SwiftUI

// MARK: - A · 刻度台：24 小时表盘 / 扇形核心仪表 / 堆叠内存层 / 同心弧磁盘 / 圆形网络仪表

/// 24 小时表盘
struct DialClock: View {
    let date: Date
    let size: CGFloat
    var body: some View {
        let cal = Calendar.current
        let h = cal.component(.hour, from: date), m = cal.component(.minute, from: date), s = cal.component(.second, from: date)
        let frac = (Double(h) + Double(m) / 60 + Double(s) / 3600) / 24
        let angle = frac * 360
        let r = size / 2
        return ZStack {
            Circle().fill(Color.white.opacity(0.03))
            Circle().strokeBorder(Theme.text.opacity(0.75), lineWidth: 1.5)
            // 刻度：60 格，每 6 小时一个主刻度
            ForEach(0..<96, id: \.self) { i in
                let a = Double(i) / 96 * 360 - 90
                let major = i % 24 == 0
                let len: CGFloat = major ? r * 0.16 : r * 0.07
                RoundedRectangle(cornerRadius: 0.5)
                    .fill(Theme.text.opacity(major ? 0.95 : 0.45))
                    .frame(width: major ? 2 : 1, height: len)
                    .offset(y: -r + len + r * 0.06)
                    .rotationEffect(.degrees(a))
            }
            // 24 小时数字：00 / 06 / 12 / 18（按角度平移，不旋转文字）
            ForEach([0, 6, 12, 18], id: \.self) { hh in
                let a = Double(hh) / 24 * 2 * Double.pi - Double.pi / 2
                Text(String(format: "%02d", hh)).font(SkinText.caption(r * 0.17)).foregroundColor(Theme.text)
                    .fixedSize()
                    .offset(x: cos(a) * r * 0.68, y: sin(a) * r * 0.68)
            }
            Text("24 H").font(SkinText.caption(r * 0.14)).foregroundColor(Theme.textMuted)
            // 指针
            RoundedRectangle(cornerRadius: 1).fill(Theme.text).frame(width: 2.5, height: r * 0.72)
                .offset(y: -r * 0.36).rotationEffect(.degrees(angle))
            Circle().fill(Theme.text).frame(width: r * 0.08, height: r * 0.08)
            Circle().fill(Color.black).frame(width: r * 0.035, height: r * 0.035)
        }
        .frame(width: size, height: size)
    }
}

/// 扇形核心仪表：16 个径向扇区（每核一个）+ 平均负载指针
struct DialCPU: View {
    let loads: [Double]
    let average: Double
    let size: CGFloat
    private let startAngle = -225.0   // 左下
    private let sweep = 270.0

    var body: some View {
        let r = size / 2
        let inner = r * 0.42
        let n = max(loads.count, 1)
        let per = sweep / Double(n)
        let gap = per * 0.18
        ZStack {
            ForEach(0..<n, id: \.self) { i in
                let load = i < loads.count ? loads[i] : 0
                Wedge(start: .degrees(startAngle + Double(i) * per + gap / 2),
                      end: .degrees(startAngle + Double(i + 1) * per - gap / 2),
                      inner: inner, outer: r * 0.93)
                    .fill(load > 0.02 ? LoadColor.color(for: load) : Theme.text.opacity(0.16))
            }
            // 外圈刻度
            ForEach(0..<48, id: \.self) { i in
                let a = startAngle + Double(i) / 48 * sweep
                RoundedRectangle(cornerRadius: 0.5).fill(Theme.text.opacity(0.35)).frame(width: 1, height: r * 0.06)
                    .offset(y: -r * 0.97).rotationEffect(.degrees(a + 90))
            }
            // 指针：指向平均负载
            let needleAngle = startAngle + average * sweep
            RoundedRectangle(cornerRadius: 1).fill(Theme.text).frame(width: 2.5, height: r * 0.78)
                .offset(y: -r * 0.39).rotationEffect(.degrees(needleAngle + 90))
            Circle().fill(Theme.netDown).frame(width: r * 0.1, height: r * 0.1).shadow(color: Theme.netDown.opacity(0.8), radius: 4)
            Text("\(n) CORES").font(SkinText.caption(r * 0.13)).foregroundColor(Theme.textMuted).offset(y: r * 0.22)
        }
        .frame(width: size, height: size)
    }
}

struct Wedge: Shape {
    let start: Angle
    let end: Angle
    let inner: CGFloat
    let outer: CGFloat
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.addArc(center: c, radius: outer, startAngle: start, endAngle: end, clockwise: false)
        p.addArc(center: c, radius: inner, startAngle: end, endAngle: start, clockwise: true)
        p.closeSubpath()
        return p
    }
}

/// 四层的容器（逐层向上、向右错位）
struct DialMemoryStack: View {
    let usedGB: Double
    let totalGB: Double
    let width: CGFloat
    var body: some View {
        let ratio = totalGB > 0 ? usedGB / totalGB : 0
        let level = LoadColor.color(for: ratio)
        let layerH = width * 0.12
        let skew = width * 0.2
        let lit = ratio * 4
        return ZStack(alignment: .bottomLeading) {
            ForEach(0..<4, id: \.self) { i in
                let fill = max(0, min(1, lit - Double(3 - i)))   // 从底层开始点亮
                ZStack {
                    Parallelogram(skew: skew).fill(Color.white.opacity(0.03))
                    if fill > 0 {
                        HatchedFill(skew: skew, fraction: fill, color: level)
                        Parallelogram(skew: skew).fill(level.opacity(0.18))
                            .mask(GeometryReader { geo in Parallelogram(skew: skew).fill(Color.black).scaleEffect(x: CGFloat(max(fill, 0.001)), anchor: .leading) })
                    }
                    Parallelogram(skew: skew).stroke(Theme.memory.opacity(0.9), lineWidth: 1.2)
                }
                .frame(width: width, height: layerH)
                .offset(x: CGFloat(i) * skew * 0.55, y: -CGFloat(i) * layerH * 1.5)
            }
        }
        .frame(width: width + skew * 1.65, height: layerH * 1.5 * 4, alignment: .bottomLeading)
    }
}

struct Parallelogram: Shape {
    let skew: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + skew, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - skew, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// 斜线图案（Shape，可被描边 / 裁剪 / 蒙版）
struct HatchLines: Shape {
    let spacing: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path()
        var x = -rect.height
        while x < rect.width {
            p.move(to: CGPoint(x: x, y: rect.height))
            p.addLine(to: CGPoint(x: x + rect.height, y: 0))
            x += spacing
        }
        return p
    }
}

/// 在平行四边形内按比例填充斜线
struct HatchedFill: View {
    let skew: CGFloat
    let fraction: Double
    let color: Color
    var body: some View {
        HatchLines(spacing: 5)
            .stroke(color, lineWidth: 1.5)
            .clipShape(Parallelogram(skew: skew))
            .mask(GeometryReader { geo in
                Parallelogram(skew: skew)
                    .fill(Color.black)
                    .scaleEffect(x: CGFloat(max(fraction, 0.001)), anchor: .leading)
            })
    }
}

/// 同心弧磁盘：多圈同心弧按占用比例累计点亮，中心标签与指针
struct DialDisk: View {
    let usedGB: Double
    let totalGB: Double
    let name: String
    let size: CGFloat
    private let rings = 5

    var body: some View {
        let ratio = totalGB > 0 ? usedGB / totalGB : 0
        let level = LoadColor.color(for: ratio)
        let r = size / 2
        let gapAngle = 60.0
        let start = 90.0 + gapAngle / 2, sweep = 360 - gapAngle
        ZStack {
            ForEach(0..<rings, id: \.self) { i in
                let radius = r * (0.36 + 0.14 * CGFloat(i))
                let ringFrac = max(0, min(1, ratio * Double(rings) - Double(i)))
                RingArc(start: .degrees(start), end: .degrees(start + sweep))
                    .stroke(Theme.text.opacity(0.14), style: StrokeStyle(lineWidth: r * 0.085, lineCap: .butt))
                    .frame(width: radius * 2, height: radius * 2)
                if ringFrac > 0 {
                    RingArc(start: .degrees(start), end: .degrees(start + sweep * ringFrac))
                        .stroke(level, style: StrokeStyle(lineWidth: r * 0.085, lineCap: .butt))
                        .frame(width: radius * 2, height: radius * 2)
                }
            }
            ForEach(0..<48, id: \.self) { i in
                let a = start + Double(i) / 48 * sweep
                RoundedRectangle(cornerRadius: 0.5).fill(Theme.text.opacity(0.35)).frame(width: 1, height: r * 0.05)
                    .offset(y: -r * 0.99).rotationEffect(.degrees(a))
            }
            Text(name.uppercased()).font(SkinText.caption(r * 0.13)).foregroundColor(Theme.text).frame(width: r * 0.5, height: r * 0.5)
                .background(Circle().fill(Color.black.opacity(0.55)))
            let na = start + ratio * sweep
            RoundedRectangle(cornerRadius: 1).fill(Theme.text).frame(width: 2, height: r * 0.5)
                .offset(y: -r * 0.55).rotationEffect(.degrees(na))
        }
        .frame(width: size, height: size)
    }
}

struct RingArc: Shape {
    let start: Angle
    let end: Angle
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2, startAngle: start, endAngle: end, clockwise: false)
        return p
    }
}

/// 圆形网络仪表：圆环内放连接图标，下方状态文字
struct DialNetwork: View {
    let state: NetworkState
    let size: CGFloat
    var body: some View {
        let color: Color = state.isAlarm ? LoadColor.red : (state.isConnected ? Theme.cpu : Theme.textMuted)
        ZStack {
            Circle().fill(Color.black.opacity(0.35))
            Circle().strokeBorder(color.opacity(0.9), lineWidth: 2)
                .shadow(color: color.opacity(0.6), radius: 8)
            Circle().strokeBorder(color.opacity(0.25), lineWidth: 6).padding(-size * 0.03)
            NetworkSymbol(state: state, size: size * 0.42, color: color)
        }
        .frame(width: size, height: size)
    }
}

/// 网络状态图标（两种皮肤共用的语义映射；A 用系统符号，B 用点阵）
struct NetworkSymbol: View {
    let state: NetworkState
    let size: CGFloat
    let color: Color
    var body: some View {
        Image(systemName: Self.symbolName(state.icon))
            .font(.system(size: size, weight: .semibold))
            .foregroundColor(color)
            .shadow(color: color.opacity(0.7), radius: size * 0.18)
    }

    static func symbolName(_ icon: NetworkState.Icon) -> String {
        switch icon {
        case .detecting: return "questionmark.circle"
        case .wifi: return "wifi"
        case .wired: return "cable.connector"
        case .cellular: return "antenna.radiowaves.left.and.right"
        case .other: return "globe"
        case .waiting: return "hourglass"
        case .disconnected: return "wifi.slash"
        }
    }
}

extension NetworkState {
    var isConnected: Bool { if case .connected = self { return true } else { return false } }
}

// MARK: - A 皮肤布局

struct DialSkinPage: View {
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

    /// 紧凑布局：等宽五列
    private var compact: some View {
        let u = unit
        return VStack(spacing: u * 0.4) {
            SkinTopBar(unit: u * 0.8, showBrand: true)
            HStack(alignment: .top, spacing: 0) {
                column("时间", "LOCAL", caption: "\(s.date.monthDayZh) · \(s.date.weekdayZh)") {
                    DialClock(date: s.date, size: u * 9.6)
                } readout: {
                    Text(String(format: "%02d:%02d", hour, minute)).font(SkinText.number(u * 3.2)).glow(.white)
                }
                divider
                column("处理器", "CPU", caption: "平均负载 · \(cores.count) 核心") {
                    DialCPU(loads: cores, average: s.cpuTotal, size: u * 10.2)
                } readout: {
                    Readout(value: String(format: "%.0f", s.cpuTotal * 100), unit: "%", color: LoadColor.color(for: s.cpuTotal), numberSize: u * 3.0)
                }
                divider
                column("内存", "MEMORY", caption: "统一内存 · 已用 \(Int(memRatio * 100))%") {
                    DialMemoryStack(usedGB: s.memoryUsedGB, totalGB: s.memoryTotalGB, width: u * 7.4)
                } readout: {
                    Readout(value: String(format: "%.0f", s.memoryUsedGB), unit: "/ \(Int(s.memoryTotalGB)) GB", color: memColor, numberSize: u * 3.0)
                }
                divider
                column("网络", "NETWORK", caption: "系统可用路径") {
                    DialNetwork(state: s.networkState, size: u * 7.6)
                } readout: {
                    Text(s.networkState.title).font(SkinText.zh(u * 1.8, .bold)).glow(netColor)
                }
                divider
                column("存储", "DISK", caption: String(format: "%.0f / %.0f GB · %@", s.diskUsedGB, s.diskTotalGB, s.diskName)) {
                    DialDisk(usedGB: s.diskUsedGB, totalGB: s.diskTotalGB, name: s.diskName == "Macintosh HD" ? "SSD" : s.diskName, size: u * 10.2)
                } readout: {
                    Readout(value: String(format: "%.0f", diskRatio * 100), unit: "%", color: diskColor, numberSize: u * 3.0)
                }
            }
            .padding(.horizontal, u * 1.6)
            Spacer(minLength: 0)
        }
        .padding(.top, u * 0.9)
    }

    /// 常规布局：页首时钟 + 等宽等高 4×2
    private var regular: some View {
        let u = unit
        return VStack(alignment: .leading, spacing: 0) {
            SkinTopBar(unit: u * 0.75, showBrand: true).padding(.top, u * 0.8)
            HStack(alignment: .center, spacing: u * 3) {
                VStack(alignment: .leading, spacing: u * 0.3) {
                    Text("\(s.date.monthDayZh) · \(s.date.weekdayZh)").font(SkinText.zh(u * 0.85, .semibold)).foregroundColor(Theme.text)
                    HStack(alignment: .firstTextBaseline, spacing: u * 0.2) {
                        Text(String(format: "%02d:%02d", hour, minute)).font(SkinText.number(u * 6.2)).glow(.white, radius: u * 1.2)
                        Text(String(format: ":%02d", second)).font(SkinText.number(u * 2.4)).foregroundColor(Theme.netDown)
                    }
                }
                Spacer()
                DialClock(date: s.date, size: u * 4.6)
                VStack(alignment: .leading, spacing: u * 0.55) {
                    progressRow("当日进度", dayProgress, unit: u)
                    progressRow("本周进度", weekProgress, unit: u)
                }
                .frame(width: u * 8.5)
            }
            .padding(.horizontal, u * 2.2).padding(.top, u * 1.0).padding(.bottom, u * 1.2)
            Rectangle().fill(Theme.text.opacity(0.14)).frame(height: 1).padding(.horizontal, u * 2.2)
            HStack(alignment: .top, spacing: 0) {
                gridCell("处理器", "CPU", caption: "平均负载 · \(cores.count) 核心") {
                    DialCPU(loads: cores, average: s.cpuTotal, size: u * 8.4).padding(.top, u * 0.8)
                } readout: {
                    Readout(value: String(format: "%.0f", s.cpuTotal * 100), unit: "%", color: LoadColor.color(for: s.cpuTotal), numberSize: u * 2.4)
                }
                gridCell("内存", "MEMORY", caption: "统一内存 · 已用 \(Int(memRatio * 100))%") {
                    DialMemoryStack(usedGB: s.memoryUsedGB, totalGB: s.memoryTotalGB, width: u * 6.4).padding(.top, u * 1.6)
                } readout: {
                    Readout(value: String(format: "%.0f", s.memoryUsedGB), unit: "/ \(Int(s.memoryTotalGB)) GB", color: memColor, numberSize: u * 2.4)
                }
                gridCell("网络", "NETWORK", caption: "系统可用路径") {
                    DialNetwork(state: s.networkState, size: u * 6.4).padding(.top, u * 1.0)
                } readout: {
                    Text(s.networkState.title).font(SkinText.zh(u * 1.6, .bold)).glow(netColor)
                }
                gridCell("存储", "DISK", caption: String(format: "%.0f / %.0f GB · %@", s.diskUsedGB, s.diskTotalGB, s.diskName)) {
                    DialDisk(usedGB: s.diskUsedGB, totalGB: s.diskTotalGB, name: s.diskName == "Macintosh HD" ? "SSD" : s.diskName, size: u * 8.4).padding(.top, u * 0.8)
                } readout: {
                    Readout(value: String(format: "%.0f", diskRatio * 100), unit: "%", color: diskColor, numberSize: u * 2.4)
                }
            }
            Rectangle().fill(Theme.text.opacity(0.14)).frame(height: 1).padding(.horizontal, u * 2.2)
            HStack(alignment: .top, spacing: 0) {
                ghost("图形处理器", "GPU", "square.3.layers.3d")
                ghost("电池", "BATTERY", "battery.100.bolt")
                ghost("功耗与温度", "THERMALS", "thermometer.medium")
                ghost("预留", "EXPANSION", "viewfinder")
            }
            .padding(.bottom, u * 1.2)
        }
    }

    // MARK: helpers
    private var hour: Int { Calendar.current.component(.hour, from: s.date) }
    private var minute: Int { Calendar.current.component(.minute, from: s.date) }
    private var second: Int { Calendar.current.component(.second, from: s.date) }
    private var cores: [Double] { s.perCore.count > 1 ? s.perCore : Array(repeating: s.cpuTotal, count: 16) }
    private var memRatio: Double { s.memoryTotalGB > 0 ? s.memoryUsedGB / s.memoryTotalGB : 0 }
    private var diskRatio: Double { s.diskTotalGB > 0 ? s.diskUsedGB / s.diskTotalGB : 0 }
    private var memColor: Color { LoadColor.color(for: memRatio) }
    private var diskColor: Color { LoadColor.color(for: diskRatio) }
    private var netColor: Color { s.networkState.isAlarm ? LoadColor.red : (s.networkState.isConnected ? Theme.cpu : Theme.textMuted) }
    private var dayProgress: Double { (Double(hour) * 3600 + Double(minute) * 60) / 86400 }
    private var weekProgress: Double { Double(Calendar.current.component(.weekday, from: s.date) - 1) / 7 + dayProgress / 7 }

    private var divider: some View {
        Rectangle().fill(LinearGradient(colors: [.clear, Color.white.opacity(0.16), .clear], startPoint: .top, endPoint: .bottom))
            .frame(width: 1, height: size.height * 0.72)
    }

    private func column<G: View, R: View>(_ zh: String, _ en: String, caption: String, @ViewBuilder graphic: () -> G, @ViewBuilder readout: () -> R) -> some View {
        VStack(alignment: .leading, spacing: unit * 0.5) {
            SkinHeader(zh: zh, en: en, unit: unit * 0.75, ruleColor: nil)
            graphic().frame(maxWidth: .infinity).frame(height: unit * 10.4)
            readout().frame(maxWidth: .infinity)
            Text(caption).font(SkinText.zh(unit * 0.72, .medium)).foregroundColor(Theme.textMuted).frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.horizontal, unit * 0.9)
        .padding(.top, unit * 0.6)
    }

    private func gridCell<G: View, R: View>(_ zh: String, _ en: String, caption: String, @ViewBuilder graphic: () -> G, @ViewBuilder readout: () -> R) -> some View {
        VStack(alignment: .leading, spacing: unit * 0.45) {
            SkinHeader(zh: zh, en: en, unit: unit * 0.75, ruleColor: nil)
            graphic().frame(maxWidth: .infinity).frame(height: unit * 9.4)
            readout().frame(maxWidth: .infinity)
            Text(caption).font(SkinText.zh(unit * 0.72, .medium)).foregroundColor(Theme.textMuted).frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, unit * 1.1).padding(.vertical, unit * 1.0)
    }

    private func ghost(_ zh: String, _ en: String, _ symbol: String) -> some View {
        PhaseTwoCell(title: "\(zh)  \(en)", subtitle: "尚未启用", symbol: symbol, unit: unit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, unit * 1.1).padding(.vertical, unit * 1.0)
            .overlay(alignment: .top) { Rectangle().fill(Theme.text.opacity(0.14)).frame(height: 1) }
    }

    private func progressRow(_ title: String, _ value: Double, unit: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: unit * 0.2) {
            HStack { Text(title).font(SkinText.zh(unit * 0.75, .medium)).foregroundColor(Theme.textMuted); Spacer(); Text(String(format: "%.0f%", value * 100)).font(SkinText.caption(unit * 0.72)).foregroundColor(Theme.text) }
            ProgressSegments(value: value, segments: title == "本周进度" ? 7 : 10, unit: unit)
        }
    }
}

struct ProgressSegments: View {
    let value: Double
    let segments: Int
    let unit: CGFloat
    var body: some View {
        HStack(spacing: unit * 0.18) {
            ForEach(0..<segments, id: \.self) { i in
                let segValue = value * Double(segments) - Double(i)
                Rectangle().fill(segValue > 0 ? Theme.text.opacity(0.85) : Theme.text.opacity(0.2)).frame(height: unit * 0.28)
            }
        }
    }
}

/// 列标题（中文 + 小号英文），可选顶部色条
struct SkinHeader: View {
    let zh: String
    let en: String
    let unit: CGFloat
    let ruleColor: Color?
    var body: some View {
        VStack(alignment: .leading, spacing: unit * 0.3) {
            if let ruleColor { Rectangle().fill(ruleColor).frame(height: 1.5) }
            HStack(alignment: .firstTextBaseline, spacing: unit * 0.3) {
                Text(zh).font(SkinText.zh(unit * 1.0, .bold)).foregroundColor(Theme.text)
                Text(en).font(SkinText.caption(unit * 0.72)).foregroundColor(Theme.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 顶部品牌条：≡ bardesk ｜ 内存总量 ｜ macOS
struct SkinTopBar: View {
    let unit: CGFloat
    let showBrand: Bool
    var body: some View {
        HStack(spacing: unit * 0.4) {
            if showBrand {
                Image(systemName: "chart.bar.fill").font(.system(size: unit * 0.9, weight: .bold)).foregroundColor(Theme.netDown)
                Text("bardesk").font(.system(size: unit * 1.1, weight: .bold, design: .rounded)).foregroundColor(Theme.text)
            }
            Spacer()
            Text("\(Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824)) GB").font(SkinText.caption(unit * 0.8)).foregroundColor(Theme.textMuted)
            Rectangle().fill(Theme.text.opacity(0.3)).frame(width: 1, height: unit * 1.0)
            Text("macOS").font(SkinText.caption(unit * 0.8)).foregroundColor(Theme.textMuted)
        }
        .padding(.horizontal, unit * 2.0)
    }
}
