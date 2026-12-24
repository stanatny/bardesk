import SwiftUI

/// 一页只绘制当前可见的来源。翻页、定时刷新与筛选归外层管理，表盘不直接读凭据或发请求。
struct QuotaTile: View {
    let page: QuotaPage
    let span: Int
    let unit: CGFloat
    let regular: Bool
    let matrix: Bool

    @Environment(\.l10n) private var l10n
    private typealias Ink = DialV2Palette
    private var zh: Bool { l10n.lang == .zhHans }
    private var label: Color { matrix ? MatrixPalette.axis : Ink.label }
    private var sky: Color { matrix ? MatrixPalette.cyan : Ink.sky }
    private var green: Color { matrix ? MatrixPalette.green : Ink.green }
    private var warning: Color { matrix ? MatrixPalette.yellow : Ink.yellow }
    private var pad: CGFloat { unit * (regular ? 1 : 0.85) }
    private var digits: CGFloat { unit * (regular ? 2.45 : 3.05) }
    private var caption: CGFloat { max(14, unit * (regular ? 0.60 : 0.72)) }

    var body: some View {
        GeometryReader { geo in
            if let source = page.source {
                VStack(spacing: unit * (regular ? 0.32 : 0.35)) {
                    if matrix {
                        Rectangle().fill(sky).frame(height: 2).padding(.horizontal, unit * 1.1)
                    }
                    header(source, width: geo.size.width)
                    if let reading = page.reading, reading.money != nil || reading.primaryWindow != nil {
                        content(reading, size: geo.size)
                    } else if page.reading != nil {
                        placeholder(zh ? "暂无该周期数据" : "Period unavailable", symbol: "calendar")
                    } else if page.issue == .waitingForClaude {
                        placeholder(QuotaIssue.waitingForClaude.message(zh), symbol: "clock")
                    } else if page.loading {
                        placeholder(zh ? "正在查询" : "Checking", symbol: "clock")
                    } else if page.failed {
                        placeholder((page.issue ?? .unavailable).message(zh), symbol: "exclamationmark.triangle")
                    } else {
                        placeholder(zh ? "暂无数据" : "No data", symbol: "minus.circle")
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .accessibilityElement(children: .combine)
            } else {
                placeholder(zh ? "请在设置中添加额度来源" : "Add a quota source in Settings", symbol: "slider.horizontal.3")
            }
        }
        .padding(.vertical, regular ? unit * 0.75 : 0)
        .padding(.top, regular || matrix ? 0 : unit * 0.45)
        .foregroundStyle(matrix ? MatrixPalette.clockWhite : Theme.text)
        .lineLimit(1)
        .minimumScaleFactor(0.66)
    }

    @ViewBuilder private func content(_ reading: QuotaReading, size: CGSize) -> some View {
        let spacing = unit * (regular ? 0.32 : 0.35)
        let codeLines = reading.monthTotal != nil && reading.monthCode != nil ? (reading.sharedMonthlyReset ? 1 : 2) : 0
        let extraWeekLines = reading.hasMonthly && reading.week != nil ? 2 : 0
        let detailHeight = CGFloat(codeLines + extraWeekLines) * (caption * 1.2 + 4)
        if size.height < digits * 1.12 + caption + unit * 2.2 + 120 + detailHeight || size.width < 132 {
            shortRows(reading)
        } else if let periods = reading.separatePeriods, span == 2 && size.width >= 300 {
            HStack(spacing: 0) {
                VStack(spacing: spacing) { column(periods.session, split: true) }
                VStack(spacing: spacing) { column(periods.longTerm, split: true) }
            }
            .overlay { divider(horizontal: false) }
        } else if let periods = reading.separatePeriods, span == 1 && page.preferences.stackedPeriods
                    && size.width >= 195 && size.height >= max(315, 245 + 2 * detailHeight) {
            VStack(spacing: 0) {
                mini(periods.session)
                mini(periods.longTerm)
            }
            .overlay { divider(horizontal: true) }
        } else {
            column(reading)
        }
    }

    private func divider(horizontal: Bool) -> some View {
        Rectangle().fill(LinearGradient(
            colors: [.clear, .white.opacity(horizontal ? 0.25 : 0.18), .clear],
            startPoint: horizontal ? .leading : .top, endPoint: horizontal ? .trailing : .bottom
        ))
        .frame(width: horizontal ? nil : 1, height: horizontal ? 1 : nil)
        .padding(.vertical, horizontal ? 0 : unit * 1.2)
    }

    private func header(_ source: QuotaSource, width: CGFloat) -> some View {
        let tight = width < 205
        let stale = page.failed && page.reading != nil
        let subtitle = (!tight && !stale) || source.subtitle != "AI"
        let compactName: String
        switch source {
        case .antigravity, .antigravityClaude: compactName = "AG"
        case .copilot: compactName = "Copilot"
        case .huggingface: compactName = "HF"
        default: compactName = source.title
        }
        return HStack(alignment: .firstTextBaseline, spacing: tight ? 4 : unit * 0.4) {
            Text(tight || stale ? compactName : source.title)
                .font(SkinText.zh(max(17, unit * (regular ? 0.88 : 0.96))))
            if subtitle {
                Text(source.subtitle)
                    .font(tight ? SkinText.zh(12, .medium) : SkinText.caption(14))
                    .foregroundStyle(Theme.textMuted)
            }
            Spacer(minLength: 0)
            if page.loading && page.reading != nil {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(label)
                    .accessibilityLabel(zh ? "正在刷新" : "Refreshing")
            } else if stale, let fetched = page.reading?.fetchedAt {
                let updated = clock(fetched)
                Text(zh ? "旧数据" : "Stale")
                    .font(SkinText.zh(12))
                    .foregroundStyle(warning)
                    .layoutPriority(1)
                    .help(zh ? "上次更新于 \(updated)" : "Last updated at \(updated)")
            }
            if page.count > 1 {
                Text("\(page.index + 1)/\(page.count)")
                    .font(SkinText.caption(tight ? 12 : 14))
                    .foregroundStyle(label)
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, min(width * 0.07, pad))
    }

    private func placeholder(_ text: String, symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 24))
            Text(text).font(SkinText.zh(14, .medium))
        }
        .foregroundStyle(label)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func column(_ reading: QuotaReading, split: Bool = false) -> some View {
        GeometryReader { geo in
            let singleWidth = split ? geo.size.width : geo.size.width / CGFloat(max(span, 1))
            let diameter = max(1, min(
                (singleWidth - 2 * min(pad, singleWidth * 0.1)) * 0.80,
                min(geo.size.height * 0.87, max(1, geo.size.height - 22))
            ) * 0.991)
            HStack(spacing: 0) {
                graphic(reading, diameter: diameter, split: split)
                    .frame(maxWidth: .infinity)
                if let money = reading.money, !page.preferences.hideMoney,
                   let paid = money.paid, let granted = money.granted,
                   span >= 2, geo.size.width >= 300 {
                    VStack(alignment: .leading, spacing: min(diameter * 0.14, 22)) {
                        let vouchers = reading.source == .moonshot || reading.source == .moonshotGlobal
                        portion(vouchers ? (zh ? "现金余额" : "Cash") : (zh ? "充值余额" : "Paid"),
                                paid, money.currency, sky, "creditcard")
                        portion(vouchers ? (zh ? "代金券" : "Vouchers") : (zh ? "赠送余额" : "Granted"),
                                granted, money.currency, Ink.violet, "gift")
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        value(reading, size: digits, mini: false)
            .frame(height: max(20, digits * 1.12))
            .overlay(alignment: .top) {
                title(reading).offset(y: -20)
            }
        footer(reading, mini: false, split: split)
    }

    private func mini(_ reading: QuotaReading) -> some View {
        GeometryReader { geo in
            let diameter = min(geo.size.width * 0.53, geo.size.height * 0.88, 116 * max(1, unit / 15))
            HStack(spacing: 0) {
                graphic(reading, diameter: diameter, split: true)
                VStack(spacing: min(6, geo.size.height * 0.025)) {
                    title(reading)
                    value(reading, size: min(35, geo.size.height * 0.28), mini: true)
                    footer(reading, mini: true)
                }
                .frame(maxWidth: .infinity)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .padding(.horizontal, 8)
    }

    /// 行高不足时先保留每个周期的读数与重置时间，避免压缩表盘后文字相互覆盖。
    private func shortRows(_ reading: QuotaReading) -> some View {
        VStack(spacing: 2) {
            if let session = reading.session, reading.hasLongTerm {
                Text("5h  \(percent(session))%  \(resetText(session, brief: true))")
                    .font(SkinText.zh(13, .medium))
                    .foregroundStyle(tone(session, short: true))
            }
            if reading.hasMonthly, let window = reading.primaryWindow {
                let name = reading.monthTotal != nil ? (zh ? "月度总额" : "Monthly total") : (zh ? "月度代码" : "Monthly code")
                detail(name, window, showReset: false, mini: true)
            } else {
                HStack(spacing: 3) {
                    title(reading)
                    value(reading, size: 20, mini: true)
                }
            }
            footer(reading, mini: false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 4)
    }

    private func number(_ size: CGFloat) -> Font {
        matrix ? SkinText.matrixNumber(size) : SkinText.dialNumber(size)
    }

    private func title(_ reading: QuotaReading) -> some View {
        let text: String
        if let money = reading.money {
            if page.preferences.hideMoney {
                text = zh ? "金额已隐藏" : "Amount hidden"
            } else if reading.source == .openrouterBudget {
                text = zh ? "密钥预算剩余" : "Key budget left"
            } else if reading.source == .vercel {
                text = zh ? "团队余额" : "Team balance"
            } else if money.available == false {
                text = zh ? "账户不可用" : "Unavailable"
            } else {
                text = zh ? "可用余额" : "Balance"
            }
        } else if reading.cycle != nil {
            text = reading.source.isTencent ? (zh ? "套餐总剩余" : "Plan total left") : (zh ? "本期剩余" : "Period left")
        } else if reading.monthTotal != nil {
            text = zh ? "月度总额剩余" : "Monthly total left"
        } else if reading.monthCode != nil {
            text = zh ? "月度代码剩余" : "Monthly code left"
        } else if reading.week != nil {
            text = zh ? "周额度剩余" : "Weekly left"
        } else if reading.daily != nil {
            text = zh ? "今日剩余" : "Daily left"
        } else {
            text = zh ? "5 小时剩余" : "5h left"
        }
        return Text(text).font(SkinText.zh(14, .medium)).foregroundStyle(label)
    }

    private func value(_ reading: QuotaReading, size: CGFloat, mini: Bool) -> some View {
        let text: String
        let suffix: String
        let color: Color
        let approximate = reading.primaryWindow?.approximate == true && reading.money == nil
        if let money = reading.money {
            text = page.preferences.hideMoney ? "••••" : amount(money.total)
            suffix = page.preferences.hideMoney ? "" : money.currency
            color = !page.preferences.hideMoney && money.available == false ? warning : sky
        } else if let window = reading.primaryWindow {
            text = percent(window, prefix: false)
            suffix = "%"
            color = tone(window, short: !reading.hasLongTerm && reading.session != nil)
        } else {
            text = "—"
            suffix = ""
            color = label
        }
        return HStack(alignment: .firstTextBaseline, spacing: mini ? 3 : 5) {
            if approximate {
                Text("≈").font(SkinText.zh(min(21, size * 0.48), .medium)).foregroundStyle(color)
            }
            Text(text).font(number(size)).monospacedDigit().tracking(-size * 0.02)
                .glow(color, radius: mini ? 0 : size * (matrix ? 0.14 : 0.22))
            if !suffix.isEmpty {
                Text(suffix).font(SkinText.caption(mini ? 13 : 15, .semibold))
                    .foregroundStyle(mini ? color : Theme.textMuted)
            }
        }
        .minimumScaleFactor(0.45)
        .padding(.horizontal, mini ? 0 : 6)
        .frame(maxWidth: .infinity)
    }

    private func footer(_ reading: QuotaReading, mini: Bool, split: Bool = false) -> some View {
        // 双格左侧预留同高的位置，让两个表盘、主读数、重置时刻分别对齐。
        let detailSource = split ? page.reading ?? reading : reading
        return VStack(spacing: 3) {
            if !detailSource.sharedMonthlyReset { resetLabel(reading, mini: mini) }
            if detailSource.hasMonthly {
                if detailSource.monthTotal != nil, let code = detailSource.monthCode {
                    detail(zh ? "月度代码" : "Monthly code", code, showReset: !detailSource.sharedMonthlyReset, mini: mini)
                        .opacity(reading.hasMonthly ? 1 : 0)
                        .accessibilityHidden(!reading.hasMonthly)
                }
                if detailSource.sharedMonthlyReset { resetLabel(reading, mini: mini) }
                if let week = detailSource.week {
                    detail(zh ? "周额度" : "Weekly", week, showReset: true, mini: mini)
                        .opacity(reading.hasMonthly ? 1 : 0)
                        .accessibilityHidden(!reading.hasMonthly)
                }
            }
        }
    }

    private func detail(_ name: String, _ window: QuotaWindow, showReset: Bool, mini: Bool) -> some View {
        VStack(spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(name)
                Text("\(percent(window))%").fontWeight(.semibold).foregroundStyle(tone(window, short: false))
            }
            if showReset { Text(resetText(window, brief: mini)) }
        }
        .font(SkinText.zh(mini ? 13 : max(14, caption), .medium))
        .monospacedDigit()
        .foregroundStyle(label)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
    }

    private func resetLabel(_ reading: QuotaReading, mini: Bool) -> some View {
        let text: String
        if let reset = reading.money?.reset {
            text = resetTime(reset)
        } else if reading.money != nil || (reading.cycle != nil && reading.cycle?.reset == nil) {
            let time = clock(reading.fetchedAt)
            text = zh ? "\(time) 更新" : "Updated \(time)"
        } else if let window = reading.primaryWindow {
            text = resetText(window, split: mini)
        } else {
            text = "—"
        }
        return Text(text)
            .font(SkinText.zh(mini ? 14 : caption, .medium))
            .monospacedDigit()
            .foregroundStyle(label)
            .lineLimit(mini ? 2 : 1)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func graphic(_ reading: QuotaReading, diameter: CGFloat, split: Bool) -> some View {
        if let money = reading.money {
            wallet(money.currency, diameter)
        } else if let window = reading.session ?? reading.primaryWindow {
            let short = reading.session != nil
            let k = diameter / 165
            let color = tone(window, short: short)
            ZStack {
                dial(window, diameter, color)
                if short && reading.hasLongTerm {
                    VStack(spacing: diameter < 125 ? 1.5 : 5 * k) {
                        Text(zh ? "5 小时剩余" : "5h left")
                        HStack(alignment: .firstTextBaseline, spacing: 3 * k) {
                            if window.approximate { Text("≈").font(SkinText.zh(k * 17, .medium)) }
                            Text(percent(window, prefix: false)).font(number(k * 38))
                            Text("%").font(SkinText.caption(14 * k))
                        }
                        .foregroundStyle(color)
                        Text(resetText(window, brief: true)).monospacedDigit()
                    }
                    .font(SkinText.zh(max(12, k * 14.5), .medium))
                    .foregroundStyle(label)
                    .frame(width: diameter * 0.68)
                } else if reading.daily != nil || reading.cycle != nil, let remaining = reading.remaining {
                    VStack(spacing: k * 6) {
                        Text(reading.source.countUnit(zh))
                            .font(SkinText.zh(k * 15))
                            .foregroundStyle(label)
                        Text("\(remaining)").font(number(k * 34)).foregroundStyle(color)
                        if let limit = reading.limit {
                            Text("/ \(limit)").font(SkinText.caption(k * 15)).foregroundStyle(label)
                        }
                    }
                    .frame(width: diameter * 0.59)
                } else {
                    VStack(spacing: 10 * k) {
                        Image(systemName: split ? (short ? "clock" : "calendar") : "terminal")
                            .font(.system(size: 40 * k))
                            .foregroundStyle(label)
                        Text(periodLabel(reading)).font(SkinText.zh(15 * k))
                            .foregroundStyle(color)
                    }
                }
            }
            .frame(width: diameter, height: diameter)
        }
    }

    private func dial(_ window: QuotaWindow, _ diameter: CGFloat, _ color: Color) -> some View {
        let k = diameter / 165
        let end = 140 + 2.60 * window.percent
        let stroke = StrokeStyle(lineWidth: 7 * k, lineCap: .round)
        return ZStack {
            Circle().fill(matrix ? MatrixPalette.tray : Ink.faceFill)
                .overlay(Circle().stroke(matrix ? MatrixPalette.gridLine : Ink.faceStroke, lineWidth: 1))
                .padding(4 * k)
            QuotaTicks(major: false).stroke(matrix ? MatrixPalette.axis.opacity(0.65) : Ink.tickMinor)
            QuotaTicks(major: true).stroke(matrix ? MatrixPalette.clockWhite : Ink.tickMajor)
            RingArc(start: .degrees(140), end: .degrees(400), inset: 12 * k)
                .stroke((matrix ? MatrixPalette.unlitMem : Ink.track).opacity(0.7), style: stroke)
            if window.percent > 0 {
                RingArc(start: .degrees(140), end: .degrees(end), inset: 12 * k)
                    .stroke(color, style: stroke)
            }
            Rectangle().fill(.white).frame(width: 2 * k, height: 12 * k)
                .offset(y: -70 * k).rotationEffect(.degrees(90 + end))
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    private func portion(_ text: String, _ value: Decimal, _ currency: String, _ color: Color, _ icon: String) -> some View {
        let prefix = currency == "CNY" ? "¥" : currency == "USD" ? "$" : currency
        return HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 23, weight: .medium)).foregroundStyle(color)
                .frame(width: 39, height: 39)
                .background(Circle().fill(Ink.faceFill).overlay(Circle().stroke(color.opacity(0.4))))
            VStack(alignment: .leading, spacing: 2) {
                Text(text).font(SkinText.zh(14, .medium)).foregroundStyle(label)
                Text("\(prefix) \(amount(value))").font(number(28)).foregroundStyle(color)
            }
            .frame(minWidth: 85, alignment: .leading)
        }
    }

    private func wallet(_ currency: String, _ diameter: CGFloat) -> some View {
        let k = diameter / 165
        let icon = page.preferences.hideMoney ? "lock.circle" : (currency == "CNY" ? "yensign.circle" : "dollarsign.circle")
        return ZStack {
            ForEach(0..<2, id: \.self) { i in
                RoundedRectangle(cornerRadius: 11 * k).fill(i == 0 ? Ink.violet : sky)
                    .frame(width: 116 * k, height: 67 * k)
                    .rotationEffect(.degrees(i == 0 ? -15 : -6))
                    .offset(x: -3 * k, y: i == 0 ? -24 * k : -18 * k)
            }
            RoundedRectangle(cornerRadius: 16 * k)
                .fill(LinearGradient(colors: [Color(red: 0.18, green: 0.29, blue: 0.42), Color(red: 0.07, green: 0.12, blue: 0.21)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 16 * k).stroke(sky, lineWidth: 1.6 * k))
                .overlay(RoundedRectangle(cornerRadius: 12 * k).stroke(sky.opacity(0.42), style: StrokeStyle(lineWidth: k, dash: [3 * k, 3 * k])).padding(6 * k))
                .frame(width: 150 * k, height: 92 * k).offset(x: -4 * k, y: 14 * k)
            Image(systemName: icon).font(.system(size: 38 * k, weight: .medium))
                .foregroundStyle(sky).offset(x: -27 * k, y: 14 * k)
            Capsule().fill(Color(red: 0.15, green: 0.25, blue: 0.36))
                .overlay(Capsule().stroke(sky, lineWidth: k * 1.7))
                .frame(width: 45 * k, height: 28 * k).offset(x: 57 * k, y: 14 * k)
            Circle().fill(sky).frame(width: 9 * k, height: 9 * k).offset(x: 49 * k, y: 14 * k)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    private func periodLabel(_ reading: QuotaReading) -> String {
        if reading.cycle != nil { return reading.source.isTencent ? (zh ? "套餐" : "Plan") : (zh ? "本期" : "Period") }
        if reading.hasMonthly { return zh ? "月度" : "Monthly" }
        if reading.week != nil { return zh ? "7 天" : "7 days" }
        if reading.daily != nil { return zh ? "1 天" : "1 day" }
        return zh ? "5 小时" : "5 hours"
    }

    private func tone(_ window: QuotaWindow, short: Bool) -> Color {
        window.percent <= 20 ? warning : (short ? sky : green)
    }

    private func percent(_ window: QuotaWindow, prefix: Bool = true) -> String {
        let value = window.percent
        let formatted: String
        if value > 0 && value < 1 { formatted = "<1" }
        else if value > 99 && value < 100 { formatted = ">99" }
        else { formatted = String(format: "%.0f", value) }
        return (prefix && window.approximate ? "≈" : "") + formatted
    }

    private func amount(_ value: Decimal) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(2)))
    }

    private func clock(_ date: Date) -> String {
        let time = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
    }

    private func resetText(_ window: QuotaWindow, brief: Bool = false, split: Bool = false) -> String {
        if window.inactive { return zh ? "未触发" : "Inactive" }
        guard let date = window.reset else { return zh ? "重置时间未知" : "No reset time" }
        return resetTime(date, brief: brief, split: split, periodEnd: page.source == .mimoPlan)
    }

    private func resetTime(_ date: Date, brief: Bool = false, split: Bool = false, periodEnd: Bool = false) -> String {
        let seconds = date.timeIntervalSince(page.now)
        if seconds <= 0 { return zh ? "待刷新" : "Awaiting refresh" }
        if page.preferences.countdown {
            guard let minutes = Int(exactly: ceil(seconds / 60)) else { return "—" }
            let remaining: String
            if minutes >= 1440 {
                remaining = "\(minutes / 1440)d \(minutes / 60 % 24)h"
            } else if minutes >= 60 {
                remaining = "\(minutes / 60)h \(minutes % 60)m"
            } else {
                remaining = "\(minutes)m"
            }
            if periodEnd { return zh ? "\(remaining) 后结束" : "Ends in \(remaining)" }
            return zh ? "\(remaining) 后重置" : "In \(remaining)"
        }
        let calendar = Calendar.autoupdatingCurrent
        let time = clock(date)
        let reset = periodEnd ? (zh ? "\(time) 结束" : "Ends \(time)") : (zh ? "\(time) 重置" : "Reset \(time)")
        if calendar.isDate(date, inSameDayAs: page.now) { return reset }
        let components = calendar.dateComponents([.month, .day], from: date)
        let day = String(format: "%02d/%02d", components.month ?? 0, components.day ?? 0)
        if brief {
            if calendar.isDate(date, inSameDayAs: calendar.date(byAdding: .day, value: 1, to: page.now) ?? page.now) {
                return zh ? "明天 \(reset)" : "Tomorrow \(time)"
            }
            return "\(day) \(time)"
        }
        let separator = split ? "\n" : " "
        if zh { return "\(day)\(separator)\(reset)" }
        return (periodEnd ? "Ends " : "Reset ") + day + separator + time
    }
}

private struct QuotaTicks: Shape {
    let major: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = min(rect.width, rect.height) * 0.495
        for i in 0...50 where (i % 5 == 0) == major {
            let angle = (140 + Double(i) * 5.2) * .pi / 180
            func point(_ r: CGFloat) -> CGPoint {
                CGPoint(x: rect.midX + r * cos(angle), y: rect.midY + r * sin(angle))
            }
            path.move(to: point(radius))
            path.addLine(to: point(radius * (major ? 0.935 : 0.965)))
        }
        return path
    }
}
