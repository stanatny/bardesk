import SwiftUI
import AppKit
import Darwin

/// 皮肤共用的排版、静态格式化器、硬件信息与通用小部件
enum SkinText {
    static func caption(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: max(size, 11), weight: weight, design: .monospaced)
    }
    static func zh(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: max(size, 11), weight: weight, design: .default)
    }
    /// 皮肤 A 专用数字体（DIN Alternate Bold，贴合 `dial.css`）
    static func dialNumber(_ size: CGFloat) -> Font {
        .custom("DINAlternate-Bold", size: max(size, 14))
    }
    /// 皮肤 B 专用宽体粗无衬线数字体（贴合 `matrix-compact.html` 的 Helvetica Neue 78px Bold）
    static func matrixNumber(_ size: CGFloat) -> Font {
        .system(size: max(size, 14), weight: .bold, design: .default)
    }
}

/// 静态缓存本机硬件摘要，避免每帧系统调用
enum HostHardwareInfo {
    static let memoryGB: Int = Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824)
    static let chipBrand: String = {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else {
            return "APPLE SILICON"
        }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0) == 0 else {
            return "APPLE SILICON"
        }
        return String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }()
    /// 「macOS 27」：顶栏只显示主版本号（设计稿写的是 macOS 15 这种形式）
    static let osLabel: String = "macOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)"
    /// 「UTC +08」「UTC -05」「UTC +05:30」：点阵页首 24 小时标尺的时区标注
    static let utcOffset: String = {
        let minutes = TimeZone.current.secondsFromGMT() / 60
        let sign = minutes < 0 ? "-" : "+"
        let absolute = abs(minutes)
        let hours = String(format: "%02d", absolute / 60)
        let rest = String(format: "%02d", absolute % 60)
        return absolute % 60 == 0 ? "UTC \(sign)\(hours)" : "UTC \(sign)\(hours):\(rest)"
    }()
}

/// 指标数值的紧凑格式化
enum MetricFormat {
    /// 显存字节数 → "4.8 GB" / "236 MB"；数据源不可用时为 "—"
    static func bytesShort(_ bytes: Double, available: Bool) -> String {
        guard available else { return "—" }
        if bytes >= 1_073_741_824 {
            return String(format: "%.1f GB", bytes / 1_073_741_824)
        }
        return String(format: "%d MB", Int(bytes / 1_048_576))
    }
}

/// 存储容量的「已用 / 总量」：总量达到 1000 GB 时换成 TB 写法（设计稿写的是 780 GB / 1 TB）
enum DiskCapacityText {
    static func usedTotal(usedGB: Double, totalGB: Double) -> String {
        func text(_ gb: Double) -> String {
            guard gb >= 1000 else { return "\(Int(gb)) GB" }
            let tb = gb / 1000
            return tb == tb.rounded() ? "\(Int(tb)) TB" : String(format: "%.1f TB", tb)
        }
        return "\(text(usedGB)) / \(text(totalGB))"
    }
}

/// 网络速率格式化：固定简洁档位，避免高频跳动
enum NetRateFormat {
    struct Parts: Equatable {
        let value: String
        let unit: String
    }

    static func split(_ bytesPerSec: Double) -> Parts {
        let b = max(0, bytesPerSec)
        if b < 1_024 {
            return Parts(value: "\(Int(b.rounded()))", unit: "B/s")
        }
        let kb = b / 1_024
        if kb < 100 {
            return Parts(value: String(format: "%.1f", kb), unit: "KB/s")
        }
        if kb < 1_024 {
            return Parts(value: String(format: "%.0f", kb), unit: "KB/s")
        }
        let mb = kb / 1_024
        if mb < 100 {
            return Parts(value: String(format: "%.1f", mb), unit: "MB/s")
        }
        if mb < 1_024 {
            return Parts(value: String(format: "%.0f", mb), unit: "MB/s")
        }
        return Parts(value: String(format: "%.1f", mb / 1_024), unit: "GB/s")
    }

