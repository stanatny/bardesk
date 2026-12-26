import AppKit
import QuartzCore
import SwiftUI

// MARK: - A · 刻度台：12 小时三针表盘 + 外圈 24H 当日进度弧；其余模块对齐 `dial.js` + `dial-compact-nebula.png` / `dial-regular-nebula.png`

/// 12 小时表盘刻度（60 根刻度合并为两条 Path：12 根整点主刻度 + 48 根分秒细刻度）
private struct DialClockTicksShape: Shape {
    let major: Bool
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        var p = Path()
        for i in 0..<60 {
            let isMajor = i % 5 == 0
            if isMajor != major { continue }
            let angle = (Double(i) / 60.0 * 360.0 - 90.0) * .pi / 180.0
            let innerR = r * (major ? 0.785 : 0.855)
            let outerR = r * 0.905
            let cosA = CGFloat(cos(angle)), sinA = CGFloat(sin(angle))
            p.move(to: CGPoint(x: c.x + cosA * innerR, y: c.y + sinA * innerR))
            p.addLine(to: CGPoint(x: c.x + cosA * outerR, y: c.y + sinA * outerR))
        }
        return p
    }
}

/// 圆弧 Path（0° = 3 点钟，顺时针递增）
struct RingArc: Shape {
    let start: Angle
    let end: Angle
    var inset: CGFloat = 0
    func path(in rect: CGRect) -> Path {
        let radius = max(1, min(rect.width, rect.height) / 2 - inset)
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: radius, startAngle: start, endAngle: end, clockwise: false)
        return p
    }
}

/// Core Animation 驱动的三针表针视图（时针 / 分针 / 秒针由 GPU 平滑连续旋转，CPU 零增量开销；
/// 监听系统时钟校时、时区变更、休眠唤醒与窗口显隐，自动与系统墙钟保持毫秒级校准）
private final class ClockHandsNSView: NSView {
    override var isFlipped: Bool { true }

    private let hourLayer = CAShapeLayer()
    private let minuteLayer = CAShapeLayer()
    private let secondLayer = CAShapeLayer()
    private let hubOuterLayer = CAShapeLayer()
    private let hubPinLayer = CAShapeLayer()

    private var lastLayoutSize: CGSize = .zero
    private var lastSyncDate: Date = .distantPast
    private var lastSyncMediaTime: CFTimeInterval = 0
    private var lastSyncTimeZoneOffset: Int = Int.min
    private var systemObservers: [NSObjectProtocol] = []
    private var windowOcclusionObserver: NSObjectProtocol?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        setupLayers()
        installSystemObservers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for token in systemObservers {
            NotificationCenter.default.removeObserver(token)
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        if let token = windowOcclusionObserver {
            NotificationCenter.default.removeObserver(token)
        }
    }

    private func setupLayers() {
        guard let root = layer else { return }
        root.masksToBounds = false

        hourLayer.fillColor = nil
        hourLayer.strokeColor = NSColor(srgbRed: 0.929, green: 0.961, blue: 1.0, alpha: 1.0).cgColor
        hourLayer.lineCap = .round

        minuteLayer.fillColor = nil
        minuteLayer.strokeColor = NSColor(srgbRed: 0.796, green: 0.902, blue: 0.988, alpha: 1.0).cgColor
        minuteLayer.lineCap = .round

        secondLayer.fillColor = nil
        secondLayer.strokeColor = NSColor(srgbRed: 0.369, green: 0.894, blue: 0.965, alpha: 1.0).cgColor
        secondLayer.lineCap = .round

        hubOuterLayer.fillColor = NSColor(srgbRed: 0.094, green: 0.129, blue: 0.208, alpha: 1.0).cgColor
        hubOuterLayer.strokeColor = NSColor(srgbRed: 0.84, green: 0.92, blue: 0.99, alpha: 1.0).cgColor

        hubPinLayer.fillColor = NSColor(srgbRed: 0.369, green: 0.894, blue: 0.965, alpha: 1.0).cgColor
        hubPinLayer.strokeColor = nil

        for sub in [hourLayer, minuteLayer, secondLayer, hubOuterLayer, hubPinLayer] {
            sub.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            root.addSublayer(sub)
        }
    }

    private func installSystemObservers() {
        let onClockEvent: @Sendable (Notification) -> Void = { [weak self] _ in
            DispatchQueue.main.async {
                self?.syncToSystemClock(force: true)
            }
        }
        let nc = NotificationCenter.default
        systemObservers.append(nc.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: nil, using: onClockEvent))
        systemObservers.append(nc.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: nil, using: onClockEvent))
        systemObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil, using: onClockEvent))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let token = windowOcclusionObserver {
            NotificationCenter.default.removeObserver(token)
            windowOcclusionObserver = nil
        }
        if let win = window {
            windowOcclusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification,
                object: win,
                queue: .main
            ) { [weak self] _ in
                self?.syncToSystemClock(force: false)
            }
            syncToSystemClock(force: true)
        }
    }

    override func layout() {
        super.layout()
        let size = bounds.size
        guard size.width > 4, size.height > 4 else { return }
        if abs(size.width - lastLayoutSize.width) > 0.25 || abs(size.height - lastLayoutSize.height) > 0.25 {
            lastLayoutSize = size
            rebuildGeometry(for: size)
            syncToSystemClock(force: true)
        }
    }

    private func rebuildGeometry(for size: CGSize) {
        let r = min(size.width, size.height) / 2.0
        let center = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
        let box = CGRect(origin: .zero, size: size)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for sub in [hourLayer, minuteLayer, secondLayer, hubOuterLayer, hubPinLayer] {
            sub.bounds = box
            sub.position = center
        }

        // 时针：短粗冰白，止于 12/3/6/9 数字内侧
        let hourPath = CGMutablePath()
        hourPath.move(to: CGPoint(x: center.x, y: center.y + r * 0.11))
        hourPath.addLine(to: CGPoint(x: center.x, y: center.y - r * 0.45))
        hourLayer.path = hourPath
        hourLayer.lineWidth = max(2.6, r * 0.048)

        // 分针：修长银白，指向外圈刻度内缘
        let minutePath = CGMutablePath()
        minutePath.move(to: CGPoint(x: center.x, y: center.y + r * 0.14))
        minutePath.addLine(to: CGPoint(x: center.x, y: center.y - r * 0.65))
        minuteLayer.path = minutePath
        minuteLayer.lineWidth = max(1.8, r * 0.029)

        // 秒针：纤细青蓝，带配重尾，扫至刻度内缘
        let secondPath = CGMutablePath()
        secondPath.move(to: CGPoint(x: center.x, y: center.y + r * 0.20))
        secondPath.addLine(to: CGPoint(x: center.x, y: center.y - r * 0.77))
        secondLayer.path = secondPath
        secondLayer.lineWidth = max(1.15, r * 0.016)

        // 中心轴点：深海底 + 亮银环 + 青色轴芯
        let outerR = max(3.6, r * 0.056)
        hubOuterLayer.path = CGPath(ellipseIn: CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2), transform: nil)
        hubOuterLayer.lineWidth = max(1.4, r * 0.022)

        let pinR = max(1.6, r * 0.024)
        hubPinLayer.path = CGPath(ellipseIn: CGRect(x: center.x - pinR, y: center.y - pinR, width: pinR * 2, height: pinR * 2), transform: nil)

        CATransaction.commit()
    }

    /// 按当前系统时间精确校准三针初始角度与无限循环旋转动画；非强制调用时仅在漂移 ≥ 0.12s 或时区变化时重锚
    func syncToSystemClock(force: Bool) {
        let now = Date()
        let mediaNow = CACurrentMediaTime()
        let tzOffset = TimeZone.autoupdatingCurrent.secondsFromGMT(for: now)

        if !force, lastSyncDate != .distantPast {
            let wallElapsed = now.timeIntervalSince(lastSyncDate)
            let mediaElapsed = mediaNow - lastSyncMediaTime
            let hasAnimations = hourLayer.animation(forKey: "clock.hour") != nil
                && minuteLayer.animation(forKey: "clock.minute") != nil
                && secondLayer.animation(forKey: "clock.second") != nil
            if hasAnimations, abs(wallElapsed - mediaElapsed) < 0.12, tzOffset == lastSyncTimeZoneOffset {
                return
            }
        }

        let comps = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute, .second, .nanosecond], from: now)
        let sec = Double(comps.second ?? 0) + Double(comps.nanosecond ?? 0) / 1_000_000_000.0
        let minVal = Double(comps.minute ?? 0) + sec / 60.0
        let hourVal = Double((comps.hour ?? 0) % 12) + minVal / 60.0

        let secondAngle = (sec / 60.0) * 2.0 * .pi
        let minuteAngle = (minVal / 60.0) * 2.0 * .pi
        let hourAngle = (hourVal / 12.0) * 2.0 * .pi

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        applyRotation(to: hourLayer, startAngle: hourAngle, duration: 43_200.0, key: "clock.hour")
        applyRotation(to: minuteLayer, startAngle: minuteAngle, duration: 3_600.0, key: "clock.minute")
        applyRotation(to: secondLayer, startAngle: secondAngle, duration: 60.0, key: "clock.second")
        CATransaction.commit()

        lastSyncDate = now
        lastSyncMediaTime = mediaNow
        lastSyncTimeZoneOffset = tzOffset
    }

    private func applyRotation(to target: CAShapeLayer, startAngle: Double, duration: CFTimeInterval, key: String) {
        target.removeAnimation(forKey: key)
        target.transform = CATransform3DMakeRotation(CGFloat(startAngle), 0, 0, 1)
        let anim = CABasicAnimation(keyPath: "transform.rotation.z")
        anim.fromValue = startAngle
        anim.toValue = startAngle + 2.0 * .pi
        anim.duration = duration
        anim.repeatCount = .infinity
        anim.isRemovedOnCompletion = false
        anim.fillMode = .forwards
        target.add(anim, forKey: key)
    }
}

