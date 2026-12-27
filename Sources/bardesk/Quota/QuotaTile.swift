import SwiftUI

/// 实际操作由翻页层上方的原生按钮处理。加载时保留位置，防止连按误翻页。
struct QuotaLoginRetry: View {
    let page: QuotaPage
    let zh: Bool
    var compact = false
    @Environment(\.quotaClickEnabled) private var clickEnabled

    var body: some View {
        if clickEnabled, page.issue == .signIn, let source = page.source, page.preferences.access(source) == .direct {
            HStack(spacing: 5) {
                Image(systemName: page.loading ? "hourglass" : "arrow.clockwise")
                Text(page.loading ? (zh ? "拉取中…" : "Fetching…") : (zh ? "重新拉取" : "Refresh"))
            }
            .font(SkinText.zh(compact ? 12 : 14, .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: compact ? 88 : 108, minHeight: compact ? 24 : 30)
            .background(.black.opacity(0.36), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.48), lineWidth: 1))
            .opacity(page.loading ? 0.72 : 1)
            .accessibilityHidden(true)
            .anchorPreference(key: QuotaLoginTargets.self, value: .bounds) {
                [source: .init(bounds: $0, loading: page.loading)]
            }
        }
    }
}

/// 来源名与读数同处表盘内，标题行只保留组件、分组、刷新状态和页码。
struct QuotaTile: View {
    let page: QuotaPage
    let span: Int
    let unit: CGFloat
    let regular: Bool
    let matrix: Bool
    var companion: QuotaPage? = nil
    var dialTextScale: CGFloat = 1

    @Environment(\.l10n) private var l10n

    var body: some View {
        GeometryReader { geo in
            let zh = l10n.lang == .zhHans
            if geo.size.height < 168 {
                HStack(spacing: 8) {
                    shortPanel(page: page, zh: zh, showIndex: companion == nil)
                    if let companion { shortPanel(page: companion, zh: zh, showIndex: true) }
                }
                .padding(.horizontal, 10)
                .frame(width: geo.size.width, height: geo.size.height)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
            } else if matrix {
                QuotaMatrix(page: page, span: span, unit: unit, regular: regular, companion: companion)
            } else if let companion {
                // 先平分整块，再给每列加内边距；与上排网格和左右翻页热区使用相同的中线。
                let cell = DialCellMetrics(unit: unit, isRegular: regular, textScale: dialTextScale)
                let half = geo.size.width / 2
                HStack(spacing: 0) {
                    QuotaDial(page: page, span: 1, unit: unit, regular: regular, zh: zh)
                        .pairedPanel(cell, showIndex: false)
                        .frame(width: half)
                    QuotaDial(page: companion, span: 1, unit: unit, regular: regular, zh: zh)
                        .pairedPanel(cell, showIndex: true)
                        .frame(width: half)
                        .overlay(alignment: .leading) { cell.divider }
                }
            } else {
                QuotaDial(page: page, span: span, unit: unit, regular: regular, zh: zh)
            }
        }
    }