    /// 30 秒流量图纵轴自适应上限（使用中高分位防单次尖峰压扁常规波形，且按整档台阶取整）
    static func niceCeiling(values: [Double]) -> Double {
        let peak = values.max() ?? 0
        let steps: [Double] = [
            32 * 1_024,
            128 * 1_024,
            512 * 1_024,
            1 * 1_048_576,
            5 * 1_048_576,
            20 * 1_048_576,
            50 * 1_048_576,
            100 * 1_048_576,
            250 * 1_048_576,
            500 * 1_048_576,
            1_024 * 1_048_576,
        ]
        for step in steps where peak <= step { return step }
        return max(peak * 1.15, 1_024 * 1_048_576)
    }

    static func ceilingLabel(_ bytesPerSec: Double) -> String {
        let p = split(bytesPerSec)
        return "\(p.value) \(p.unit)"
    }

    /// 轻微幂次压缩（y^0.72），让低速背景流量与高速突发在同图上都清晰可见、不被单点压成地板线
    static func visualRatio(value: Double, ceiling: Double) -> CGFloat {
        guard value > 0, ceiling > 0 else { return 0 }
        let linear = max(0, min(1, value / ceiling))
        return CGFloat(pow(linear, 0.72))
    }
}

/// Tri-bar 品牌标志（对应设计稿 `dial-compact-nebula.png` 左上角三条斜切渐变横条）
struct TriBarMark: View {
    let height: CGFloat
    var body: some View {
        let barH = max(2, height * 0.19)
        let gap = max(2, height * 0.16)
        VStack(alignment: .leading, spacing: gap) {
            Rectangle().fill(Color(red: 0.565, green: 0.910, blue: 0.804)).frame(width: height * 0.95, height: barH)
            Rectangle().fill(Color(red: 0.780, green: 0.671, blue: 0.953)).frame(width: height * 0.72, height: barH)
            Rectangle().fill(Color(red: 1.000, green: 0.769, blue: 0.525)).frame(width: height * 0.50, height: barH)
        }
        .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.32, d: 1, tx: height * 0.18, ty: 0))
        .frame(width: height * 1.15, height: height, alignment: .leading)
    }
}

/// 极简线框电池图形（严格对齐 `dial-regular-nebula.png` / `matrix-regular-nebula.png` 第二阶段空心电池，无实心闪电）
struct OutlineBatteryGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let h = min(rect.height * 0.64, rect.width * 0.44)
        let w = h * 1.98
        let capW = max(4, h * 0.14)
        let capH = h * 0.42
        let totalW = w + capW + 3.5
        let ox = rect.midX - totalW * 0.5
        let oy = rect.midY - h * 0.5
        var p = Path()
        p.addRoundedRect(in: CGRect(x: ox, y: oy, width: w, height: h), cornerSize: CGSize(width: h * 0.24, height: h * 0.24))
        p.addRoundedRect(in: CGRect(x: ox + w + 3.5, y: rect.midY - capH * 0.5, width: capW, height: capH), cornerSize: CGSize(width: capW * 0.4, height: capW * 0.4))
        return p
    }
}

/// 皮肤 B 预留格三点圆角框图标（对齐 `matrix-regular-nebula.png` 右下角）
struct OutlineMoreBoxGlyph: View {
    let size: CGFloat
    let color: Color
    var body: some View {
        let w = size * 1.15
        let h = size * 0.76
        ZStack {
            RoundedRectangle(cornerRadius: h * 0.22)
                .stroke(color, lineWidth: max(1.8, size * 0.045))
                .frame(width: w, height: h)
            HStack(spacing: size * 0.14) {
                Circle().fill(color).frame(width: size * 0.11, height: size * 0.11)
                Circle().fill(color).frame(width: size * 0.11, height: size * 0.11)
                Circle().fill(color).frame(width: size * 0.11, height: size * 0.11)
            }
        }
    }
}