private struct ClockHandsLayerView: NSViewRepresentable {
    let size: CGFloat
    let syncMinuteKey: Int

    func makeNSView(context: Context) -> ClockHandsNSView {
        ClockHandsNSView(frame: CGRect(origin: .zero, size: CGSize(width: size, height: size)))
    }

    func updateNSView(_ nsView: ClockHandsNSView, context: Context) {
        nsView.syncToSystemClock(force: false)
    }
}

/// 离屏静态预览用三针（供 ImageRenderer 导出 PNG 时与实时 CA 表针像素一致）
private struct StaticClockHandsView: View {
    let hour: Int
    let minute: Int
    let second: Int
    let size: CGFloat

    var body: some View {
        let r = size / 2
        let secAngle = (Double(second) / 60.0 * 360.0 - 90.0) * .pi / 180.0
        let minAngle = ((Double(minute) + Double(second) / 60.0) / 60.0 * 360.0 - 90.0) * .pi / 180.0
        let hourAngle = ((Double(hour % 12) + Double(minute) / 60.0 + Double(second) / 3600.0) / 12.0 * 360.0 - 90.0) * .pi / 180.0

        ZStack {
            handPath(r: r, angle: hourAngle, back: 0.11, front: 0.45)
                .stroke(Color(red: 0.929, green: 0.961, blue: 1.0), style: StrokeStyle(lineWidth: max(2.6, r * 0.048), lineCap: .round))
            handPath(r: r, angle: minAngle, back: 0.14, front: 0.65)
                .stroke(Color(red: 0.796, green: 0.902, blue: 0.988), style: StrokeStyle(lineWidth: max(1.8, r * 0.029), lineCap: .round))
            handPath(r: r, angle: secAngle, back: 0.20, front: 0.77)
                .stroke(Color(red: 0.369, green: 0.894, blue: 0.965), style: StrokeStyle(lineWidth: max(1.15, r * 0.016), lineCap: .round))

            Circle()
                .fill(Color(red: 0.094, green: 0.129, blue: 0.208))
                .overlay(Circle().stroke(Color(red: 0.84, green: 0.92, blue: 0.99), lineWidth: max(1.4, r * 0.022)))
                .frame(width: max(7.2, r * 0.112), height: max(7.2, r * 0.112))
            Circle()
                .fill(Color(red: 0.369, green: 0.894, blue: 0.965))
                .frame(width: max(3.2, r * 0.048), height: max(3.2, r * 0.048))
        }
        .frame(width: size, height: size)
    }

    private func handPath(r: CGFloat, angle: Double, back: CGFloat, front: CGFloat) -> Path {
        Path { p in
            let cosA = CGFloat(cos(angle)), sinA = CGFloat(sin(angle))
            p.move(to: CGPoint(x: r - cosA * r * back, y: r - sinA * r * back))
            p.addLine(to: CGPoint(x: r + cosA * r * front, y: r + sinA * r * front))
        }
    }
}

/// 12 小时三针表盘 + 外圈 24H 当日进度弧（深海实底 `#182135` + 60 精细刻度 + 12/3/6/9 + AM/PM + CA 实时转动三针）
struct DialClock: View, Equatable {
    let hour: Int
    let minute: Int
    let size: CGFloat
    var staticSecond: Int? = nil

    @Environment(\.bardeskStaticRender) private var staticRender

    static func == (lhs: DialClock, rhs: DialClock) -> Bool {
        lhs.hour == rhs.hour && lhs.minute == rhs.minute && lhs.staticSecond == rhs.staticSecond && abs(lhs.size - rhs.size) < 0.5
    }

    var body: some View {
        let dayFrac = (Double(hour) + Double(minute) / 60.0) / 24.0
        let dayDeg = dayFrac * 360.0
        let arcRad = (dayDeg - 90.0) * .pi / 180.0
        let r = size / 2
        let faceR = r * 0.915
        let outerArcR = r * 0.965
        let labelFont = max(10.0, r * 0.15)
        let meridiem = hour < 12 ? "AM" : "PM"

        ZStack {
            // 深海蓝实底，避免背后星空噪点干扰刻度读数
            Circle()
                .fill(Color(red: 0.094, green: 0.129, blue: 0.208).opacity(0.92))
                .frame(width: faceR * 2, height: faceR * 2)
            Circle()
                .stroke(Color(red: 0.447, green: 0.529, blue: 0.624).opacity(0.85), lineWidth: 1.1)
                .frame(width: faceR * 2, height: faceR * 2)
            Circle()
                .stroke(Color(red: 0.282, green: 0.341, blue: 0.451).opacity(0.65), lineWidth: 0.8)
                .frame(width: r * 1.66, height: r * 1.66)

            // 60 根标准表盘刻度（2 条 Path：48 细刻度 + 12 整点主刻度）
            DialClockTicksShape(major: false)
                .stroke(Color(red: 0.40, green: 0.50, blue: 0.60).opacity(0.80), lineWidth: 1.0)
            DialClockTicksShape(major: true)
                .stroke(Color(red: 0.78, green: 0.84, blue: 0.91).opacity(0.92), lineWidth: 1.7)

            // 外圈细锐 24H 当日进度弧 + 小白珠
            if dayFrac > 0.002 {
                RingArc(start: .degrees(-90), end: .degrees(-90 + dayDeg))
                    .stroke(Color(red: 0.659, green: 0.827, blue: 0.933), style: StrokeStyle(lineWidth: max(1.8, r * 0.028), lineCap: .round))
                    .frame(width: outerArcR * 2, height: outerArcR * 2)
                Circle()
                    .fill(Color(red: 0.93, green: 0.97, blue: 1.0))
                    .frame(width: max(3.5, r * 0.052), height: max(3.5, r * 0.052))
                    .offset(x: CGFloat(cos(arcRad)) * outerArcR, y: CGFloat(sin(arcRad)) * outerArcR)
            }

            if size >= 72 {
                // 12 / 3 / 6 / 9 标准 12 小时数字
                ForEach([(12, 0.0), (3, 90.0), (6, 180.0), (9, 270.0)], id: \.0) { num, deg in
                    let a = (deg - 90.0) * .pi / 180.0
                    Text("\(num)")
                        .font(SkinText.caption(labelFont, .semibold))
                        .foregroundColor(Color(red: 0.76, green: 0.82, blue: 0.90))
                        .fixedSize()
                        .offset(x: CGFloat(cos(a)) * r * 0.64, y: CGFloat(sin(a)) * r * 0.64)
                }

                // 轻量 AM / PM 标记，区分上午 / 下午且不抢主读数
                Text(meridiem)
                    .font(SkinText.caption(max(8.5, r * 0.12), .medium))
                    .foregroundColor(Color(red: 0.545, green: 0.647, blue: 0.737).opacity(0.88))
                    .offset(y: r * 0.30)
            }

            // 三针表针层：真机窗口走零 CPU Core Animation 平滑转动，离屏导出走静态 Path
            if staticRender {
                StaticClockHandsView(hour: hour, minute: minute, second: staticSecond ?? 0, size: size)
            } else {
                ClockHandsLayerView(size: size, syncMinuteKey: hour * 60 + minute)
                    .frame(width: size, height: size)
            }
        }
        .frame(width: size, height: size)
    }
}

/// CPU 扇形仪表的导轨与外圈刻度（对齐 `dial.js` 4 道同心细弧 + 外圈边界 + 47 根外刻度）
private struct DialCPUGuideShape: Shape {
    enum Layer { case arcs, minorTicks, majorTicks }
    let layer: Layer
    private let startDeg = -205.0    // -90 - 115
    private let sweepDeg = 230.0

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.15)
        let r = min(rect.width, rect.height) * 0.50
        var p = Path()
        switch layer {
        case .arcs:
            for frac in [0.40, 0.52, 0.64, 0.76, 0.88, 0.94] as [CGFloat] {
                p.addArc(center: c, radius: r * frac, startAngle: .degrees(startDeg), endAngle: .degrees(startDeg + sweepDeg), clockwise: false)
            }
        case .minorTicks:
            for i in 0...46 where i % 5 != 0 {
                let a = (startDeg + Double(i) / 46.0 * sweepDeg) * .pi / 180.0
                let cosA = CGFloat(cos(a)), sinA = CGFloat(sin(a))
                p.move(to: CGPoint(x: c.x + cosA * r * 0.99, y: c.y + sinA * r * 0.99))
                p.addLine(to: CGPoint(x: c.x + cosA * r * 1.03, y: c.y + sinA * r * 1.03))
            }
        case .majorTicks:
            for i in 0...46 where i % 5 == 0 {
                let a = (startDeg + Double(i) / 46.0 * sweepDeg) * .pi / 180.0
                let cosA = CGFloat(cos(a)), sinA = CGFloat(sin(a))
                p.move(to: CGPoint(x: c.x + cosA * r * 0.96, y: c.y + sinA * r * 0.96))
                p.addLine(to: CGPoint(x: c.x + cosA * r * 1.04, y: c.y + sinA * r * 1.04))
            }
        }
        return p
    }
}

/// CPU 扇形背景槽（固定核心数，静态 Equatable 仅绘制一次）
private struct DialCPUTrackShape: Shape {
    let coreCount: Int
    private let startDeg = -202.0
    private let sweepDeg = 224.0

