import SwiftUI

/// 背景层：内置 Nebula 长条图，按 cover 铺满，叠暗色渐变保证文字对比
struct BackdropView: View {
    let theme: String
    var regular: Bool = false
    var body: some View {
        ZStack {
            Color(red: 0.02, green: 0.03, blue: 0.05)
            if let image = BackdropView.load(theme, regular: regular) {
                GeometryReader { geo in
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
            }
            LinearGradient(colors: [Color.black.opacity(0.35), Color.black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    /// 资源加载：不依赖 Bundle.module（打包成 .app 后它找不到会直接崩溃），按常见位置依次查找
    static func load(_ theme: String, regular: Bool = false) -> NSImage? {
        let suffix = regular ? "-1920x1088" : "-1920x480"
        let fm = FileManager.default
        var bundles: [Bundle] = [Bundle.main]
        for dir in [Bundle.main.resourceURL, Bundle.main.executableURL?.deletingLastPathComponent()] {
            guard let dir, let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            bundles.append(contentsOf: children.filter { $0.pathExtension == "bundle" }.compactMap(Bundle.init(url:)))
        }
        for name in [theme, "nebula", "aurora"] {
            for bundle in bundles {
                if let url = bundle.url(forResource: "\(name)\(suffix)", withExtension: "png", subdirectory: "Resources"),
                   let image = NSImage(contentsOf: url) {
                    return image
                }
            }
        }
        NSLog("[bardesk] background resource not found, using dark fallback")
        return nil
    }
}

/// 指标桌面：按适配档选择紧凑 / 常规布局
struct MetricsPage: View {
    @ObservedObject var metrics: MetricsService
    // 调试用：BARDESK_HIDE=chip,dimm,net,ssd,clock,backdrop,glow 隐藏对应元件（性能二分）
    private var hidden: Set<String> { Set((ProcessInfo.processInfo.environment["BARDESK_HIDE"] ?? "").split(separator: ",").map(String.init)) }
    let layout: LayoutMode
    let unit: CGFloat          // 基础单位（紧凑按屏高/24，常规按 /40）
    let size: CGSize
    var background: String = "nebula"

    var body: some View {
        ZStack {
            if !hidden.contains("backdrop") { BackdropView(theme: background, regular: layout == .regular) }
            switch layout {
            case .compact: compact
            default: regular
            }
        }
        .frame(width: size.width, height: size.height)
    }

    // MARK: - 紧凑布局（长条屏）：五列横排，列间渐隐细线
    private var compact: some View {
        let s = metrics.snapshot
        let u = unit
        let hidden = self.hidden
        return HStack(alignment: .center, spacing: 0) {
            if !hidden.contains("clock") {
                ClockView(date: s.date, numberSize: u * 4.2, captionSize: u * 0.75)
                    .frame(width: u * 12.5, alignment: .leading)
            }
            divider
            Group {
                if !hidden.contains("chip") {
                    VStack(spacing: u * 0.5) {
                        ChipView(loads: s.perCore.count > 1 ? s.perCore : Array(repeating: s.cpuTotal, count: 16), accent: Theme.cpu, size: u * 7.1)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(String(format: "%.0f", s.cpuTotal * 100)).font(Theme.number(u * 2.3)).glow(Theme.cpu)
                            Text("%").font(Theme.number(u * 0.9, weight: .semibold)).foregroundColor(Theme.textMuted)
                            Text("· \(max(s.perCore.count, 1))C").font(Theme.mono(u * 0.8)).foregroundColor(Theme.textMuted)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            divider
            Group {
                if !hidden.contains("dimm") {
                    VStack(spacing: u * 0.5) {
                        DimmView(usedGB: s.memoryUsedGB, totalGB: s.memoryTotalGB, sticks: 2, accent: Theme.memory, cellSize: u * 1.05)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(String(format: "%.1f", s.memoryUsedGB)).font(Theme.number(u * 2.8)).glow(Theme.memory)
                            Text(String(format: "/ %.0f GB", s.memoryTotalGB)).font(Theme.mono(u * 0.9)).foregroundColor(Theme.textMuted)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            divider
            Group {
                if !hidden.contains("net") {
                    NetworkView(down: s.netDownBytesPerSec, up: s.netUpBytesPerSec, history: s.netHistory,
                                rateFontSize: u * 1.9, height: u * 9.5)
                        .padding(.horizontal, u * 0.4)
                }
            }
            .frame(maxWidth: .infinity)
            divider
            Group {
                if !hidden.contains("ssd") {
                    VStack(spacing: u * 0.4) {
                        SSDView(usedGB: s.diskUsedGB, totalGB: s.diskTotalGB, name: s.diskName, accent: Theme.disk,
                                width: u * 11.0, height: u * 6.5, pctFontSize: u * 2.9)
                        Text(String(format: "%.0f GB OF %.0f GB", s.diskUsedGB, s.diskTotalGB))
                            .font(Theme.caption(u * 0.62)).foregroundColor(Theme.textMuted)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, u * 1.8)
    }

    // MARK: - 常规布局（标准屏）：Hero + 等宽等高 4×2 网格
    private var regular: some View {
        let s = metrics.snapshot
        let u = unit
        return VStack(alignment: .leading, spacing: u * 1.0) {
            HStack(alignment: .bottom) {
                ClockView(date: s.date, numberSize: u * 5.4, captionSize: u * 0.6, showDayProgress: false)
                Spacer()
                Text("● ONLINE").font(Theme.caption(u * 0.5)).foregroundColor(Theme.cpu)
            }
            .padding(.horizontal, u * 2.4)
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1)
            let columns = [GridItem(.flexible(), spacing: u * 0.8), GridItem(.flexible(), spacing: u * 0.8),
                           GridItem(.flexible(), spacing: u * 0.8), GridItem(.flexible(), spacing: u * 0.8)]
            LazyVGrid(columns: columns, alignment: .center, spacing: u * 0.8) {
                cell("CPU · \(max(s.perCore.count, 1)) CORES") {
                    ChipView(loads: s.perCore.count > 1 ? s.perCore : Array(repeating: s.cpuTotal, count: 16), accent: Theme.cpu, size: u * 7.4)
                } value: {
                    Text(String(format: "%.0f", s.cpuTotal * 100)).font(Theme.number(u * 1.95)).glow(Theme.cpu)
                    Text("% AVG").font(Theme.mono(u * 0.6)).foregroundColor(Theme.textMuted)
                }
                cell("MEMORY") {
                    DimmView(usedGB: s.memoryUsedGB, totalGB: s.memoryTotalGB, sticks: 4, accent: Theme.memory, cellSize: u * 0.8)
                } value: {
                    Text(String(format: "%.1f", s.memoryUsedGB)).font(Theme.number(u * 1.95)).glow(Theme.memory)
                    Text(String(format: "/ %.0f GB", s.memoryTotalGB)).font(Theme.mono(u * 0.6)).foregroundColor(Theme.textMuted)
                }
                cell("NETWORK · 30S") {
                    NetworkLanes(down: s.netDownBytesPerSec, up: s.netUpBytesPerSec, history: s.netHistory)
                        .frame(width: u * 9.4, height: u * 8.2)
                } value: {
                    let d = RateFormatter.string(s.netDownBytesPerSec), uu = RateFormatter.string(s.netUpBytesPerSec)
                    HStack(alignment: .firstTextBaseline, spacing: u * 0.45) {
                        Text("▼").font(.system(size: u * 0.8, weight: .bold)).foregroundColor(Theme.netDown)
                        Text(d.value).font(Theme.number(u * 1.5)).glow(Theme.netDown)
                        Text(d.unit).font(Theme.mono(u * 0.5)).foregroundColor(Theme.textMuted)
                        Text("▲").font(.system(size: u * 0.7, weight: .bold)).foregroundColor(Theme.netUp)
                        Text(uu.value).font(Theme.number(u * 1.5)).glow(Theme.netUp)
                        Text(uu.unit).font(Theme.mono(u * 0.5)).foregroundColor(Theme.netUp.opacity(0.8))
                    }
                    .lineLimit(1)
                }
                cell("DISK") {
                    VStack(spacing: u * 0.45) {
                        SSDView(usedGB: s.diskUsedGB, totalGB: s.diskTotalGB, name: s.diskName, accent: Theme.disk,
                                width: u * 8.0, height: u * 3.5, pctFontSize: u * 1.45)
                    }
                } value: {
                    Text(String(format: "%.0f", s.diskTotalGB)).font(Theme.number(u * 1.95)).glow(.white)
                    Text("GB TOTAL").font(Theme.mono(u * 0.6)).foregroundColor(Theme.textMuted)
                }
                ghostCell("GPU · PHASE 2") { ChipView(loads: Array(repeating: 0.08, count: 16), accent: Theme.netUp, size: u * 7.4) }
                ghostCell("BATTERY · PHASE 2") { SSDView(usedGB: 98, totalGB: 100, name: "POWER", accent: Theme.disk, width: u * 7.4, height: u * 7.4, pctFontSize: u * 2.0, showsCapacity: false) }
                ghostCell("POWER · PHASE 2") { RoundedRectangle(cornerRadius: u * 0.8).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 6])).foregroundColor(.white.opacity(0.35)).frame(width: u * 7.4, height: u * 7.4) }
                ghostCell("RESERVED · PHASE 2") { RoundedRectangle(cornerRadius: u * 0.8).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 6])).foregroundColor(.white.opacity(0.35)).frame(width: u * 7.4, height: u * 7.4) }
            }
            .padding(.horizontal, u * 1.2)
        }
        .padding(.vertical, u * 2.2)
    }

    private func cell<C: View, V: View>(_ title: String, @ViewBuilder content: () -> C, @ViewBuilder value: () -> V) -> some View {
        VStack(spacing: unit * 0.5) {
            Text(title).font(Theme.caption(unit * 0.48)).foregroundColor(Theme.textMuted).frame(maxWidth: .infinity, alignment: .leading)
            content().frame(maxHeight: .infinity)
            HStack(alignment: .firstTextBaseline, spacing: 6) { value() }
        }
        .padding(.horizontal, unit * 0.6)
    }

    private func ghostCell<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(spacing: unit * 0.5) {
            Text(title).font(Theme.caption(unit * 0.48)).foregroundColor(Theme.textMuted).frame(maxWidth: .infinity, alignment: .leading)
            content().frame(maxHeight: .infinity).opacity(0.42)
            Text("PHASE 2").font(Theme.caption(unit * 0.5)).foregroundColor(Theme.textMuted)
        }
        .padding(.horizontal, unit * 0.6)
    }

    private var divider: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.clear, Color.white.opacity(0.16), .clear], startPoint: .top, endPoint: .bottom))
            .frame(width: 1, height: size.height * 0.6)
    }
}