/// 读数行：皮肤 A 居中 DIN Alternate，皮肤 B 左对齐宽体粗体无衬线 + 设计稿宽间距。
/// 遵循 Equatable，内存/磁盘/分钟未变化时跳过文本与光晕阴影重绘。
struct Readout: View, Equatable {
    let value: String
    let unit: String
    let color: Color
    let numberSize: CGFloat
    var unitSize: CGFloat? = nil
    var alignment: HorizontalAlignment = .center
    var matrixStyle: Bool = false
    var glowRadius: CGFloat? = nil
    /// 时间读数单独绘制冒号，避免 DIN Alternate 的标点落在数字下沿。
    var centerTimeSeparator: Bool = false

    static func == (lhs: Readout, rhs: Readout) -> Bool {
        lhs.value == rhs.value
            && lhs.unit == rhs.unit
            && lhs.color == rhs.color
            && abs(lhs.numberSize - rhs.numberSize) < 0.25
            && lhs.unitSize == rhs.unitSize
            && lhs.alignment == rhs.alignment
            && lhs.matrixStyle == rhs.matrixStyle
            && lhs.glowRadius == rhs.glowRadius
            && lhs.centerTimeSeparator == rhs.centerTimeSeparator
    }

    var body: some View {
        let font = matrixStyle ? SkinText.matrixNumber(numberSize) : SkinText.dialNumber(numberSize)
        let spacing: CGFloat = matrixStyle ? max(10, numberSize * 0.24) : max(5, numberSize * 0.12)
        return HStack(alignment: .firstTextBaseline, spacing: spacing) {
            if alignment == .center { Spacer(minLength: 0) }
            numberText(font: font)
                .glow(color, radius: glowRadius ?? (matrixStyle ? numberSize * 0.14 : numberSize * 0.22))
                .fixedSize(horizontal: true, vertical: false)
            if !unit.isEmpty {
                Text(unit)
                    .font(SkinText.caption(unitSize ?? max(15, numberSize * 0.32), .semibold))
                    .foregroundColor(matrixStyle ? Color(red: 0.84, green: 0.85, blue: 0.80) : Theme.textMuted)
                    .fixedSize(horizontal: true, vertical: false)
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }

    @ViewBuilder
    private func numberText(font: Font) -> some View {
        let tracking = matrixStyle ? -numberSize * 0.035 : -numberSize * 0.02
        if centerTimeSeparator {
            CenteredTimeText(value: value, numberSize: numberSize, matrixStyle: matrixStyle, tracking: tracking)
        } else {
            Text(value)
                .font(font)
                .monospacedDigit()
                .tracking(tracking)
        }
    }
}

/// 只有时间字符与居中分隔符，不包含读数行布局；页首与网格共用同一套字形对齐。
struct CenteredTimeText: View {
    let value: String
    let numberSize: CGFloat
    var matrixStyle: Bool = false
    var tracking: CGFloat = 0

    @ViewBuilder
    var body: some View {
        let font = matrixStyle ? SkinText.matrixNumber(numberSize) : SkinText.dialNumber(numberSize)
        if let parts = timeParts {
            let pointSize = max(numberSize, 14)
            let nativeFont = matrixStyle
                ? NSFont.systemFont(ofSize: pointSize, weight: .bold)
                : (NSFont(name: "DINAlternate-Bold", size: pointSize)
                    ?? NSFont.systemFont(ofSize: pointSize, weight: .bold))
            let capHeight = nativeFont.capHeight
            // 分隔符独占固定宽度，不把数字的负字距带进来，给两侧墨迹留下清楚的间隔。
            let separatorWidth = pointSize * 0.32
            // DIN 的「1」右侧留白较宽，冒号略向左作光学校正，避免贴近后面的分钟。
            let opticalOffset = !matrixStyle && !parts.0.isEmpty ? -pointSize * 0.025 : 0
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                if !parts.0.isEmpty {
                    Text(parts.0)
                        .font(font)
                        .monospacedDigit()
                        .tracking(tracking)
                }
                CenteredTimeColon(dotSize: max(1.5, pointSize * 0.11), opticalOffset: opticalOffset)
                    .frame(width: separatorWidth, height: capHeight)
                    // 冒号盒底对齐数字基线，两点的中心与数字大写高度中心重合。
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                    .accessibilityHidden(true)
                Text(parts.1)
                    .font(font)
                    .monospacedDigit()
                    .tracking(tracking)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(value)
        } else {
            Text(value)
                .font(font)
                .monospacedDigit()
                .tracking(tracking)
        }
    }

    private var timeParts: (String, String)? {
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts[0].isEmpty || parts[0].count == 2,
              parts[1].count == 2,
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        return (String(parts[0]), String(parts[1]))
    }
}

/// 时间分隔符以数字墨迹的高度为坐标，不依赖字体自身偏低的冒号字形。
private struct CenteredTimeColon: Shape {
    let dotSize: CGFloat
    let opticalOffset: CGFloat

    func path(in rect: CGRect) -> Path {
        let diameter = min(dotSize, rect.width, rect.height * 0.25)
        var path = Path()
        for centerY in [rect.minY + rect.height * 0.30, rect.minY + rect.height * 0.70] {
            path.addEllipse(in: CGRect(x: rect.midX + opticalOffset - diameter / 2, y: centerY - diameter / 2,
                                      width: diameter, height: diameter))
        }
        return path
    }
}

/// 实时双通道网速读数行（↓ 下行 + ↑ 上行），自动适配皮肤 A / B 字体与色系。
/// 按格式化后的显示档位比较 Equatable，速率落入同一可读档位时跳过光晕重绘。
struct NetworkRateReadout: View, Equatable {
    let downParts: NetRateFormat.Parts
    let upParts: NetRateFormat.Parts
    let numberSize: CGFloat
    var alignment: HorizontalAlignment = .center
    var matrixStyle: Bool = false
    var downColor: Color = Theme.netDown
    var upColor: Color = Theme.netUp
    /// 只显示下行：列太窄时上行速率挪到注解里（设计板 05 的 6 列）
    var downloadOnly: Bool = false

    init(
        downBytesPerSec: Double,
        upBytesPerSec: Double,
        numberSize: CGFloat,
        alignment: HorizontalAlignment = .center,
        matrixStyle: Bool = false,
        downColor: Color = Theme.netDown,
        upColor: Color = Theme.netUp,
        downloadOnly: Bool = false
    ) {
        self.downParts = NetRateFormat.split(downBytesPerSec)
        self.upParts = NetRateFormat.split(upBytesPerSec)
        self.numberSize = numberSize
        self.alignment = alignment
        self.matrixStyle = matrixStyle
        self.downColor = downColor
        self.upColor = upColor
        self.downloadOnly = downloadOnly
    }

    static func == (lhs: NetworkRateReadout, rhs: NetworkRateReadout) -> Bool {
        lhs.downParts == rhs.downParts
            && lhs.upParts == rhs.upParts
            && abs(lhs.numberSize - rhs.numberSize) < 0.25
            && lhs.alignment == rhs.alignment
            && lhs.matrixStyle == rhs.matrixStyle
            && lhs.downColor == rhs.downColor
            && lhs.upColor == rhs.upColor
            && lhs.downloadOnly == rhs.downloadOnly
    }

    var body: some View {
        let down = downParts
        let up = upParts
        let font = matrixStyle ? SkinText.matrixNumber(numberSize) : SkinText.dialNumber(numberSize)
        let upFont = matrixStyle ? SkinText.matrixNumber(numberSize * 0.90) : SkinText.dialNumber(numberSize * 0.88)
        let arrowSize = max(13, numberSize * 0.46)
        let unitSize = max(12, numberSize * 0.38)
        return HStack(alignment: .firstTextBaseline, spacing: max(5, numberSize * 0.16)) {
            if alignment == .center { Spacer(minLength: 0) }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("↓")
                    .font(SkinText.zh(arrowSize, .bold))
                    .foregroundColor(downColor)
                Text(down.value)
                    .font(font)
                    .monospacedDigit()
                    .glow(downColor, radius: numberSize * 0.16)
                Text(down.unit)
                    .font(SkinText.caption(unitSize, .semibold))
                    .foregroundColor(Theme.textMuted)
            }
            .fixedSize(horizontal: true, vertical: false)
            if !downloadOnly {
                Rectangle()
                    .fill(Theme.text.opacity(0.22))
                    .frame(width: 1, height: numberSize * 0.54)
                    .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.bottom] }
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("↑")
                        .font(SkinText.zh(arrowSize, .bold))
                        .foregroundColor(upColor)
                    Text(up.value)
                        .font(upFont)
                        .monospacedDigit()
                        .glow(upColor, radius: numberSize * 0.14)
                    Text(up.unit)
                        .font(SkinText.caption(unitSize * 0.94, .semibold))
                        .foregroundColor(Theme.textMuted)
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }
}

/// 离屏静态导出标记：ImageRenderer 不渲染 NSViewRepresentable，离屏预览时改走纯 SwiftUI 静态表针
private struct StaticRenderKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var bardeskStaticRender: Bool {
        get { self[StaticRenderKey.self] }
        set { self[StaticRenderKey.self] = newValue }
    }
}