    func path(in rect: CGRect) -> Path {
        let n = max(coreCount, 1)
        let c = CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.15)
        let r = min(rect.width, rect.height) * 0.50
        let innerR = r * 0.465
        let outerR = r * 0.89
        let stepDeg = n > 1 ? sweepDeg / Double(n - 1) : 0
        var p = Path()
        for i in 0..<n {
            let a = (n > 1 ? (startDeg + Double(i) * stepDeg) : -90.0) * .pi / 180.0
            let cosA = CGFloat(cos(a)), sinA = CGFloat(sin(a))
            p.move(to: CGPoint(x: c.x + cosA * innerR, y: c.y + sinA * innerR))
            p.addLine(to: CGPoint(x: c.x + cosA * outerR, y: c.y + sinA * outerR))
        }
        return p
    }
}

/// CPU 扇形仪表的静态导轨、外刻度与 "N CORES" 标签（不随负载变化重绘）
private struct DialCPUStaticOverlay: View, Equatable {
    let coreCount: Int
    let size: CGFloat

    static func == (lhs: DialCPUStaticOverlay, rhs: DialCPUStaticOverlay) -> Bool {
        lhs.coreCount == rhs.coreCount && abs(lhs.size - rhs.size) < 0.5
    }

    var body: some View {
        let r = size * 0.50
        let cyOffset = size * 0.15
        ZStack {
            DialCPUGuideShape(layer: .arcs)
                .stroke(Color(red: 0.08, green: 0.12, blue: 0.18).opacity(0.85), lineWidth: 1.4)
            DialCPUGuideShape(layer: .arcs)
                .stroke(Color(red: 0.46, green: 0.62, blue: 0.60).opacity(0.55), lineWidth: 0.75)
            DialCPUGuideShape(layer: .minorTicks)
                .stroke(Color(red: 0.35, green: 0.45, blue: 0.46).opacity(0.8), lineWidth: 1.0)
            DialCPUGuideShape(layer: .majorTicks)
                .stroke(Color(red: 0.70, green: 0.81, blue: 0.78).opacity(0.9), lineWidth: 1.2)
            // 小表盘已在下方说明核心数，避免重复标签与指针相交。
            if size >= 130 {
                Text("\(coreCount) CORES")
                    .font(SkinText.caption(max(13, r * 0.145), .medium))
                    .foregroundColor(Color(red: 0.714, green: 0.812, blue: 0.780))
                    .offset(y: cyOffset + r * 0.39)
            }
        }
    }
}

private struct DialCPUStaticTrack: View, Equatable {
    let coreCount: Int
    let barWidth: CGFloat

    static func == (lhs: DialCPUStaticTrack, rhs: DialCPUStaticTrack) -> Bool {
        lhs.coreCount == rhs.coreCount && abs(lhs.barWidth - rhs.barWidth) < 0.25
    }

    var body: some View {
        DialCPUTrackShape(coreCount: coreCount)
            .stroke(Color(red: 0.208, green: 0.294, blue: 0.318).opacity(0.75), style: StrokeStyle(lineWidth: barWidth, lineCap: .butt))
    }
}

/// CPU 逐核连续径向柱（按量化 0...200 负载值绘制，对齐 `dial-compact-nebula.png`）
private struct DialCPUBarsShape: Shape {
    let quantizedLoads: [UInt8]
    enum Bucket { case green, yellow, red, tip }
    let bucket: Bucket

    private let startDeg = -202.0
    private let sweepDeg = 224.0

    func path(in rect: CGRect) -> Path {
        let n = max(quantizedLoads.count, 1)
        let c = CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.15)
        let r = min(rect.width, rect.height) * 0.50
        let innerR = r * 0.465
        let outerR = r * 0.89
        let span = outerR - innerR
        let stepDeg = n > 1 ? sweepDeg / Double(n - 1) : 0

        var p = Path()
        for i in 0..<quantizedLoads.count {
            let q = quantizedLoads[i]
            guard q > 2 else { continue } // > 0.01
            let load = Double(q) / 200.0
            let match: Bool = {
                switch bucket {
                case .green: return load < 0.60
                case .yellow: return load >= 0.60 && load < 0.85
                case .red: return load >= 0.85
                case .tip: return true
                }
            }()
            guard match else { continue }

            let angleDeg = n > 1 ? (startDeg + Double(i) * stepDeg) : -90.0
            let a = angleDeg * .pi / 180.0
            let cosA = CGFloat(cos(a)), sinA = CGFloat(sin(a))
            let fillEnd = innerR + max(span * 0.10, span * CGFloat(load))

            if bucket == .tip {
                let tipStart = fillEnd
                let tipEnd = min(outerR, fillEnd + max(2.0, r * 0.022))
                p.move(to: CGPoint(x: c.x + cosA * tipStart, y: c.y + sinA * tipStart))
                p.addLine(to: CGPoint(x: c.x + cosA * tipEnd, y: c.y + sinA * tipEnd))
            } else {
                p.move(to: CGPoint(x: c.x + cosA * innerR, y: c.y + sinA * innerR))
                p.addLine(to: CGPoint(x: c.x + cosA * fillEnd, y: c.y + sinA * fillEnd))
            }
        }
        return p
    }
}

/// 扇形核心仪表：连续径向核心柱 + 静态 4 道同心圆弧网 + 平均负载指针 + 底部 `N CORES`
struct DialCPU: View, Equatable {
    let quantizedLoads: [UInt8]
    let quantizedAvg: UInt16
    let size: CGFloat
    private let hasGreen: Bool
    private let hasYellow: Bool
    private let hasRed: Bool

    private let startDeg = -205.0
    private let sweepDeg = 230.0

    init(loads: [Double], average: Double, size: CGFloat) {
        self.size = size
        var g = false, y = false, r = false
        self.quantizedLoads = loads.map { raw in
            let clamped = max(0, min(1, raw))
            let q = UInt8(min(200, max(0, Int((clamped * 200.0).rounded()))))
            if q > 2 {
                if clamped < 0.60 { g = true } else if clamped < 0.85 { y = true } else { r = true }
            }
            return q
        }
        self.quantizedAvg = UInt16(min(400, max(0, Int((max(0, min(1, average)) * 400.0).rounded()))))
        self.hasGreen = g
        self.hasYellow = y
        self.hasRed = r
    }

    static func == (lhs: DialCPU, rhs: DialCPU) -> Bool {
        lhs.quantizedLoads == rhs.quantizedLoads
            && lhs.quantizedAvg == rhs.quantizedAvg
            && abs(lhs.size - rhs.size) < 0.5
    }

    var body: some View {
        let n = max(quantizedLoads.count, 1)
        let r = size * 0.50
        let barW = max(4.2, min(9.0, (r * 1.40) / CGFloat(n)))
        let average = Double(quantizedAvg) / 400.0
        let needleAngle = (startDeg + average * sweepDeg) * .pi / 180.0
        let cyOffset = size * 0.15

        ZStack {
            // 静态底层背景槽
            DialCPUStaticTrack(coreCount: n, barWidth: barW)
                .equatable()

            // 逐核连续径向负载柱（仅实例化非空色桶）
            if hasGreen {
                DialCPUBarsShape(quantizedLoads: quantizedLoads, bucket: .green)
                    .stroke(Color(red: 0.451, green: 0.894, blue: 0.725), style: StrokeStyle(lineWidth: barW, lineCap: .butt))
            }
            if hasYellow {
                DialCPUBarsShape(quantizedLoads: quantizedLoads, bucket: .yellow)
                    .stroke(Color(red: 1.000, green: 0.808, blue: 0.447), style: StrokeStyle(lineWidth: barW, lineCap: .butt))
            }
            if hasRed {
                DialCPUBarsShape(quantizedLoads: quantizedLoads, bucket: .red)
                    .stroke(Color(red: 1.000, green: 0.565, blue: 0.541), style: StrokeStyle(lineWidth: barW, lineCap: .butt))
            }
            if hasGreen || hasYellow || hasRed {
                DialCPUBarsShape(quantizedLoads: quantizedLoads, bucket: .tip)
                    .stroke(Color(red: 0.937, green: 1.0, blue: 0.945), style: StrokeStyle(lineWidth: barW, lineCap: .butt))
            }

            // 静态同心弧、外刻度与 "N CORES"
            DialCPUStaticOverlay(coreCount: n, size: size)
                .equatable()

            // 平均负载指针 + 中心双层轴点
            Path { p in
                let cx = size / 2, cy = size / 2 + cyOffset
                let cosA = CGFloat(cos(needleAngle)), sinA = CGFloat(sin(needleAngle))
                p.move(to: CGPoint(x: cx - cosA * r * 0.08, y: cy - sinA * r * 0.08))
                p.addLine(to: CGPoint(x: cx + cosA * r * 0.86, y: cy + sinA * r * 0.86))
            }
            .stroke(Color(red: 0.898, green: 1.0, blue: 0.937), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))

            Circle()
                .fill(Color(red: 0.161, green: 0.271, blue: 0.243))
                .overlay(Circle().stroke(Color(red: 0.765, green: 0.969, blue: 0.871), lineWidth: 1.8))
                .frame(width: max(9, r * 0.12), height: max(9, r * 0.12))
                .offset(y: cyOffset)
        }
        .frame(width: size, height: size)
    }
}

/// 严格按 `dial.js` 3D 等轴测投影绘制四层堆叠统一内存板（倾斜 11°、垂直正堆叠、每层 2×16 独立内存芯片格 + 正面厚度条）
private struct IsometricMemoryShape: Shape {
    let ratio: Double
    enum Part { case topFace, frontFace, rightFace, unlitCells, litCells, frontBar, outline }
    let part: Part