    /// 单列多行的竖屏把来源、状态和页码合并到一行，剩余空间逐行展示同一来源的各周期。
    private func shortPanel(page: QuotaPage, zh: Bool, showIndex: Bool) -> some View {
        let p = QuotaPresentation(page: page, zh: zh)
        let label = matrix ? MatrixPalette.axis : DialV2Palette.label
        return VStack(alignment: .leading, spacing: 1) {
            if matrix { Rectangle().fill(label).frame(height: 2) }
            ViewThatFits(in: .horizontal) {
                shortHeading(page, p, showIndex: showIndex, label: label, split: false)
                shortHeading(page, p, showIndex: showIndex, label: label, split: true)
            }
            if let reading = page.reading, reading.primaryWindow != nil || reading.money != nil {
                if let session = reading.session, reading.hasLongTerm {
                    shortPeriod(zh ? "5 小时" : "5h", window: session, p: p)
                }
                if reading.hasMonthly, let week = reading.week {
                    shortPeriod(zh ? "本周" : "Weekly", window: week, p: p)
                }
                if reading.monthTotal != nil, let code = reading.monthCode {
                    shortPeriod(zh ? "月度代码" : "Monthly code", window: code, p: p)
                }
                if let window = reading.primaryWindow {
                    shortPeriod(p.title(reading), window: window, p: p, footer: p.footer(reading))
                } else if let money = reading.money {
                    let value = page.preferences.hideMoney ? "••••" : p.amount(money.total) + " " + money.currency
                    ViewThatFits(in: .horizontal) {
                        Text(p.title(reading) + "  " + value).fixedSize()
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.title(reading))
                            Text(value).fontWeight(.semibold)
                        }
                    }
                    Text(p.footer(reading)).foregroundStyle(label)
                }
                if reading.remaining != nil { Text(p.counts(reading)).lineLimit(2) }
                if let amounts = reading.planAmounts { Text(p.plan(amounts)).lineLimit(2) }
                QuotaCreditsLine(presentation: p, matrix: matrix, size: 12)
            } else {
                Text(p.placeholder.title).lineLimit(2)
                if page.issue == .signIn {
                    QuotaLoginRetry(page: page, zh: zh, compact: true)
                } else if let detail = p.placeholder.detail { Text(detail).foregroundStyle(label).lineLimit(2) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(SkinText.zh(12, .medium))
        .foregroundStyle(matrix ? MatrixPalette.clockWhite : Theme.text)
        .accessibilityElement(children: .combine)
    }

    private func shortHeading(_ page: QuotaPage, _ p: QuotaPresentation, showIndex: Bool, label: Color, split: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Text(page.source?.title ?? l10n.t(.quotaTitle)).font(SkinText.zh(15, .bold))
                if !split { sourceLabel(p, label: label) }
                Spacer(minLength: 0)
                if !split && !p.isEstimate { shortStatus(page, zh: p.zh) }
                if showIndex, page.count > 1 { Text("\(page.index + 1)/\(page.count)").foregroundStyle(label) }
            }
            if split {
                HStack(spacing: 4) {
                    sourceLabel(p, label: label)
                    if !p.isEstimate { shortStatus(page, zh: p.zh) }
                }
            }
        }
    }

    @ViewBuilder private func sourceLabel(_ p: QuotaPresentation, label: Color) -> some View {
        let caption = p.estimateCaption ?? p.subtitle
        if !caption.isEmpty { Text(caption).foregroundStyle(label).help(p.captionHelp) }
    }

    @ViewBuilder private func shortStatus(_ page: QuotaPage, zh: Bool) -> some View {
        if page.reading != nil {
            if page.loading { Text(zh ? "刷新中" : "Refreshing") }
            else if page.failed { Text(zh ? "旧数据" : "Stale") }
        }
    }

    /// 周期与百分比始终成对。整行放不下时让时间独占下一行，保留完整日期和时分。
    private func shortPeriod(_ title: String, window: QuotaWindow, p: QuotaPresentation, footer: String? = nil) -> some View {
        let value = Text(p.percent(window) + "%").fontWeight(.bold)
            .foregroundStyle(QuotaPresentation.color(window, matrix: matrix))
        let reset = Text(footer ?? p.reset(window)).foregroundStyle(matrix ? MatrixPalette.axis : DialV2Palette.label)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                Text(title)
                value
                Spacer(minLength: 0)
                reset
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(title)
                    Spacer(minLength: 0)
                    value.fixedSize()
                }
                reset
            }
        }
    }
}

/// 优先展示完整余额。窄格先精简更新时间，再退到只显示余额，仍可通过悬停或朗读核对时间。
struct QuotaCreditsLine: View {
    let presentation: QuotaPresentation
    let matrix: Bool
    let size: CGFloat
    var showsUpdate = true