/// 静态缓存日期格式化器并按「分钟 + 时区 + 语言」缓存结果，消除每秒重复格式化与跨时区滞后
enum CachedDateFormatters {
    struct MinuteEntry {
        let minuteKey: Int
        let tzOffset: Int
        let lang: ResolvedLanguage
        let hour: Int
        let minute: Int
        let weekday: String
        let monthDay: String
        let compactMonthDay: String
        /// 「2026 年 12 月 09 日」/ "Dec 09, 2026"：点阵皮肤宽屏页首的日期
        let yearMonthDay: String
        let dotYMD: String
        let isoWeekdayIndex: Int
    }

    private static let lock = NSLock()
    private static var cached: MinuteEntry?

    private static func formatter(locale: String, format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: locale)
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = format
        return f
    }

    // 中文：星期三 · 12 月 09 日 · 12月9日
    private static let weekdayZh = formatter(locale: "zh_CN", format: "EEEE")
    private static let monthDayZh = formatter(locale: "zh_CN", format: "MM 月 dd 日")
    private static let compactMonthDayZh = formatter(locale: "zh_CN", format: "M月d日")
    private static let yearMonthDayZh = formatter(locale: "zh_CN", format: "yyyy 年 MM 月 dd 日")
    private static let yearMonthDayEn = formatter(locale: "en_US", format: "MMM dd, yyyy")
    // 英文：Wed · Dec 09 · Dec 9
    private static let weekdayEn = formatter(locale: "en_US", format: "EEE")
    private static let monthDayEn = formatter(locale: "en_US", format: "MMM dd")
    private static let compactMonthDayEn = formatter(locale: "en_US", format: "MMM d")
    /// 与语言无关的数字日期
    private static let dotYMD = formatter(locale: "en_US_POSIX", format: "yyyy.MM.dd")

    private static var allFormatters: [DateFormatter] {
        [weekdayZh, monthDayZh, compactMonthDayZh, yearMonthDayZh, weekdayEn, monthDayEn, compactMonthDayEn, yearMonthDayEn, dotYMD]
    }

    /// 系统时区或系统时钟变化时清空分钟缓存，确保立即与系统时间对齐
    static func invalidateCache() {
        lock.lock()
        cached = nil
        let tz = TimeZone.autoupdatingCurrent
        for f in allFormatters {
            f.timeZone = tz
        }
        lock.unlock()
    }

    static func entry(for date: Date, lang: ResolvedLanguage = .zhHans) -> MinuteEntry {
        let tz = TimeZone.autoupdatingCurrent
        let tzOffset = tz.secondsFromGMT(for: date)
        let key = Int(floor((date.timeIntervalSinceReferenceDate + Double(tzOffset)) / 60.0))
        lock.lock()
        if let cached, cached.minuteKey == key, cached.tzOffset == tzOffset, cached.lang == lang {
            lock.unlock()
            return cached
        }
        let comps = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute, .weekday], from: date)
        let w = comps.weekday ?? 1
        let fresh = MinuteEntry(
            minuteKey: key,
            tzOffset: tzOffset,
            lang: lang,
            hour: comps.hour ?? 0,
            minute: comps.minute ?? 0,
            weekday: (lang == .zhHans ? weekdayZh : weekdayEn).string(from: date),
            monthDay: (lang == .zhHans ? monthDayZh : monthDayEn).string(from: date),
            compactMonthDay: (lang == .zhHans ? compactMonthDayZh : compactMonthDayEn).string(from: date),
            yearMonthDay: (lang == .zhHans ? yearMonthDayZh : yearMonthDayEn).string(from: date),
            dotYMD: dotYMD.string(from: date),
            isoWeekdayIndex: ((w + 5) % 7) + 1
        )
        cached = fresh
        lock.unlock()
        return fresh
    }
}