    // 设计稿原坐标系：viewBox 300×220，tx=34, ty=108, sx=14.6, sy=3.0, dx=4.0, dy=-2.6
    private func project(_ i: CGFloat, _ j: CGFloat, _ z: CGFloat, in rect: CGRect) -> CGPoint {
        let scale = min(rect.width / 240.0, rect.height / 172.0)
        let ox = rect.midX - 150.0 * scale
        let oy = rect.midY - 108.0 * scale
        let x = 34.0 + 14.6 * i + 4.0 * j
        let y = 108.0 - 3.0 * i - 2.6 * j + z
        return CGPoint(x: ox + x * scale, y: oy + y * scale)
    }

    private func addQuad(_ p: inout Path, _ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) {
        p.move(to: a)
        p.addLine(to: b)
        p.addLine(to: c)
        p.addLine(to: d)
        p.closeSubpath()
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let clamped = max(0, min(1, ratio))
        let totalCells = 128.0       // 4 层 × 32 格，与设计稿颗粒密度完全一致
        let usedCells = clamped * totalCells

        for layer in 0..<4 {
            let z: CGFloat = 82.0 - CGFloat(layer) * 26.0
            let layerActive = max(0, min(32.0, usedCells - Double(layer) * 32.0))
            let activeInt = Int(layerActive.rounded())

            switch part {
            case .topFace:
                addQuad(&p, project(0, 0, z, in: rect), project(14, 0, z, in: rect), project(14, 6, z, in: rect), project(0, 6, z, in: rect))
            case .frontFace:
                addQuad(&p, project(0, 0, z, in: rect), project(14, 0, z, in: rect), project(14, 0, z + 6, in: rect), project(0, 0, z + 6, in: rect))
            case .rightFace:
                addQuad(&p, project(14, 0, z, in: rect), project(14, 6, z, in: rect), project(14, 6, z + 6, in: rect), project(14, 0, z + 6, in: rect))
            case .outline:
                addQuad(&p, project(0, 0, z, in: rect), project(14, 0, z, in: rect), project(14, 6, z, in: rect), project(0, 6, z, in: rect))
                addQuad(&p, project(0, 0, z, in: rect), project(14, 0, z, in: rect), project(14, 0, z + 6, in: rect), project(0, 0, z + 6, in: rect))
                addQuad(&p, project(14, 0, z, in: rect), project(14, 6, z, in: rect), project(14, 6, z + 6, in: rect), project(14, 0, z + 6, in: rect))
            case .frontBar:
                if layerActive > 0.2 {
                    let frac = CGFloat(layerActive / 32.0)
                    addQuad(&p, project(0, 0, z + 1.4, in: rect), project(14 * frac, 0, z + 1.4, in: rect), project(14 * frac, 0, z + 4.3, in: rect), project(0, 0, z + 4.3, in: rect))
                }
            case .unlitCells, .litCells:
                for c in 0..<16 {
                    for r in 0..<2 {
                        let isOn = (c * 2 + r) < activeInt
                        if (part == .litCells) != isOn { continue }
                        let ii: CGFloat = 0.55 + CGFloat(c) * 0.817
                        let jj: CGFloat = 0.65 + CGFloat(r) * 2.45
                        addQuad(
                            &p,
                            project(ii, jj, z - 0.3, in: rect),
                            project(ii + 0.64, jj, z - 0.3, in: rect),
                            project(ii + 0.64, jj + 1.83, z - 0.3, in: rect),
                            project(ii, jj + 1.83, z - 0.3, in: rect)
                        )
                    }
                }
            }
        }
        return p
    }
}

/// 四层 3D 等轴测堆叠内存（逐层由底向上点亮芯片格，与 `dial-compact-nebula.png` 一致）
struct DialMemoryStack: View, Equatable {
    let usedTenthGB: Int
    let totalGB: Double
    let size: CGSize

    static func == (lhs: DialMemoryStack, rhs: DialMemoryStack) -> Bool {
        lhs.usedTenthGB == rhs.usedTenthGB && Int(lhs.totalGB) == Int(rhs.totalGB)
            && abs(lhs.size.width - rhs.size.width) < 1 && abs(lhs.size.height - rhs.size.height) < 1
    }

    var body: some View {
        let usedGB = Double(usedTenthGB) / 10.0
        let ratio = totalGB > 0 ? max(0, min(1, usedGB / totalGB)) : 0
        let fillColor: Color = {
            if ratio < 0.60 { return Color(red: 0.451, green: 0.894, blue: 0.725) }
            if ratio < 0.85 { return Color(red: 1.000, green: 0.808, blue: 0.447) }
            return Color(red: 1.000, green: 0.565, blue: 0.541)
        }()

        ZStack {
            IsometricMemoryShape(ratio: ratio, part: .topFace).fill(Color(red: 0.20, green: 0.19, blue: 0.28).opacity(0.92))
            IsometricMemoryShape(ratio: ratio, part: .frontFace).fill(Color(red: 0.137, green: 0.133, blue: 0.216))
            IsometricMemoryShape(ratio: ratio, part: .rightFace).fill(Color(red: 0.322, green: 0.275, blue: 0.353))
            IsometricMemoryShape(ratio: ratio, part: .unlitCells).fill(Color(red: 0.298, green: 0.282, blue: 0.388))
            IsometricMemoryShape(ratio: ratio, part: .litCells).fill(fillColor)
            IsometricMemoryShape(ratio: ratio, part: .frontBar).fill(fillColor)
            IsometricMemoryShape(ratio: ratio, part: .outline).stroke(Color(red: 0.631, green: 0.569, blue: 0.714).opacity(0.85), lineWidth: 0.9)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// 磁盘外圈 61 刻度（底部 6 点钟对称开口）
private struct DialDiskTicksShape: Shape {
    let major: Bool
    private let startDeg = 121.0
    private let sweepDeg = 298.0

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        var p = Path()
        for i in 0...60 {
            let isMajor = i % 5 == 0
            if isMajor != major { continue }
            let a = (startDeg + Double(i) / 60.0 * sweepDeg) * .pi / 180.0
            let cosA = CGFloat(cos(a)), sinA = CGFloat(sin(a))
            let r0 = r * (major ? 0.90 : 0.935)
            let r1 = r * 0.99
            p.move(to: CGPoint(x: c.x + cosA * r0, y: c.y + sinA * r0))
            p.addLine(to: CGPoint(x: c.x + cosA * r1, y: c.y + sinA * r1))
        }
        return p
    }
}

/// 同心弧磁盘（对齐 `dial-compact-nebula.png`：6 圈同心弧齐扫、底部无多余 APFS 字样、白针齐弧末）
struct DialDisk: View, Equatable {
    let usedGBInt: Int
    let totalGBInt: Int
    let label: String
    let size: CGFloat

    private let rings = 6
    private let startDeg = 121.0
    private let sweepDeg = 298.0

    static func == (lhs: DialDisk, rhs: DialDisk) -> Bool {
        lhs.usedGBInt == rhs.usedGBInt && lhs.totalGBInt == rhs.totalGBInt && lhs.label == rhs.label && abs(lhs.size - rhs.size) < 0.5
    }

    var body: some View {
        let ratio = totalGBInt > 0 ? max(0, min(1, Double(usedGBInt) / Double(totalGBInt))) : 0
        let level: Color = {
            if ratio < 0.60 { return Color(red: 0.451, green: 0.894, blue: 0.725) }
            if ratio < 0.85 { return Color(red: 1.000, green: 0.808, blue: 0.447) }
            return Color(red: 1.000, green: 0.540, blue: 0.515)
        }()
        let r = size / 2
        let endDeg = startDeg + sweepDeg * ratio
        let needleRad = endDeg * .pi / 180.0
        let lineW = max(3.0, r * 0.058)

        ZStack {
            ForEach(0..<rings, id: \.self) { i in
                let ringR = r * (0.44 + 0.080 * CGFloat(i))
                RingArc(start: .degrees(startDeg), end: .degrees(startDeg + sweepDeg))
                    .stroke(Color(red: 0.224, green: 0.251, blue: 0.322).opacity(0.75), style: StrokeStyle(lineWidth: lineW, lineCap: .butt))
                    .frame(width: ringR * 2, height: ringR * 2)
                if ratio > 0.005 {
                    RingArc(start: .degrees(startDeg), end: .degrees(endDeg))
                        .stroke(i % 2 == 0 ? level : level.opacity(0.78), style: StrokeStyle(lineWidth: lineW, lineCap: .butt))
                        .frame(width: ringR * 2, height: ringR * 2)
                }
            }

            DialDiskTicksShape(major: false)
                .stroke(Theme.text.opacity(0.32), lineWidth: 1.0)
            DialDiskTicksShape(major: true)
                .stroke(Theme.text.opacity(0.75), lineWidth: 1.2)

            Path { p in
                let cosA = CGFloat(cos(needleRad)), sinA = CGFloat(sin(needleRad))
                p.move(to: CGPoint(x: r + cosA * r * 0.37, y: r + sinA * r * 0.37))
                p.addLine(to: CGPoint(x: r + cosA * r * 0.89, y: r + sinA * r * 0.89))
            }
            .stroke(Color(red: 1.0, green: 0.953, blue: 0.894), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))

            Circle()
                .fill(Color(red: 0.125, green: 0.168, blue: 0.228).opacity(0.95))
                .overlay(Circle().stroke(Theme.text.opacity(0.32), lineWidth: 1))
                .frame(width: r * 0.68, height: r * 0.68)
            Text(label.uppercased())
                .font(SkinText.caption(max(12, r * 0.16), .semibold))
                .foregroundColor(Color(red: 0.85, green: 0.78, blue: 0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: r * 0.56)
        }
        .frame(width: size, height: size)
    }
}

/// 皮肤 A 流量图静态水平虚线与 30 秒刻度（Equatable 避免每秒重绘）
private struct DialNetStaticGrid: View, Equatable {
    private struct GridShape: Shape {
        func path(in rect: CGRect) -> Path {
            let chartRect = CGRect(x: 2, y: 6, width: max(10, rect.width - 4), height: max(16, rect.height - 14))
            var p = Path()
            for frac in [0.0, 0.5, 1.0] as [CGFloat] {
                let y = chartRect.minY + chartRect.height * frac
                p.move(to: CGPoint(x: chartRect.minX, y: y))
                p.addLine(to: CGPoint(x: chartRect.maxX, y: y))
            }
            return p
        }
    }

    private struct TicksShape: Shape {
        func path(in rect: CGRect) -> Path {
            let chartRect = CGRect(x: 2, y: 6, width: max(10, rect.width - 4), height: max(16, rect.height - 14))
            var p = Path()
            let ticks = 30
            for i in 0...ticks {
                let x = chartRect.minX + chartRect.width * CGFloat(i) / CGFloat(ticks)
                let h: CGFloat = (i % 5 == 0) ? 6 : 3
                p.move(to: CGPoint(x: x, y: chartRect.maxY + 1))
                p.addLine(to: CGPoint(x: x, y: chartRect.maxY + 1 + h))
            }
            return p
        }
    }

    var body: some View {
        ZStack {
            GridShape()
                .stroke(Theme.text.opacity(0.22), style: StrokeStyle(lineWidth: 0.85, dash: [2, 5]))
            TicksShape()
                .stroke(Theme.text.opacity(0.35), lineWidth: 1)
        }
    }
}

private struct DialNetCurveShape: Shape {
    let quantized: [UInt8]
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        let chartRect = CGRect(x: 2, y: 6, width: max(10, rect.width - 4), height: max(16, rect.height - 14))
        var p = Path()
        guard quantized.count >= 2, chartRect.width > 4, chartRect.height > 4 else { return p }
        let stepX = chartRect.width / CGFloat(quantized.count - 1)
        for (i, q) in quantized.enumerated() {
            let x = chartRect.minX + CGFloat(i) * stepX
            let y = chartRect.maxY - (CGFloat(q) / 255.0) * chartRect.height
            if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
        }
        if closed {
            p.addLine(to: CGPoint(x: chartRect.maxX, y: chartRect.maxY))
            p.addLine(to: CGPoint(x: chartRect.minX, y: chartRect.maxY))
            p.closeSubpath()
        }
        return p
    }
}

private struct DialNetEndDotShape: Shape {
    let lastQuantized: UInt8