    var body: some View {
        if let credits = presentation.credits, let update = presentation.lastRead {
            let secondary = matrix ? MatrixPalette.axis : DialV2Palette.label
            let label = Text(credits.label).font(SkinText.zh(size, .medium)).foregroundColor(secondary)
            let value = Text(credits.value).font(SkinText.zh(size + 2, .semibold)).monospacedDigit()
                .foregroundColor(matrix ? MatrixPalette.clockWhite : Theme.text)
            let balance = label + Text("  ") + value
            let spoken = presentation.page.preferences.hideMoney ? (presentation.zh ? "已隐藏" : "Hidden") : credits.value
            ViewThatFits(in: .horizontal) {
                if showsUpdate {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        balance
                        Text(update.label)
                    }
                    .fixedSize()
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(presentation.zh ? "积分" : "Credits")
                        value
                        Image(systemName: "arrow.clockwise")
                        Text(update.stamp)
                    }
                    .fixedSize()
                }
                balance.minimumScaleFactor(0.65)
            }
            .font(SkinText.zh(size - 1, .medium)).monospacedDigit()
            .foregroundStyle(secondary)
            .lineLimit(1)
            .help(update.label)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(credits.label + " " + spoken + (showsUpdate ? ", " + update.label : ""))
        }
    }
}

/// 界面语言显式传给左右两侧，避免未挂载的子视图读到默认语言。
private struct QuotaDial: View {
    let page: QuotaPage
    let span: Int
    let unit: CGFloat
    let regular: Bool
    private typealias Ink = DialV2Palette
    let zh: Bool
    private var p: QuotaPresentation { .init(page: page, zh: zh) }
    private var label: Color { Ink.label }
    private var pad: CGFloat { unit * (regular ? 1 : 0.85) }
    private var digits: CGFloat { unit * (regular ? 2.45 : 3.05) }
    private var spacing: CGFloat { unit * (regular ? 0.32 : 0.35) }

    // 并排时两列共用同一条百分比基线，另一列只留空间，不重复显示积分。
    private var creditsHeight: CGFloat { 20 }
    private var creditsSpace: CGFloat { creditsHeight + spacing }

    var body: some View {
        GeometryReader { geo in
            let compact = isCompact(geo.size)
            VStack(spacing: compact ? 2 : spacing) {
                header(compact: compact, width: geo.size.width)
                sourceContent(compact: compact, width: geo.size.width)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .padding(.horizontal, pad)
        .padding(.vertical, regular ? unit * 0.75 : 0)
        .padding(.top, regular ? 0 : unit * 0.45)
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .accessibilityElement(children: .combine)
    }

    private func isCompact(_ size: CGSize) -> Bool {
        size.height < digits * 1.12 + 184 || size.width < 136
    }

    /// 双来源各占一个完整网格。标题说明主读数的周期，积分和附加周期留在说明行。
    func pairedPanel(_ cell: DialCellMetrics, showIndex: Bool) -> some View {
        GeometryReader { geo in
            let width = geo.size.width - 2 * cell.inset
            let short = DashboardCellSizing.needsShortRow(height: geo.size.height, unit: unit, regular: regular,
                                                         matrix: false, readoutHeight: cell.readoutHeight,
                                                         captionSize: cell.captionSize)
            let compact = short || width < 130
            VStack(spacing: compact ? 2 : cell.spacing) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(zh ? "AI 额度" : "AI QUOTA")
                        .font(SkinText.zh(compact ? 13 : cell.titleSize, .semibold)).foregroundStyle(Theme.text)
                    if !compact, width >= 200, let reading = page.reading {
                        Text(p.title(reading)).font(SkinText.zh(cell.captionSize, .medium))
                    }
                    Spacer(minLength: 0)
                    if showIndex && page.count > 1 {
                        Text("\(page.index + 1)/\(page.count)").font(SkinText.caption(compact ? 12 : 14))
                    }
                }
                .foregroundStyle(label)
                if !compact, width < 200, let reading = page.reading {
                    Text(p.title(reading)).font(SkinText.zh(13, .medium)).foregroundStyle(label)
                }
                if !compact, let reading = page.reading, reading.money != nil || reading.primaryWindow != nil,
                   !page.preferences.stackedPeriods || reading.separatePeriods == nil {
                    alignedColumn(reading, cell: cell, width: width)
                } else {
                    pairedStatus
                    sourceContent(compact: compact, width: width)
                }
            }
            .padding(.horizontal, cell.inset)
            .padding(.vertical, regular ? unit * 0.75 : 0)
            .padding(.top, regular ? 0 : unit * 0.45)
        }
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .accessibilityElement(children: .combine)
    }