extension Date {
    var cachedHour: Int { CachedDateFormatters.entry(for: self).hour }
    var cachedMinute: Int { CachedDateFormatters.entry(for: self).minute }
    var dotYMD: String { CachedDateFormatters.entry(for: self).dotYMD }

    /// ISO 周序（周一 = 1 … 周日 = 7），符合中文周进度习惯
    var isoWeekdayIndex: Int { CachedDateFormatters.entry(for: self).isoWeekdayIndex }

    func weekday(_ lang: ResolvedLanguage) -> String { CachedDateFormatters.entry(for: self, lang: lang).weekday }
    func monthDay(_ lang: ResolvedLanguage) -> String { CachedDateFormatters.entry(for: self, lang: lang).monthDay }
    func compactMonthDay(_ lang: ResolvedLanguage) -> String { CachedDateFormatters.entry(for: self, lang: lang).compactMonthDay }
}

/// 运行中的版本号：读 App 包的 Info.plist；直接运行构建产物时没有 App 包，为 nil。
/// 离屏导出可用 `BARDESK_APP_VERSION` 指定，让截图与打包后的画面一致。
enum AppVersion {
    static let short: String? = {
        if let raw = ProcessInfo.processInfo.environment["BARDESK_APP_VERSION"], !raw.isEmpty { return raw }
        let bundled = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        return bundled.flatMap { $0.isEmpty ? nil : $0 }
    }()

}