    func path(in rect: CGRect) -> Path {
        let chartRect = CGRect(x: 2, y: 6, width: max(10, rect.width - 4), height: max(16, rect.height - 14))
        let y = chartRect.maxY - (CGFloat(lastQuantized) / 255.0) * chartRect.height
        return Path(ellipseIn: CGRect(x: chartRect.maxX - 3.5, y: y - 3.5, width: 7, height: 7))
    }
}

/// 皮肤 A 实时双通道流量波形看板（静态网格 + 预量化曲线 Shape，消除 GeometryReader 每秒布局开销）
private struct DialNetworkWaveChart: View, Equatable {
    let downQuantized: [UInt8]
    let upQuantized: [UInt8]
    let icon: NetworkState.Icon
    let shortLabel: String
    let ceilingText: String
    let pastLabel: String
    let nowLabel: String
    let baseUnit: CGFloat

    init(downHistory: [Double], upHistory: [Double], state: NetworkState, shortLabel: String, baseUnit: CGFloat, pastLabel: String, nowLabel: String) {
        let downCeiling = NetRateFormat.niceCeiling(values: downHistory)
        let upCeiling = NetRateFormat.niceCeiling(values: upHistory)
        let effUpCeiling = max(upCeiling, downCeiling * 0.25)
        self.downQuantized = Self.quantize(downHistory, ceiling: downCeiling)
        self.upQuantized = Self.quantize(upHistory, ceiling: effUpCeiling)
        self.icon = state.icon
        self.shortLabel = shortLabel
        self.pastLabel = pastLabel
        self.nowLabel = nowLabel
        self.ceilingText = "↓ " + NetRateFormat.ceilingLabel(downCeiling)
        self.baseUnit = baseUnit
    }

    private static func quantize(_ values: [Double], ceiling: Double) -> [UInt8] {
        values.map { v in
            guard v > 0, ceiling > 0 else { return 0 }
            let r = NetRateFormat.visualRatio(value: v, ceiling: ceiling)
            return UInt8(min(255, max(0, Int((r * 255.0).rounded()))))
        }
    }

    static func == (lhs: DialNetworkWaveChart, rhs: DialNetworkWaveChart) -> Bool {
        lhs.downQuantized == rhs.downQuantized
            && lhs.upQuantized == rhs.upQuantized
            && lhs.icon == rhs.icon
            && lhs.shortLabel == rhs.shortLabel
            && lhs.ceilingText == rhs.ceilingText
            && lhs.pastLabel == rhs.pastLabel
            && lhs.nowLabel == rhs.nowLabel
            && abs(lhs.baseUnit - rhs.baseUnit) < 0.25
    }

    var body: some View {
        let captionSize = max(13, baseUnit * 0.65)

        VStack(spacing: 4) {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: NetworkSymbol.symbolName(icon))
                        .font(.system(size: captionSize * 0.9, weight: .semibold))
                        .foregroundColor(Theme.netDown)
                    Text(shortLabel)
                        .font(SkinText.zh(captionSize, .semibold))
                        .foregroundColor(Theme.text.opacity(0.9))
                }
                Spacer(minLength: 4)
                Text(ceilingText)
                    .font(SkinText.caption(captionSize, .medium))
                    .foregroundColor(Theme.textMuted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            ZStack {
                DialNetStaticGrid()
                    .equatable()

                // 下行面积曲线（独立纵轴上限，绝不被突发上行压平）
                DialNetCurveShape(quantized: downQuantized, closed: true)
                    .fill(
                        LinearGradient(
                            colors: [Theme.netDown.opacity(0.36), Theme.netDown.opacity(0.03)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                DialNetCurveShape(quantized: downQuantized, closed: false)
                    .stroke(Theme.netDown, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

                // 上行细曲线
                DialNetCurveShape(quantized: upQuantized, closed: false)
                    .stroke(Theme.netUp.opacity(0.88), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))

                if let lastDown = downQuantized.last {
                    DialNetEndDotShape(lastQuantized: lastDown)
                        .fill(Color.white)
                    DialNetEndDotShape(lastQuantized: lastDown)
                        .stroke(Theme.netDown, lineWidth: 1.8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                Text(pastLabel)
                Spacer()
                Text(nowLabel)
            }
            .font(SkinText.caption(captionSize, .medium))
            .foregroundColor(Theme.textMuted)
        }
        .padding(.vertical, 4)
    }
}

/// 圆形网络状态仪表（断开 / 检测中 / 入站异常降级 / 仅状态模式）
struct DialNetworkStatus: View, Equatable {
    let state: NetworkState
    let size: CGFloat

    static func == (lhs: DialNetworkStatus, rhs: DialNetworkStatus) -> Bool {
        lhs.state == rhs.state && abs(lhs.size - rhs.size) < 0.5
    }
    var body: some View {
        let color: Color = state.isAlarm ? LoadColor.red : (state.isConnected ? Color(red: 0.451, green: 0.894, blue: 0.725) : Theme.textMuted)
        ZStack {
            Circle().fill(Color(red: 0.094, green: 0.129, blue: 0.208).opacity(0.75))
            Circle().strokeBorder(color.opacity(0.85), lineWidth: 1.6)
            Circle().strokeBorder(color.opacity(0.25), lineWidth: 4).padding(-size * 0.05)
            NetworkSymbol(state: state, size: size * 0.36, color: color)
        }
        .frame(width: size, height: size)
    }
}

struct NetworkSymbol: View {
    let state: NetworkState
    let size: CGFloat
    let color: Color
    var body: some View {
        Image(systemName: Self.symbolName(state.icon))
            .font(.system(size: size, weight: .semibold))
            .foregroundColor(color)
            .shadow(color: color.opacity(0.45), radius: size * 0.14)
    }

    static func symbolName(_ icon: NetworkState.Icon) -> String {
        switch icon {
        case .detecting: return "questionmark.circle"
        case .wifi: return "wifi"
        case .wired: return "network"
        case .cellular: return "antenna.radiowaves.left.and.right"
        case .other: return "globe"
        case .waiting: return "hourglass"
        case .disconnected: return "wifi.slash"
        }
    }
}

// MARK: - A 皮肤布局

/// 硬件与 AI 额度使用相同的单列参考、读数高度和分隔线，跨格只扩展可用宽度。
struct DialCellMetrics {
    let unit: CGFloat
    let isRegular: Bool
    var textScale: CGFloat = 1

    var inset: CGFloat { unit * (isRegular ? 1 : 0.85) }
    var spacing: CGFloat { unit * (isRegular ? 0.32 : 0.35) }
    var titleSize: CGFloat { max(17, unit * (isRegular ? 0.92 : 1) * 0.96) }
    var numSize: CGFloat { unit * (isRegular ? 2.45 : 3.05) * min(textScale, 1.24) }
    var captionSize: CGFloat { max(14, unit * (isRegular ? 0.60 : 0.72) * min(textScale, isRegular ? 1.15 : 1.18)) }
    var readoutHeight: CGFloat {
        let base = unit * (isRegular ? max(2.2, 2.45 * min(textScale, 1.3)) : max(2.7, 2.9 * min(textScale, 1.35)))
        return max(base, numSize * 1.12)
    }

    static func clockSize(width: CGFloat, height: CGFloat) -> CGFloat {
        min(width * 0.80, height * 0.87)
    }

    static func diameter(width: CGFloat, height: CGFloat) -> CGFloat {
        clockSize(width: width, height: height) * 0.991
    }

    var divider: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.clear, Color.white.opacity(isRegular ? 0.14 : 0.18), .clear],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: 1)
            .padding(.vertical, unit * (isRegular ? 0.8 : 1.2))
    }
}

/// 皮肤 A 页面：顶部品牌栏 +（宽屏）页首时钟 + 自由网格单元格。
/// 顶层只订阅一次指标快照；各单元图形按显示量预量化并遵循 Equatable，数值不变时跳过重绘。
struct DialSkinPage: View {
    @ObservedObject var metrics: MetricsService
    let layout: LayoutMode
    /// 单元格排版基准（以画布高度为基准按行数等分）
    let unit: CGFloat
    var scale: CGFloat = 1.0
    let size: CGSize
    var networkPreference: NetworkDisplayPreference = .auto
    let grid: GridLayout
    /// 当前布局预设的名称；紧凑布局的顶栏写「布局: 开发者 6 格」，为空表示用户手动改过
    var presetTitle: String? = nil
    /// 背景主题的原始标识；长条屏顶栏的标签写「布局 · 主题（动效档位）」
    var backgroundTheme: String = BackgroundTheme.nebula.rawValue
    /// 用户选定的动效档位（实际档位还要套环境降级，规则与背景层一致）
    var backdropMotion: BackgroundMotion = .still
    var wallpaperKind: WallpaperKind = .still
    var dynamicWallpaper: DynamicWallpaper = .aurora