    private var pairedStatus: some View {
        HStack(spacing: 4) {
            if let caption = p.estimateCaption {
                Text(caption).minimumScaleFactor(0.65).help(p.captionHelp)
            } else if !p.subtitle.isEmpty {
                Text(p.subtitle).minimumScaleFactor(0.55)
            }
            Spacer(minLength: 0)
            if !p.isEstimate { refreshState }
        }
        .font(SkinText.zh(12, .medium))
        .foregroundStyle(label)
        .frame(height: 16)
    }

    @ViewBuilder private func alignedColumn(_ reading: QuotaReading, cell: DialCellMetrics, width: CGFloat) -> some View {
        // 窄格在盘下单独放一行明细；两列留白相同，积分和月度代码不会改变盘心或读数基线。
        let narrow = width < 340
        let extra = Group {
            details(reading, brief: width < 230)
            QuotaCreditsLine(presentation: p, matrix: false, size: width < 400 ? 12 : 14)
        }
        GeometryReader { geo in
            let h = geo.size.height
            let diameter = DialCellMetrics.diameter(width: width, height: h)
            let room = h - 2 * max(0, creditsHeight - cell.spacing)
            let d = narrow ? min(diameter, max(1, room)) : diameter
            graphic(reading, d, calendar: false, horizontal: true)
                .frame(width: width, height: h)
        }
        .overlay(alignment: .top) { pairedStatus }
        .overlay(alignment: .bottom) {
            if narrow { HStack(spacing: 4) { extra }.offset(y: cell.spacing) }
        }
        value(reading, size: cell.numSize, width: width)
            .frame(height: cell.readoutHeight)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(footer(reading, updatedFooter: false)).monospacedDigit()
            if !narrow { extra }
        }
        .font(SkinText.zh(cell.captionSize, .medium))
        .foregroundStyle(label)
        .frame(maxWidth: .infinity)
        .frame(height: max(18, cell.captionSize * 1.2))
    }

    @ViewBuilder private func sourceContent(compact: Bool, width: CGFloat) -> some View {
        if let reading = page.reading, reading.money != nil || reading.primaryWindow != nil {
            if span == 2, let countdown = p.resetCountdown {
                HStack(spacing: 0) {
                    if compact { compactContent(reading, updatedFooter: true) }
                    else { column(reading, updatedFooter: true) }
                    QuotaResetDial(countdown: countdown, digits: digits, spacing: spacing)
                        .padding(.bottom, !compact && reading.codexCredits != nil ? creditsSpace : 0)
                }
            } else if compact {
                compactContent(reading)
            } else if let pair = reading.separatePeriods, span == 2 && width >= 286 {
                HStack(spacing: 0) {
                    column(pair.session)
                        .padding(.bottom, reading.codexCredits == nil ? 0 : creditsSpace)
                    column(pair.longTerm, calendar: true)
                }
            } else if let pair = reading.separatePeriods, page.preferences.stackedPeriods,
                      span == 1 && width >= 176 {
                VStack(spacing: 0) {
                    mini(pair.session, calendar: false)
                    Rectangle().fill(label.opacity(0.22)).frame(height: 1)
                    mini(pair.longTerm, calendar: true)
                    QuotaCreditsLine(presentation: p, matrix: false, size: 14)
                }
            } else if let money = reading.money, !page.preferences.hideMoney, span == 2,
                      let paid = money.paid, let granted = money.granted, width >= 324 {
                HStack(spacing: 0) {
                    column(reading)
                    let vouchers = reading.source == .moonshot || reading.source == .moonshotGlobal
                    VStack(alignment: .leading, spacing: 28) {
                        portion(vouchers ? (zh ? "现金余额" : "Cash") : (zh ? "充值余额" : "Paid"),
                                paid, money.currency, Theme.text, "creditcard")
                        portion(vouchers ? (zh ? "代金券" : "Vouchers") : (zh ? "赠送余额" : "Granted"),
                                granted, money.currency, Theme.text, "gift")
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                column(reading)
            }
        } else {
            placeholder(compact: compact)
        }
    }

    @ViewBuilder private var refreshState: some View {
        if let reading = page.reading {
            if page.loading {
                Text(zh ? "刷新中" : "Refreshing").font(SkinText.zh(13))
            } else if page.failed {
                Text(page.retryAt == nil ? (zh ? "旧数据" : "Stale") : (zh ? "旧数据 · 自动重试" : "Stale · auto retry"))
                    .font(SkinText.zh(12)).foregroundStyle(Theme.text)
                    .help((zh ? "上次更新于 " : "Last updated at ") + p.time(reading.fetchedAt))
            }
        }
    }

    private func header(compact: Bool, width: CGFloat) -> some View {
        let small = compact || width < 210
        let wrapped = width < 210
        let estimate = p.estimateCaption
        let showGroup = !p.subtitle.isEmpty
            && (compact || (span == 1 && page.reading?.separatePeriods != nil))
            && (page.reading == nil || (!page.failed && !page.loading))
        let showSubtitle = estimate != nil || showGroup
        let subtitle = Text(estimate ?? p.subtitle)
            .font(SkinText.zh(small ? 12 : 14, .medium)).help(p.captionHelp)
        // 窄格把来源分组和刷新状态放在第二行，保留完整标题和页码。
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(zh ? "AI 额度" : "AI QUOTA").font(SkinText.zh(small ? 13 : 17, .semibold))
                    .foregroundStyle(Theme.text)
                if showSubtitle && !wrapped { subtitle }
                Spacer(minLength: 0)
                if !wrapped && estimate == nil { refreshState }
                if page.count > 1 {
                    Text("\(page.index + 1)/\(page.count)").font(SkinText.caption(small ? 12 : 14)).layoutPriority(1)
                }
            }
            .frame(height: small ? 16 : 21)
            if wrapped {
                if showSubtitle { subtitle }
                else { refreshState }
            }
        }
        .foregroundStyle(label)
    }

    private func brand(_ size: CGFloat, width: CGFloat) -> some View {
        Text(page.source?.title ?? "").font(SkinText.zh(size, .bold)).tracking(-0.5)
            .foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.55)
            .frame(width: width)
            .accessibilityAddTraits(.isHeader)
    }

    private func placeholder(compact: Bool) -> some View {
        let state = p.placeholder
        let icon = page.source == nil ? "slider.horizontal.3" : page.loading ? "arrow.down.circle"
            : page.retryAt != nil ? "arrow.clockwise.circle" : page.issue == .waitingForClaude ? "clock" : "info.circle"
        return VStack(spacing: compact ? 3 : 8) {
            GeometryReader { geo in
                let d = max(1, min(geo.size.width * 0.82, geo.size.height * 0.91, 188))
                ZStack {
                    if !compact {
                        Circle().fill(Ink.faceFill)
                        Circle().stroke(label.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [3, 5])).padding(6)
                    }
                    VStack(spacing: compact ? 2 : 8) {
                        if !compact || page.source == nil {
                            Image(systemName: icon).font(.system(size: d * 0.15, weight: .medium)).foregroundStyle(label)
                        }
                        if page.source != nil {
                            brand(compact ? 19 : d * 0.14, width: compact ? geo.size.width : d * 0.77)
                            if !compact && !p.subtitle.isEmpty {
                                Text(p.subtitle).font(SkinText.zh(14)).foregroundStyle(label)
                            }
                        }
                    }
                }
                .frame(width: d, height: d)
                .frame(width: geo.size.width, height: geo.size.height)
            }
            Text(state.title).font(SkinText.zh(compact ? 16 : 22, .semibold)).lineLimit(2).multilineTextAlignment(.center)
            if page.issue == .signIn {
                QuotaLoginRetry(page: page, zh: zh, compact: compact)
            } else if let detail = state.detail {
                Text(detail).font(SkinText.zh(compact ? 12 : 14, .medium)).foregroundStyle(label)
                    .lineLimit(2).multilineTextAlignment(.center)
            }
        }
    }

    private func tone(_ window: QuotaWindow?) -> Color { QuotaPresentation.color(window, matrix: false) }

    private func column(_ reading: QuotaReading, calendar: Bool = false, updatedFooter: Bool = false) -> some View {
        let weekRow = reading.hasMonthly && reading.week != nil
        let codeRow = reading.monthTotal != nil && reading.monthCode != nil
        let extraHeight: CGFloat = (weekRow ? 25 : 0) + (codeRow ? 25 : 0)
        return VStack(spacing: spacing) {
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let d = max(1, min(190, w * 0.80, h - 21 - extraHeight))
                graphic(reading, d, calendar: calendar)
                    .frame(width: w, height: h)
                    .offset(y: -extraHeight / 2)
                    .overlay(alignment: .bottom) {
                        VStack(spacing: 3) {
                            details(reading, brief: w < 210)
                            Text(p.title(reading)).font(SkinText.zh(14, .medium))
                        }.foregroundStyle(label)
                    }
            }
            GeometryReader { geo in
                value(reading, size: digits, width: geo.size.width)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(height: digits * 1.12)
            Text(footer(reading, updatedFooter: updatedFooter))
                .font(SkinText.zh(14, .medium)).monospacedDigit().foregroundStyle(label)
                .frame(maxWidth: .infinity)
            if reading.codexCredits != nil {
                QuotaCreditsLine(presentation: p, matrix: false, size: 14, showsUpdate: !updatedFooter)
                    .frame(height: creditsHeight)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func value(_ reading: QuotaReading, size: CGFloat, width: CGFloat) -> some View {
        if reading.money != nil && page.preferences.hideMoney {
            Text("••••").font(SkinText.zh(min(38, size), .bold)).tracking(5).foregroundStyle(label)
        } else {
            let text = reading.money.map { p.amount($0.total) } ?? reading.primaryWindow.map { p.percent($0) } ?? "—"
            let suffix = reading.money?.currency ?? "%"
            let room = max(1, width - (reading.money != nil ? 46 : 23))
            let fitted = min(size, room / (0.55 * CGFloat(max(text.count, 1)) + 0.2))
            Readout(value: text, unit: suffix, color: tone(reading.primaryWindow), numberSize: fitted)
        }
    }

    @ViewBuilder private func details(_ reading: QuotaReading, brief: Bool = false) -> some View {
        if reading.hasMonthly, let week = reading.week {
            detail(zh ? "周剩余" : "Week", week, showReset: true, brief: brief)
        }
        if reading.monthTotal != nil, let code = reading.monthCode {
            detail(zh ? "月度代码" : "Code", code, showReset: !reading.sharedMonthlyReset, brief: brief)
        }
    }

    private func detail(_ name: String, _ window: QuotaWindow, showReset: Bool, brief: Bool) -> some View {
        // 名称、数值和时间一起缩放，避免 HStack 先挤掉日期末尾的分钟。
        let value = Text(p.percent(window) + "%").foregroundColor(tone(window)).fontWeight(.semibold)
        let reset = showReset ? " · " + p.reset(window, brief: brief) : ""
        return Text("\(name) \(value)\(reset)")
            .font(SkinText.zh(brief ? 12 : 13, .medium)).monospacedDigit().foregroundStyle(label)
    }

    private func mini(_ reading: QuotaReading, calendar: Bool) -> some View {
        GeometryReader { geo in
            let d = min(geo.size.width * 0.51, geo.size.height * 0.88, 122)
            HStack(spacing: 3) {
                graphic(reading, d, calendar: calendar, mini: true)
                VStack(spacing: 3) {
                    Text(p.title(reading)).font(SkinText.zh(14))
                    value(reading, size: 34, width: geo.size.width - d - 3).frame(height: 40)
                    if reading.hasMonthly, let week = reading.week {
                        miniDetail(zh ? "周剩余" : "Week", week, showReset: true)
                    }
                    if reading.monthTotal != nil, let code = reading.monthCode {
                        miniDetail(zh ? "月度代码" : "Code", code, showReset: !reading.sharedMonthlyReset)
                    }
                    Text(p.footer(reading)).font(SkinText.zh(13, .medium)).lineLimit(2).multilineTextAlignment(.center)
                }
                .foregroundStyle(label).frame(maxWidth: .infinity)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    @ViewBuilder private func miniDetail(_ title: String, _ window: QuotaWindow, showReset: Bool) -> some View {
        detail(title, window, showReset: false, brief: true)
        if showReset {
            Text(p.reset(window, brief: true)).font(SkinText.zh(12)).monospacedDigit()
        }
    }

    private func updated(_ date: Date) -> String {
        zh ? "\(p.time(date)) 更新" : "Updated \(p.time(date))"
    }

    private func footer(_ reading: QuotaReading, updatedFooter: Bool) -> String {
        reading.planAmounts.map(p.plan) ?? (updatedFooter ? updated(reading.fetchedAt) : p.footer(reading))
    }

    /// 竖排放不下时按本列的实际空间尝试横排，给中英文明细至少留 168 点。
    private func compactContent(_ reading: QuotaReading, updatedFooter: Bool = false) -> some View {
        GeometryReader { geo in
            let gap: CGFloat = 12
            let diameter = min(160, geo.size.height, geo.size.width - gap - 168)
            if diameter >= 100 {
                let width = min(224, geo.size.width - diameter - gap)
                // 小盘内只放来源名，5 小时读数和重置时间随明细移到右侧。
                let mini = diameter < 136
                HStack(spacing: gap) {
                    graphic(reading, diameter, calendar: false, mini: mini, horizontal: true)
                    if mini {
                        shortRows(reading, updatedFooter: updatedFooter, showBrand: false)
                            .frame(width: width)
                    } else {
                        horizontalReadout(reading, width: width, updatedFooter: updatedFooter)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            } else {
                shortRows(reading, updatedFooter: updatedFooter)
            }
        }
    }

    private func horizontalReadout(_ reading: QuotaReading, width: CGFloat, updatedFooter: Bool) -> some View {
        let size = min(digits, 46)
        return VStack(spacing: 4) {
            Text(p.title(reading))
            value(reading, size: size, width: width).frame(height: size * 1.12)
            Text(footer(reading, updatedFooter: updatedFooter)).monospacedDigit()
            // 两列都为附加周期或积分留一行，避免主读数上下跳动。
            VStack(spacing: 2) {
                details(reading, brief: width < 210)
                QuotaCreditsLine(presentation: p, matrix: false, size: 14, showsUpdate: !updatedFooter)
            }
            .frame(minHeight: creditsHeight)
        }
        .padding(.top, 12)
        .font(SkinText.zh(14, .medium)).foregroundStyle(label)
        .frame(width: width)
    }

    /// 矮格优先保留名称、各周期剩余量及重置时间。
    private func shortRows(_ reading: QuotaReading, updatedFooter: Bool, showBrand: Bool = true) -> some View {
        VStack(spacing: 2) {
            if showBrand {
                Text(reading.source.title).font(SkinText.zh(18, .bold)).foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity).minimumScaleFactor(0.6)
            }
            if let session = reading.session, reading.hasLongTerm {
                detail("5h", session, showReset: true, brief: true)
            }
            HStack(spacing: 4) {
                Text(p.title(reading))
                if let money = reading.money {
                    Text(page.preferences.hideMoney ? "••••" : p.amount(money.total) + " " + money.currency)
                        .foregroundStyle(Theme.text).layoutPriority(1)
                } else if let window = reading.primaryWindow {
                    Text(p.percent(window) + "%").foregroundStyle(tone(window)).bold()
                }
            }
            if reading.remaining != nil { Text(p.counts(reading, includeUnit: false)) }
            details(reading, brief: true)
            if let plan = reading.planAmounts { Text(p.plan(plan)) }
            Text(updatedFooter ? updated(reading.fetchedAt) : p.footer(reading))
            QuotaCreditsLine(presentation: p, matrix: false, size: 12, showsUpdate: !updatedFooter)
        }.font(SkinText.zh(13, .medium)).foregroundStyle(label).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func graphic(_ reading: QuotaReading, _ d: CGFloat, calendar: Bool, mini: Bool = false,
                         horizontal: Bool = false) -> some View {
        let window = reading.session ?? reading.primaryWindow
        let k = d / 188
        let color = tone(window)
        return ZStack {
            if let window {
                dial(window, d, color)
            } else {
                Circle().fill(Ink.faceFill).overlay(Circle().stroke(label.opacity(0.24))).padding(d * 0.022)
                Circle().stroke(label.opacity(0.46), lineWidth: 1.2).padding(d * 0.074)
            }
            if calendar {
                VStack(spacing: 8 * k) {
                    Image(systemName: "calendar").font(.system(size: 32 * k, weight: .medium)).foregroundStyle(label)
                    Text(reading.hasMonthly ? (zh ? "本月" : "Monthly") : (zh ? "本周" : "Weekly"))
                        .font(SkinText.zh(20 * k, .bold)).foregroundStyle(color)
                }
            } else if mini {
                brand(32 * k, width: d * 0.69)
            } else if let session = reading.session, reading.hasLongTerm {
                VStack(spacing: 4 * k) {
                    brand(24 * k, width: d * 0.59)
                    Text(zh ? "5 小时剩余" : "5h left").font(SkinText.zh(15 * k, .medium))
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(p.percent(session)).font(SkinText.dialNumber(38 * k))
                        Text("%").font(SkinText.caption(15 * k))
                    }.foregroundStyle(color)
                    Text(p.reset(session, brief: true)).font(SkinText.zh(15 * k, .medium)).monospacedDigit()
                        .minimumScaleFactor(0.55)
                        .frame(width: d * (horizontal ? 0.54 : 0.64))
                        .offset(y: horizontal ? 6 * k : 0)
                }.foregroundStyle(label).offset(y: 6 * k)
            } else {
                VStack(spacing: 7 * k) {
                    if reading.money != nil {
                        Image(systemName: page.preferences.hideMoney ? "lock" : (reading.source == .openrouterBudget ? "key" : "wallet.bifold"))
                            .font(.system(size: 23 * k, weight: .medium))
                    }
                    brand((reading.source.title.count <= 6 ? 32 : 26) * k, width: d * 0.69)
                    if !horizontal && !p.subtitle.isEmpty && !p.isEstimate {
                        Text(p.subtitle).font(SkinText.zh(17 * k, .semibold)).frame(width: d * 0.68)
                    }
                    if reading.remaining != nil {
                        Text(p.counts(reading, includeUnit: false)).font(SkinText.zh(16 * k)).monospacedDigit().foregroundStyle(color)
                            .frame(width: d * 0.70)
                    } else if reading.planAmounts != nil {
                        Text(span == 2 && p.resetCountdown != nil ? updated(reading.fetchedAt) : p.footer(reading))
                            .font(SkinText.zh(15 * k, .medium)).frame(width: d * 0.65)
                    }
                }.foregroundStyle(label)
            }
        }.frame(width: d, height: d)
    }

    private func dial(_ window: QuotaWindow, _ diameter: CGFloat, _ color: Color) -> some View {
        let k = diameter / 165
        let end = 140 + 2.60 * window.percent
        let stroke = StrokeStyle(lineWidth: 7 * k, lineCap: .round)
        return ZStack {
            Circle().fill(Ink.faceFill)
                .overlay(Circle().stroke(Ink.faceStroke, lineWidth: 1))
                .padding(4 * k)
            QuotaTicks(major: false).stroke(Ink.tickMinor)
            QuotaTicks(major: true).stroke(Ink.tickMajor)
            RingArc(start: .degrees(140), end: .degrees(400), inset: 12 * k)
                .stroke((Ink.track).opacity(0.7), style: stroke)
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
                Text("\(prefix) \(p.amount(value))").font(SkinText.dialNumber(28)).foregroundStyle(color)
            }
            .frame(minWidth: 85, alignment: .leading)
        }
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