/// 顶栏 / 页首的胶囊标签（设计板 03、04、05）：描边圆角框 + 单行文字
struct TopBarChip: View, Equatable {
    let text: String
    let tint: Color
    let baseUnit: CGFloat

    static func == (lhs: TopBarChip, rhs: TopBarChip) -> Bool {
        lhs.text == rhs.text && lhs.tint == rhs.tint && abs(lhs.baseUnit - rhs.baseUnit) < 0.25
    }

    var body: some View {
        // 与徽标一样按首行基线和旁边的文字对齐
        let padTop = max(2, baseUnit * 0.2)
        let padBottom = max(2, baseUnit * 0.14)
        Text(text)
            .font(SkinText.caption(max(13, baseUnit * 0.66), .medium))
            .foregroundColor(tint.opacity(0.92))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, baseUnit * 0.5)
            .padding(.top, padTop)
            .padding(.bottom, padBottom)
            .background(
                RoundedRectangle(cornerRadius: baseUnit * 0.3, style: .continuous)
                    .fill(tint.opacity(0.13))
            )
            .overlay(
                RoundedRectangle(cornerRadius: baseUnit * 0.3, style: .continuous)
                    .stroke(tint.opacity(0.55), lineWidth: 1)
            )
            .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.firstTextBaseline] - padTop }
    }
}