    @Environment(\.bardeskStaticRender) private var staticRender
    @Environment(\.l10n) private var l10n
    @ObservedObject private var motionEnvironment = MotionEnvironment.shared
    @ObservedObject private var engineStatus = BackgroundEngineStatus.shared

    private var isRegular: Bool { layout == .regular }
    private var cell: DialCellMetrics { .init(unit: unit, isRegular: isRegular, textScale: textScale) }
    /// 每列宽度低于阈值时，组件标题改用短写
    private var narrowColumns: Bool { size.width / CGFloat(max(grid.columns, 1)) < WidgetDescriptor.narrowColumnWidth }

    /// 宽屏顶栏的标签：版本号 +「列×行 · 信息密度」（设计板 03：v0.2.0 / 4×2 · 全量点亮）
    private var regularChips: [String] {
        var chips = AppVersion.short.map { ["v\($0)"] } ?? []
        chips.append(l10n.f(.gridChipFormat, grid.columns, grid.rows, l10n.t(grid.density.titleKey)))
        return chips
    }

    /// 长条屏顶栏的标签：「布局 · 主题（实际动效档位）」（设计板 05：自定义 6 列 · 动态极光背景（CA 60fps 轻量））
    private var statusChip: String? {
        let title: String
        if wallpaperKind == .dynamic {
            title = backdropMotion == .video ? l10n.t(.customVideoTitle) : dynamicWallpaper.title(l10n)
        } else {
            title = (BackgroundTheme(rawValue: backgroundTheme) ?? .nebula).title(l10n)
        }
        let layoutTitle = presetTitle ?? l10n.f(.layoutColumnsFormat, grid.columns)
        let type = wallpaperKind == .dynamic ? l10n.t(.backgroundDynamic) : l10n.t(.backgroundStill)
        return l10n.f(.statusChipFormat, layoutTitle, title, type)
    }

    private var textScale: CGFloat { max(0.75, min(scale, 1.45)) }
    /// 画布基准单位：页首时钟、品牌栏等不按行数等分的元素使用
    private var heroUnit: CGFloat { grid.heroUnit(canvas: size, scale: Double(scale)) }
    private var showLiveNet: Bool { metrics.snapshot.shouldShowLiveTraffic(preference: networkPreference) }
    private var netColor: Color {
        let state = metrics.snapshot.networkState
        if state.isAlarm { return LoadColor.red }
        return state.isConnected ? Color(red: 0.451, green: 0.894, blue: 0.725) : Theme.textMuted
    }

    var body: some View {
        if isRegular {
            regular
        } else {
            compact
        }
    }

    /// 紧凑布局：顶部品牌栏 + 单行（或多行）等宽网格
    private var compact: some View {
        let u = unit
        return VStack(spacing: u * 0.3) {
            SkinTopBar(
                baseUnit: u,
                chips: statusChip.map { [$0] } ?? [],
                trailing: "\(l10n.t(.layoutLabel)): \(presetTitle ?? l10n.t(.layoutCustom))"
            )
                .equatable()
            tileGrid
                .padding(.horizontal, u * 1.5)
                .padding(.bottom, u * 0.9)
        }
        .padding(.top, u * 0.65)
    }

    /// 常规布局：顶部品牌栏 + 页首时钟 + 4 列网格
    private var regular: some View {
        let h = heroUnit
        return VStack(alignment: .leading, spacing: 0) {
            SkinTopBar(baseUnit: h * 0.85, chips: regularChips)
                .equatable()
                .padding(.top, h * 0.6)

            if grid.heroClock {
                hero
                    .padding(.horizontal, h * 2.2)
                    .padding(.vertical, h * 0.9)
                Rectangle().fill(Theme.text.opacity(0.16)).frame(height: 1).padding(.horizontal, h * 2.2)
            }

            tileGrid
                .padding(.horizontal, h * 1.6)
                .padding(.bottom, h * 0.9)
                .frame(maxHeight: .infinity)
        }
    }

    /// 页首：日期与大字时间 + 三针表盘 + 当日 / 本周进度
    private var hero: some View {
        let e = entry()
        let h = heroUnit
        let second = Calendar.autoupdatingCurrent.component(.second, from: metrics.snapshot.date)
        let dayPct = Int(((Double(e.hour) * 60 + Double(e.minute)) / 1440.0 * 100.0).rounded())
        let isoWeekday = e.isoWeekdayIndex
        let timeBlock = VStack(alignment: .leading, spacing: h * 0.25) {
            // 设计板 03：星期三  2026.12.09（星期与日期之间隔得比一个空格宽）
            HStack(alignment: .firstTextBaseline, spacing: h * 0.68) {
                Text(e.weekday)
                Text(l10n.lang == .en ? e.yearMonthDay : e.dotYMD)
            }
            .font(SkinText.zh(max(15, h * 0.82 * min(textScale, 1.15)), .semibold))
            .foregroundColor(Theme.text.opacity(0.92))
            HStack(alignment: .firstTextBaseline, spacing: h * 0.16) {
                CenteredTimeText(value: String(format: "%02d:%02d", e.hour, e.minute), numberSize: h * 5.4 * min(textScale, 1.2))
                    .glow(Color(red: 0.90, green: 0.96, blue: 1.0), radius: h * 0.8)
                CenteredTimeText(value: String(format: ":%02d", second), numberSize: h * 2.1 * min(textScale, 1.2))
                    .foregroundColor(Color(red: 0.69, green: 0.76, blue: 0.86))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        let clockBlock = DialClock(
            hour: e.hour,
            minute: e.minute,
            size: h * 4.8,
            staticSecond: staticRender ? second : nil
        )
        .equatable()
        let progressBlock = VStack(alignment: .leading, spacing: h * 0.48) {
            HStack {
                Text(l10n.t(.todayProgress))
                    .font(SkinText.zh(max(14, h * 0.60), .medium))
                    .foregroundColor(Theme.textMuted)
                Spacer()
                Text("\(dayPct)%")
                    .font(SkinText.caption(max(14, h * 0.60), .semibold))
                    .monospacedDigit()
                    .foregroundColor(Theme.text)
            }
            HStack {
                Text(l10n.t(.weekProgress))
                    .font(SkinText.zh(max(14, h * 0.60), .medium))
                    .foregroundColor(Theme.textMuted)
                Spacer()
                Text("\(isoWeekday) / 7")
                    .font(SkinText.caption(max(14, h * 0.60), .semibold))
                    .monospacedDigit()
                    .foregroundColor(Theme.text)
            }
            HStack(spacing: 5) {
                ForEach(1...7, id: \.self) { day in
                    Rectangle()
                        .fill(day <= isoWeekday ? Color(red: 0.66, green: 0.78, blue: 0.86) : Theme.text.opacity(0.20))
                        .frame(height: 4)
                }
            }
        }
        // 窄常规画布将进度移到下一行，避免页首固定宽度挤出窗口。
        return Group {
            if size.width < 900 {
                VStack(alignment: .leading, spacing: h * 0.9) {
                    HStack(alignment: .center, spacing: h * 2.4) {
                        timeBlock
                        Spacer(minLength: h)
                        clockBlock
                    }
                    progressBlock
                }
            } else {
                HStack(alignment: .center, spacing: h * 2.4) {
                    timeBlock
                    Spacer(minLength: h)
                    clockBlock
                    progressBlock.frame(width: h * 8.4)
                }
            }
        }
    }

    // MARK: 网格

    private var tileGrid: some View {
        TileGridLayout(columns: grid.columns, rows: grid.rows, placements: grid.placements) {
            ForEach(grid.placements) { placement in
                dialCell(placement)
            }
        }
    }

    /// 单元格：标题 / 舞台 / 读数 / 副文案四段，列间渐隐竖线与行间细线绘制在单元格边缘
    private func dialCellMetrics(_ placement: WidgetPlacement) -> some View {
        let descriptor = WidgetRegistry.descriptor(placement.widget)
        let u = unit
        let showCaption = grid.density != .minimal
        return VStack(alignment: .leading, spacing: cell.spacing) {
            // 列不够宽时标题与代号用短写（设计板 05 的 6 列）
            DialColumnHeader(
                zh: descriptor.title(l10n, narrow: narrowColumns),
                en: descriptor.code(for: .dial, narrow: narrowColumns),
                baseUnit: isRegular ? u * 0.92 : u
            )
                .equatable()
            GeometryReader { geo in
                // 跨列可扩展读数与留白；所有图形仍以同一单列宽度和时钟可见外径为基准。
                let singleWidth = max(1, (geo.size.width + 2 * cell.inset) / CGFloat(placement.span) - 2 * cell.inset)
                dialStage(placement.widget, avail: geo.size, referenceWidth: singleWidth)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
                    .help(placement.widget.canonical == .thermalPower ? thermalPowerHelp : "")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            dialReadout(placement.widget)
                .frame(maxWidth: .infinity, alignment: .center)
                .frame(height: cell.readoutHeight)
            DashboardCaption(text: showCaption ? dialCaption(placement.widget) : " ",
                             widget: placement.widget, snapshot: metrics.snapshot, l10n: l10n)
                .font(SkinText.zh(cell.captionSize, .medium))
                .foregroundColor(Theme.textMuted)
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(min(1, 12 / cell.captionSize))
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, cell.inset)
        .padding(.vertical, isRegular ? u * 0.75 : 0)
        .padding(.top, isRegular ? 0 : u * 0.45)
    }

    @ViewBuilder
    private func dialCell(_ placement: WidgetPlacement) -> some View {
        Group {
            if placement.widget == .aiQuota {
                QuotaHost(span: placement.span, unit: unit, regular: isRegular, matrix: false,
                          dialTextScale: textScale)
            } else {
                GeometryReader { proxy in
                    if DashboardCellSizing.needsShortRow(height: proxy.size.height, unit: unit,
                                                          regular: isRegular, matrix: false,
                                                          readoutHeight: cell.readoutHeight, captionSize: cell.captionSize) {
                        DashboardShortRow(widget: placement.widget, snapshot: metrics.snapshot,
                                          caption: dialCaption(placement.widget), rule: nil) {
                            dialReadout(placement.widget, shortRow: true)
                        }
                    } else {
                        dialCellMetrics(placement)
                    }
                }
            }
        }
        .overlay(alignment: .leading) {
            if placement.column > 0 {
                cell.divider
            }
        }
        .overlay(alignment: .top) {
            if isRegular && placement.row > 0 {
                Rectangle().fill(Theme.text.opacity(0.16)).frame(height: 1)
            }
        }
    }

    /// 舞台：按组件 ID 分发到对应原生图形
    @ViewBuilder
    private func dialStage(_ id: WidgetID, avail: CGSize, referenceWidth: CGFloat) -> some View {
        let s = metrics.snapshot
        // 时钟保持用户认可的尺寸；其他组件按真实图形边界换算，而非按含空白的设计画布缩放。
        let clockSize = DialCellMetrics.clockSize(width: referenceWidth, height: avail.height)
        let diameter = DialCellMetrics.diameter(width: referenceWidth, height: avail.height)
        let gpuScale = diameter / 186
        let thermalScale = diameter / 182
        let memoryScale = diameter / 228.4
        let batteryScale = diameter / 199
        switch id.canonical {
        case .aiQuota: EmptyView()
        case .clock:
            let e = entry()
            DialClock(
                hour: e.hour,
                minute: e.minute,
                size: clockSize,
                staticSecond: staticRender ? Calendar.autoupdatingCurrent.component(.second, from: s.date) : nil
            )
            .equatable()
        case .cpu:
            // 开放扇形的面积感弱于完整钟面，单独放大 8%，保留扇形比例与负载刻度。
            DialCPU(loads: s.perCore.count > 1 ? s.perCore : Array(repeating: s.cpuTotal, count: 16), average: s.cpuTotal, size: diameter / 1.04 * 1.08)
                .equatable()
        case .memory:
            DialMemoryStack(usedTenthGB: Int((s.memoryUsedGB * 10).rounded()), totalGB: s.memoryTotalGB, size: CGSize(width: 240 * memoryScale, height: 172 * memoryScale))
                .equatable()
                .offset(x: 1.8 * memoryScale, y: -17.2 * memoryScale)
        case .network:
            if showLiveNet {
                DialNetworkWaveChart(
                    downHistory: s.netDownHistory,
                    upHistory: s.netUpHistory,
                    state: s.networkState,
                    shortLabel: s.networkState.shortLabel(l10n),
                    baseUnit: unit,
                    pastLabel: l10n.t(.chartPast),
                    nowLabel: l10n.t(.chartNow)
                )
                .equatable()
                // 行高较小时图表仍需容纳两行坐标文字，避免按圆表直径压缩到不可读。
                .frame(width: max(diameter, min(referenceWidth * 0.96, max(220, unit * 11))),
                       height: min(avail.height * 0.92, max(86, diameter * 0.70, unit * 3)))
            } else {
                DialNetworkStatus(state: s.networkState, size: diameter / 1.10)
                    .equatable()
            }
        case .disk:
            DialDisk(
                usedGBInt: Int(s.diskUsedGB.rounded()),
                totalGBInt: Int(s.diskTotalGB.rounded()),
                label: s.diskName == "Macintosh HD" ? "SSD" : s.diskName,
                size: clockSize
            )
            .equatable()
        case .gpu:
            DialGPUView(
                devicePercent: Int(s.gpu.devicePercent),
                tilerPercent: Int(s.gpu.tilerPercent),
                vramText: MetricFormat.bytesShort(s.gpu.vramInUseBytes, available: s.gpu.isAvailable),
                size: CGSize(width: 300 * gpuScale, height: 220 * gpuScale)
            )
            .equatable()
            .offset(y: -2 * gpuScale)
        case .battery:
            DialBatteryView(
                battery: s.battery,
                l10n: l10n,
                size: CGSize(width: 300 * batteryScale, height: 220 * batteryScale)
            )
            .equatable()
            .offset(x: -2.5 * batteryScale, y: 10 * batteryScale)
        case .thermalPower:
            DialThermalPowerView(
                tempCelsius: s.thermal.socCelsius,
                watts: s.power.watts,
                history: s.power.history,
                historyLabel: l10n.t(thermalScale < 0.8 ? .powerHistoryShort : .powerHistoryLabel),
                peakText: s.power.watts == nil ? l10n.t(.unavailable) :
                    (s.power.peak30s.map { l10n.f(.powerHistoryPeak, $0) } ?? l10n.t(.powerHistoryNoPeak)),
                rpm: s.fan.rpm.first,
                maxRpm: s.fan.maxRpm.first,
                statusText: s.thermal.pressure.label(l10n, compact: true),
                statusColor: pressureColor(s.thermal.pressure),
                size: CGSize(width: 300 * thermalScale, height: 220 * thermalScale)
            )
            .equatable()
            .offset(y: -4 * thermalScale)
        case .power:
            DialPowerView(watts: s.power.watts, history: s.power.history, size: avail)
                .equatable()
        case .thermal:
            DialThermalView(
                tempCelsius: s.thermal.socCelsius,
                peakCelsius: s.thermal.socPeakCelsius,
                rpm: s.fan.rpm.first,
                maxRpm: s.fan.maxRpm.first,
                size: avail
            )
            .equatable()
        }
    }

    private var thermalPowerHelp: String {
        let snapshot = metrics.snapshot
        let peak = snapshot.power.peak30s.map { l10n.f(.powerHistoryPeak, $0) } ?? l10n.t(.powerHistoryNoPeak)
        let fan = snapshot.fan.rpm.first.map { l10n.f(.fanCaption, $0) } ?? "— RPM"
        return [ThermalMetrics.zoneSummary(snapshot.thermal.channels), fan,
                l10n.t(.powerHistoryHelp), snapshot.power.watts == nil ? l10n.t(.unavailable) : peak]
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// 读数行：居中 DIN Alternate 等宽数字
    @ViewBuilder
    private func dialReadout(_ id: WidgetID, shortRow: Bool = false) -> some View {
        let s = metrics.snapshot
        let num = shortRow ? min(28, max(22, cell.numSize)) : cell.numSize
        switch id.canonical {
        case .aiQuota: EmptyView()
        case .clock:
            let e = entry()
            Readout(value: String(format: "%02d:%02d", e.hour, e.minute), unit: "", color: Color(red: 0.87, green: 0.94, blue: 1.0), numberSize: num * 1.08, alignment: .center, centerTimeSeparator: true)
                .equatable()
        case .cpu:
            Readout(value: String(format: "%.0f", s.cpuTotal * 100), unit: "%", color: Color(red: 0.573, green: 0.945, blue: 0.804), numberSize: num, alignment: .center)
                .equatable()
        case .memory:
            Readout(value: String(format: "%.0f", s.memoryUsedGB), unit: "/ \(Int(s.memoryTotalGB)) GB", color: Color(red: 0.843, green: 0.753, blue: 1.0), numberSize: num, alignment: .center)
                .equatable()
        case .network:
            if showLiveNet {
                // 列太窄时只留下行读数，上行速率写在注解里（设计板 05 的 6 列）
                NetworkRateReadout(
                    downBytesPerSec: s.netDownBytesPerSec,
                    upBytesPerSec: s.netUpBytesPerSec,
                    numberSize: num * 0.60,
                    alignment: .center,
                    downloadOnly: narrowColumns
                )
                    .equatable()
            } else {
                Text(s.networkState.title(l10n))
                    .font(SkinText.zh(unit * (isRegular ? 1.65 : 1.85) * min(textScale, 1.25), .bold))
                    .glow(netColor, radius: 6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        case .disk:
            let ratio = s.diskTotalGB > 0 ? s.diskUsedGB / s.diskTotalGB : 0
            Readout(value: String(format: "%.0f", ratio * 100), unit: "%", color: Color(red: 1.0, green: 0.824, blue: 0.627), numberSize: num, alignment: .center)
                .equatable()
        case .gpu:
            Readout(
                value: s.gpu.isAvailable ? "\(Int(s.gpu.devicePercent))" : l10n.t(.unavailable),
                unit: s.gpu.isAvailable ? "%" : "",
                color: s.gpu.isAvailable ? DialV2Palette.load(s.gpu.devicePercent) : DialV2Palette.yellow,
                numberSize: num,
                alignment: .center
            )
            .equatable()
        case .battery:
            Readout(
                value: s.battery.displayedPercent.map(String.init) ?? l10n.t(.unavailable),
                unit: s.battery.displayedPercent != nil ? "%" : "",
                color: s.battery.displayedPercent != nil ? DialV2Palette.battery(s.battery.percent) : DialV2Palette.green,
                numberSize: num,
                alignment: .center
            )
            .equatable()
        case .thermalPower:
            DualReadout(
                first: s.thermal.socCelsius.map { String(format: "%.0f", $0.rounded()) } ?? l10n.t(.unavailable),
                firstUnit: "°C",
                firstColor: s.thermal.socCelsius.map { DialV2Palette.temperature($0) } ?? DialV2Palette.green,
                second: s.power.watts.map { String(format: "%.1f", $0) } ?? l10n.t(.unavailable),
                secondUnit: "W",
                secondColor: s.power.watts.map { DialV2Palette.powerTone($0) } ?? DialV2Palette.violet,
                numberSize: num * 0.83
            )
            .equatable()
        case .power:
            Readout(
                value: s.power.watts.map { String(format: "%.1f", $0) } ?? l10n.t(.unavailable),
                unit: s.power.watts == nil ? "" : "W",
                color: s.power.watts.map { DialV2Palette.powerGauge($0) } ?? DialV2Palette.orange,
                numberSize: num,
                alignment: .center
            )
            .equatable()
        case .thermal:
            Readout(
                value: s.thermal.socCelsius.map { String(format: "%.0f", $0.rounded()) } ?? l10n.t(.unavailable),
                unit: s.thermal.socCelsius == nil ? "" : "°C",
                color: s.thermal.socCelsius.map { DialV2Palette.temperature($0) } ?? DialV2Palette.green,
                numberSize: num,
                alignment: .center
            )
            .equatable()
        }
    }

    // MARK: 文案

    private func entry() -> CachedDateFormatters.MinuteEntry {
        CachedDateFormatters.entry(for: metrics.snapshot.date, lang: l10n.lang)
    }

    /// 设计板写的是「有线以太网 · 实时双通道」：只说连接类型，不带接口名。
    /// 列太窄时上行速率写进注解（设计板 05 的 6 列）
    private var netCaption: String {
        let s = metrics.snapshot
        if showLiveNet {
            if case .connected = s.networkState {
                if narrowColumns {
                    // 设计板 05 的 6 列：「有线 · ↑ 3.3 MB/s」，上行速率写在注解里
                    let up = NetRateFormat.split(s.netUpBytesPerSec)
                    return l10n.f(.netUploadFormat, s.networkState.shortLabel(l10n), up.value, up.unit)
                }
                return "\(s.networkState.kindTitle(l10n)) · \(l10n.t(.netLiveSuffix))"
            }
            return s.networkState.title(l10n)
        }
        return s.inboundCounterStalled ? l10n.t(.networkCaptionUnavailable) : ""
    }

    /// 单元格副文案
    private func dialCaption(_ id: WidgetID) -> String {
        let s = metrics.snapshot
        switch id.canonical {
        case .aiQuota: return ""
        case .clock:
            let e = entry()
            return "\(e.monthDay) · \(e.weekday)"
        case .cpu:
            let cores = s.perCore.count > 1 ? s.perCore.count : 16
            // 列不够宽时写成「16 核平均负载」（设计板 05 的 6 列）
            return narrowColumns ? l10n.f(.cpuCaptionMatrix, cores) : l10n.f(.cpuCaption, cores)
        case .memory:
            let ratio = s.memoryTotalGB > 0 ? s.memoryUsedGB / s.memoryTotalGB : 0
            return l10n.f(.memoryCaption, Int((ratio * 100).rounded()))
        case .network:
            return netCaption
        case .disk:
            return l10n.f(.diskCaption, DiskCapacityText.usedTotal(usedGB: s.diskUsedGB, totalGB: s.diskTotalGB), s.diskName)
        case .gpu:
            let vram = MetricFormat.bytesShort(s.gpu.vramInUseBytes, available: s.gpu.isAvailable)
            // 列不够宽时用紧凑注解（设计板 05 的 6 列写「显存 4.8 GB · 瓦片 24%」）
            if grid.density == .full && !narrowColumns {
                return l10n.f(.gpuCaption, Int(s.gpu.rendererPercent), Int(s.gpu.tilerPercent), vram)
            }
            return l10n.f(.gpuCaptionCompact, vram, Int(s.gpu.tilerPercent))
        case .battery:
            return s.battery.caption(l10n)
        case .thermalPower:
            // 主表已显示温度、功耗、风扇与热压力，底部补充芯片分区。
            if !s.thermal.channels.isEmpty {
                return ThermalMetrics.zoneSummary(s.thermal.channels, limit: narrowColumns || grid.columns >= 5 ? 3 : 5)
            }
            if let peak = s.thermal.socPeakCelsius {
                return l10n.f(.thermalCaption, Int(peak.rounded()), fanText(s))
            }
            return "\(fanText(s)) · \(s.thermal.pressure.label(l10n))"
        case .power:
            if let peak = s.power.peak30s {
                return l10n.f(.powerCaption, peak)
            }
            return l10n.t(.powerCaptionNoPeak)
        case .thermal:
            guard let peak = s.thermal.socPeakCelsius else {
                return l10n.t(.thermalSourceFallback)
            }
            return l10n.f(.thermalCaption, Int(peak.rounded()), fanText(s))
        }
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
        case .nominal, .unknown: return DialV2Palette.green
        case .fair: return DialV2Palette.yellow
        case .serious, .critical: return DialV2Palette.red
        }
    }
}

private struct DialColumnHeader: View, Equatable {
    let zh: String
    let en: String
    let baseUnit: CGFloat

    static func == (lhs: DialColumnHeader, rhs: DialColumnHeader) -> Bool {
        lhs.zh == rhs.zh && lhs.en == rhs.en && abs(lhs.baseUnit - rhs.baseUnit) < 0.25
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: baseUnit * 0.4) {
            Text(zh)
                .font(SkinText.zh(max(17, baseUnit * 0.96), .semibold))
                .foregroundColor(Theme.text)
            if zh.caseInsensitiveCompare(en) != .orderedSame {
                Text(en)
                    .font(SkinText.caption(max(14, baseUnit * 0.66), .medium))
                    .foregroundColor(Theme.textMuted)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 皮肤 A 顶部品牌条：Tri-bar 标志 + bardesk + 标签 | 芯片型号 | 内存总量 | 第三段 + 底部细分隔线
struct SkinTopBar: View, Equatable {
    let baseUnit: CGFloat
    /// 标志右侧的胶囊标签：宽屏是版本号与网格（设计板 03：v0.2.0 / 4×2 · 全量点亮），
    /// 长条屏是布局与背景状态（设计板 05：自定义 6 列 · 动态极光背景（CA 60fps 轻量））
    var chips: [String] = []
    /// 右侧第三段：常规布局是系统版本（设计板 03），紧凑布局是当前布局名（设计板 05）
    var trailing: String = HostHardwareInfo.osLabel

    static func == (lhs: SkinTopBar, rhs: SkinTopBar) -> Bool {
        abs(lhs.baseUnit - rhs.baseUnit) < 0.25 && lhs.trailing == rhs.trailing && lhs.chips == rhs.chips
    }
    private func bar(showDetails: Bool) -> some View {
        HStack(spacing: baseUnit * 0.5) {
            TriBarMark(height: max(14, baseUnit * 0.85))
            Text("bardesk")
                .font(.system(size: max(18, baseUnit * 1.05), weight: .bold, design: .rounded))
                .foregroundColor(Theme.text)
            if showDetails {
                ForEach(chips, id: \.self) { chip in
                    TopBarChip(text: chip, tint: Color(red: 0.56, green: 0.75, blue: 1.0), baseUnit: baseUnit)
                }
            }
            Spacer()
            HStack(spacing: baseUnit * 0.65) {
                if showDetails {
                    Text(HostHardwareInfo.chipBrand)
                    Rectangle().fill(Theme.text.opacity(0.28)).frame(width: 1, height: max(12, baseUnit * 0.72))
                    Text("\(HostHardwareInfo.memoryGB) GB")
                    Rectangle().fill(Theme.text.opacity(0.28)).frame(width: 1, height: max(12, baseUnit * 0.72))
                }
                Text(trailing)
            }
            .font(SkinText.caption(max(14, baseUnit * 0.66), .medium))
            .foregroundColor(Theme.textMuted)
        }
        .lineLimit(1)
    }

    var body: some View {
        VStack(spacing: baseUnit * 0.4) {
            // 极窄画布优先给网格留足实际宽度，防止顶部标签把两侧的额度挤出屏幕。
            ViewThatFits(in: .horizontal) {
                bar(showDetails: true)
                bar(showDetails: false)
            }
            .padding(.horizontal, baseUnit * 2.0)

            Rectangle()
                .fill(Theme.text.opacity(0.18))
                .frame(height: 1)
                .padding(.horizontal, baseUnit * 2.0)
        }
    }
}