extension ThermalPressure {
    /// 小尺寸温度条与读数同排时，两款皮肤统一使用短状态，避免英文覆盖右侧温度。
    func label(_ l10n: L10nTable, compact: Bool = false) -> String {
        switch self {
        case .nominal: return l10n.t(compact ? .thermalShortNominal : .thermalPressureNominal)
        case .fair: return l10n.t(compact ? .thermalShortFair : .thermalPressureFair)
        case .serious: return l10n.t(compact ? .thermalShortSerious : .thermalPressureSerious)
        case .critical: return l10n.t(compact ? .thermalShortCritical : .thermalPressureCritical)
        case .unknown: return l10n.t(compact ? .unavailable : .thermalSourceFallback)
        }
    }
}

/// 按实际剩余宽度选择完整的读数组合，避免窄屏截断容量、单位或温区名称。
struct DashboardCaption: View {
    let text: String
    let widget: WidgetID
    let snapshot: MetricsSnapshot
    let l10n: L10nTable

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(text).fixedSize()
            switch widget.canonical {
            case .disk:
                Text(DiskCapacityText.usedTotal(usedGB: snapshot.diskUsedGB, totalGB: snapshot.diskTotalGB))
            case .thermalPower where !snapshot.thermal.channels.isEmpty:
                Text(ThermalMetrics.zoneSummary(snapshot.thermal.channels, limit: 3)).fixedSize()
                Text(ThermalMetrics.zoneSummary(snapshot.thermal.channels, limit: 2))
            case .memory:
                let ratio = snapshot.memoryTotalGB > 0 ? snapshot.memoryUsedGB / snapshot.memoryTotalGB : 0
                Text(l10n.f(.memoryCaptionMatrix, Int((ratio * 100).rounded())))
            default:
                Text(text)
            }
        }
        .help(text)
    }
}

/// 单列竖屏的高度可能只有 80 点。优先并排展示原读数和标题，不挤压图形内的刻度文字。
struct DashboardShortRow<Reading: View>: View {
    let widget: WidgetID
    let snapshot: MetricsSnapshot
    let caption: String
    let rule: Color?
    @ViewBuilder let reading: () -> Reading
    @Environment(\.l10n) private var l10n

    var body: some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: 5) {
                if let rule { Rectangle().fill(rule).frame(height: 2) }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        title.fixedSize()
                        Spacer(minLength: 0)
                        reading().fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        title
                        reading().fixedSize()
                    }
                }
                if proxy.size.height >= 66, !caption.isEmpty {
                    DashboardCaption(text: caption, widget: widget, snapshot: snapshot, l10n: l10n)
                        .font(SkinText.zh(14, .medium))
                        .foregroundStyle(rule == nil ? Theme.textMuted : MatrixPalette.axis)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(.horizontal, 10)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
            .lineLimit(1)
        }
    }

    private var title: some View {
        HStack(spacing: 5) {
            Text(WidgetRegistry.descriptor(widget).title(l10n, narrow: true))
            if widget == .battery {
                Image(systemName: snapshot.battery.status.symbol)
                    .accessibilityLabel(Text(l10n.t(snapshot.battery.status.title)))
            } else if widget == .thermalPower {
                Text(snapshot.thermal.pressure.label(l10n, compact: true))
                    .font(SkinText.caption(12, .medium))
            }
        }
        .font(SkinText.zh(17, .semibold))
        .foregroundStyle(rule == nil ? Theme.text : MatrixPalette.clockWhite)
    }
}

/// 文字放大时按可用图表高度判断，避免沿用画布比例后刻度侵入读数或下一行。
enum DashboardCellSizing {
    static func needsShortRow(height: CGFloat, unit: CGFloat, regular: Bool, matrix: Bool,
                              readoutHeight: CGFloat, captionSize: CGFloat) -> Bool {
        let header = max(matrix ? 26 : 21, unit * 1.25)
        let caption = captionSize * 1.2
        // 标题与图表、读数、说明之间的三处间隔，连同内边距和点阵标题线的间隔。
        let gaps = matrix ? (regular ? 3.0 : 2.04) : (regular ? 2.46 : 1.5)
        let stage = height - header - caption - readoutHeight - unit * gaps
        return height < 160 || stage < (matrix ? 74 : 86)
    }
}
