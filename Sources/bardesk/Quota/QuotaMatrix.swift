import SwiftUI

/// 点阵刻度的生产额度视图。只消费当前页快照，不读取凭据、不发起查询。
struct QuotaMatrix: View {
    let page: QuotaPage
    let span: Int
    let unit: CGFloat
    let regular: Bool
    var companion: QuotaPage? = nil

    @Environment(\.l10n) private var l10n

    var body: some View {
        if let companion {
            GeometryReader { geometry in
                let layout = QuotaMatrixLayout(size: geometry.size, unit: unit, regular: regular)
                VStack(alignment: .leading, spacing: layout.gap) {
                    pairedHeader(companion, layout: layout)
                    HStack(alignment: .top, spacing: layout.gap * 2) {
                        QuotaMatrixSingle(page: page, span: 1, unit: unit, regular: regular, paired: true,
                                          reserveCredits: companion.reading?.codexCredits != nil)
                        QuotaMatrixSingle(page: companion, span: 1, unit: unit, regular: regular, paired: true,
                                          reserveCredits: page.reading?.codexCredits != nil)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, layout.padding)
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
        } else {
            QuotaMatrixSingle(page: page, span: span, unit: unit, regular: regular)
        }
    }

    private func pairedHeader(_ next: QuotaPage, layout: QuotaMatrixLayout) -> some View {
        VStack(alignment: .leading, spacing: layout.headerGap) {
            HStack(spacing: layout.gap * 2) {
                Rectangle().fill(headerColor(page)).frame(height: 2)
                Rectangle().fill(headerColor(next)).frame(height: 2)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(l10n.lang == .zhHans ? "AI 额度" : "AI QUOTA")
                    .font(SkinText.zh(layout.headerSize, .bold))
                    .foregroundStyle(MatrixPalette.clockWhite)
                Spacer(minLength: 2)
                if page.count > 1 {
                    Text("\(page.index + 1)/\(page.count)")
                        .font(SkinText.caption(layout.captionSize))
                        .foregroundStyle(MatrixPalette.axis)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.77)
    }

    private func headerColor(_ value: QuotaPage) -> Color {
        guard let reading = value.reading, !value.failed else { return MatrixPalette.axis }
        let weakest = [reading.session, reading.week, reading.monthTotal, reading.monthCode, reading.cycle, reading.daily]
            .compactMap { $0 }.min { $0.percent < $1.percent }
        return QuotaPresentation.color(weakest, matrix: true)
    }
}

/// 并排时使用原生单格内容，但将页码和 AI 标题提升至共同标题行。
private struct QuotaMatrixSingle: View {
    let page: QuotaPage
    let span: Int
    let unit: CGFloat
    let regular: Bool
    var paired = false
    var reserveCredits = false

    @Environment(\.l10n) private var l10n
    private var zh: Bool { l10n.lang == .zhHans }
    private var presentation: QuotaPresentation { .init(page: page, zh: zh) }
    private var white: Color { MatrixPalette.clockWhite }
    private var label: Color { MatrixPalette.axis }
    private var loneCountdown: QuotaCountdown? {
        guard span > 1 else { return nil }
        return presentation.resetCountdown
    }

    var body: some View {
        GeometryReader { geometry in
            let layout = QuotaMatrixLayout(size: geometry.size, unit: unit, regular: regular, inset: !paired, tagHeader: paired,
                                           hasSubtitle: presentation.isEstimate || (!presentation.subtitle.isEmpty && !page.loading && !page.failed),
                                           hasCredits: reserveCredits || page.reading?.codexCredits != nil)
            VStack(alignment: .leading, spacing: layout.gap) {
                if paired { localHeader(layout) }
                else { header(layout) }
                Group {
                    if let reading = page.reading, reading.money != nil || reading.primaryWindow != nil {
                        readingBody(reading, layout: layout)
                    } else {
                        state(layout)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .padding(.horizontal, layout.padding)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .center)
        }
        .foregroundStyle(white)
        .lineLimit(1)
        .minimumScaleFactor(0.77)
        .accessibilityElement(children: .combine)
    }

    private func localHeader(_ layout: QuotaMatrixLayout) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            let caption = presentation.estimateCaption ?? presentation.subtitle
            Text(caption.isEmpty ? " " : caption).help(presentation.captionHelp)
            Spacer(minLength: 1)
            if !presentation.isEstimate {
                if page.loading {
                    Text(zh ? "刷新中" : "Refreshing")
                } else if page.failed && page.reading != nil {
                    Text(page.retryAt == nil ? (zh ? "旧数据" : "Stale") : (zh ? "旧数据 · 自动重试" : "Stale · auto retry"))
                        .help(updated(page.reading?.fetchedAt))
                }
            }
        }
        .font(SkinText.zh(layout.captionSize, .medium))
        .foregroundStyle(label)
        .frame(height: layout.captionSize * 1.2, alignment: .bottomLeading)
        .lineLimit(1)
        .minimumScaleFactor(0.70)
    }

    private func header(_ layout: QuotaMatrixLayout) -> some View {
        let windows = page.reading.map(periods) ?? []
        let weakest = windows.min { $0.window.percent < $1.window.percent }?.window
        let neutral = page.reading == nil || page.failed
        return VStack(alignment: .leading, spacing: layout.headerGap) {
            if loneCountdown != nil {
                HStack(spacing: layout.gap * 2) {
                    Rectangle().fill(neutral ? label : QuotaPresentation.color(weakest, matrix: true)).frame(height: 2)
                    Rectangle().fill(label).frame(height: 2)
                }
            } else {
                Rectangle().fill(neutral ? label : QuotaPresentation.color(weakest, matrix: true)).frame(height: 2)
            }
            let wrap = layout.wrapSubtitle
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(zh ? "AI 额度" : "AI QUOTA")
                    .font(SkinText.zh(layout.headerSize, .bold))
                    .layoutPriority(1)
                if let caption = presentation.estimateCaption {
                    if !wrap {
                        Text(caption).foregroundStyle(label).minimumScaleFactor(0.65).help(presentation.captionHelp)
                    }
                } else if page.loading && page.reading != nil {
                    Text(zh ? "刷新中" : "Refreshing").foregroundStyle(label)
                } else if page.failed && page.reading != nil {
                    Text(page.retryAt == nil ? (zh ? "旧数据" : "Stale") : (zh ? "旧数据 · 自动重试" : "Stale · auto retry"))
                        .foregroundStyle(label)
                        .help(updated(page.reading?.fetchedAt))
                } else if !wrap && !presentation.subtitle.isEmpty {
                    Text(presentation.subtitle).foregroundStyle(label).minimumScaleFactor(0.54).help(presentation.subtitle)
                }
                Spacer(minLength: 2)
                if page.source != nil && page.count > 1 {
                    Text("\(page.index + 1)/\(page.count)")
                        .font(SkinText.caption(layout.captionSize))
                        .foregroundStyle(label)
                        .fixedSize()
                }
            }
            .font(SkinText.zh(layout.captionSize, .medium))
            if wrap {
                Text(presentation.estimateCaption ?? presentation.subtitle)
                    .font(SkinText.zh(layout.captionSize, .medium)).foregroundStyle(label)
                    .help(presentation.captionHelp)
            }
        }
    }

    @ViewBuilder private func readingBody(_ reading: QuotaReading, layout: QuotaMatrixLayout) -> some View {
        let all = periods(reading)
        if layout.compact {
            if let countdown = loneCountdown {
                if layout.width >= 260 {
                    HStack(alignment: .top, spacing: layout.gap * 2) {
                        compact(reading, rows: all, layout: layout)
                        compactCountdown(countdown, layout: layout)
                    }
                } else {
                    VStack(alignment: .leading, spacing: layout.gap) {
                        compact(reading, rows: all, layout: layout)
                        foot(countdown.title + " " + countdown.text + " · " + countdown.absolute, layout: layout)
                    }
                }
            } else {
                compact(reading, rows: all, layout: layout)
            }
        } else if page.preferences.stackedPeriods, span == 1, all.count > 1 {
            stacked(reading, rows: all, layout: layout)
        } else if let money = reading.money {
            if let countdown = loneCountdown {
                if layout.width >= 260 {
                    HStack(alignment: .top, spacing: layout.gap * 2) {
                        moneyColumn(reading, money: money, layout: layout)
                        countdownColumn(countdown, period: nil, layout: layout)
                    }
                } else {
                    VStack(alignment: .leading, spacing: layout.gap) {
                        compact(reading, rows: all, layout: layout)
                        compactCountdown(countdown, layout: layout)
                    }
                }
            } else if span > 1, layout.width >= 330, !page.preferences.hideMoney,
               let paid = money.paid, let granted = money.granted {
                HStack(spacing: layout.gap * 2) {
                    moneyColumn(reading, money: money, layout: layout)
                    moneyParts(reading, paid: paid, granted: granted, currency: money.currency, layout: layout)
                }
            } else {
                moneyColumn(reading, money: money, layout: layout)
                    .frame(maxWidth: span > 1 ? 320 : .infinity)
                    .frame(maxWidth: .infinity, alignment: span > 1 ? .center : .leading)
            }
        } else if let primary = primaryPeriod(reading, rows: all) {
            if let countdown = loneCountdown {
                if layout.width >= 260 {
                    HStack(alignment: .top, spacing: layout.gap * 2) {
                        percentageColumn(reading, main: primary, extras: [], heading: reading.source.title,
                                         allowDetails: true, layout: layout)
                        countdownColumn(countdown, period: primary, layout: layout)
                    }
                } else {
                    VStack(alignment: .leading, spacing: layout.gap) {
                        compact(reading, rows: all, layout: layout)
                        compactCountdown(countdown, layout: layout)
                    }
                }
            } else if span > 1, layout.width >= 330, let session = all.first(where: { $0.id == "session" }),
               primary.id != "session" {
                HStack(alignment: .top, spacing: layout.gap * 2) {
                    percentageColumn(reading, main: session, extras: [], heading: reading.source.title,
                                     allowDetails: false, layout: layout)
                    percentageColumn(reading, main: primary,
                                     extras: visibleExtras(reading, main: primary, rows: all).filter { $0.id != "session" },
                                     heading: groupHeading(primary), allowDetails: true, layout: layout)
                }
            } else {
                percentageColumn(reading, main: primary, extras: visibleExtras(reading, main: primary, rows: all),
                                 heading: reading.source.title, allowDetails: true, layout: layout)
                    .frame(maxWidth: span > 1 ? 320 : .infinity)
                    .frame(maxWidth: .infinity, alignment: span > 1 ? .center : .leading)
            }
        }
    }

    private func countdownColumn(_ countdown: QuotaCountdown, period: QuotaMatrixPeriod?,
                                 layout: QuotaMatrixLayout) -> some View {
        VStack(alignment: .leading, spacing: layout.gap) {
            VStack(alignment: .leading, spacing: 5) {
                name(countdown.title, layout: layout)
                rowLabel(period.map { $0.shortName + (zh ? "剩余时间" : " time left") }
                         ?? (zh ? "预算剩余时间" : "Budget time left"), countdown.weekday, layout: layout)
                QuotaMatrixGlyph(kind: "hourglass")
                    .fill(white.opacity(0.91))
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(height: layout.stageHeight, alignment: .topLeading)
            QuotaCountdownDigits(countdown: countdown, matrix: true, size: layout.numberSize)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: layout.readoutHeight, alignment: .bottomLeading)
            foot(countdown.absolute, layout: layout)
                .frame(height: layout.footerHeight, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func compactCountdown(_ countdown: QuotaCountdown, layout: QuotaMatrixLayout) -> some View {
        VStack(alignment: .leading, spacing: layout.gap) {
            name(countdown.title, layout: layout)
            QuotaMatrixGlyph(kind: "hourglass").fill(white.opacity(0.91))
                .frame(width: 42, height: 42)
                .frame(maxWidth: .infinity)
            QuotaCountdownDigits(countdown: countdown, matrix: true, size: min(30, layout.numberSize))
            foot(countdown.absolute, layout: layout)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func name(_ text: String, layout: QuotaMatrixLayout) -> some View {
        Text(text)
            .font(SkinText.zh(layout.nameSize, .bold))
            .tracking(-0.45)
            .frame(maxWidth: .infinity, alignment: .leading)
            .minimumScaleFactor(0.70)
            .help(text)
    }

    private func percentageColumn(_ reading: QuotaReading, main: QuotaMatrixPeriod, extras: [QuotaMatrixPeriod],
                                  heading: String, allowDetails: Bool, layout: QuotaMatrixLayout) -> some View {
        VStack(alignment: .leading, spacing: layout.gap) {
            VStack(alignment: .leading, spacing: 5) {
                name(heading, layout: layout)
                ForEach(extras) { row in
                    strip(row, layout: layout)
                }
                rowLabel(main.name, mainNotes(reading, main: main), layout: layout)
                QuotaMatrixBlocks(percent: main.window.percent, color: color(main.window), rows: extras.count > 1 ? 1 : 5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .frame(minHeight: extras.count > 1 ? 11 : 24)
            }
            .frame(height: layout.stageHeight, alignment: .topLeading)
            percentageValue(main.window, size: layout.numberSize)
                .frame(height: layout.readoutHeight, alignment: .bottomLeading)
            VStack(alignment: .leading, spacing: 3) {
                columnFooter(reading, main: main, allowDetails: allowDetails, layout: layout)
                if allowDetails {
                    QuotaCreditsLine(presentation: presentation, matrix: true, size: layout.captionSize,
                                     showsUpdate: loneCountdown == nil)
                }
            }
            .frame(height: layout.footerHeight, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func strip(_ row: QuotaMatrixPeriod, layout: QuotaMatrixLayout) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            let title = Text(row.shortName).font(SkinText.zh(layout.captionSize, .medium))
            let percent = Text(presentation.percent(row.window) + "%")
                .font(SkinText.zh(layout.captionSize + 2, .bold))
                .foregroundStyle(color(row.window))
            let time = Text(presentation.reset(row.window, brief: true))
                .font(SkinText.zh(layout.captionSize, .medium))
                .foregroundStyle(label)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    title
                    percent
                    Spacer(minLength: 1)
                    time
                }
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        title
                        Spacer(minLength: 1)
                        percent.fixedSize()
                    }
                    time
                }
            }
            QuotaMatrixBlocks(percent: row.window.percent, color: color(row.window), rows: 1)
                .frame(height: 12)
        }
    }

    private func rowLabel(_ title: String, _ detail: String, layout: QuotaMatrixLayout) -> some View {
        let name = Text(title).font(SkinText.zh(layout.captionSize, .semibold))
        let note = Text(detail).font(SkinText.zh(layout.captionSize, .medium)).monospacedDigit().foregroundStyle(label)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                name
                Spacer(minLength: 1)
                if !detail.isEmpty { note }
            }
            VStack(alignment: .leading, spacing: 1) {
                name
                if !detail.isEmpty { note.lineLimit(2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: layout.captionSize * 1.2)
    }

    private func percentageValue(_ window: QuotaWindow, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(presentation.percent(window)).font(SkinText.matrixNumber(size)).monospacedDigit()
                .tracking(-size * 0.02).glow(color(window), radius: size * 0.10)
            Text("%").font(SkinText.caption(max(13, size * 0.23))).foregroundStyle(label)
        }
        .foregroundStyle(color(window))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func columnFooter(_ reading: QuotaReading, main: QuotaMatrixPeriod,
                                          allowDetails: Bool, layout: QuotaMatrixLayout) -> some View {
        if allowDetails, let amounts = reading.planAmounts {
            foot(presentation.plan(amounts), layout: layout)
        } else if loneCountdown != nil {
            foot(updated(reading.fetchedAt), layout: layout)
        } else if allowDetails, main.id == "monthTotal", reading.sharedMonthlyReset, let code = reading.monthCode {
            let codeLabel = Text(zh ? "月度代码 " : "Monthly code ")
                + Text(presentation.percent(code) + "%").foregroundColor(color(code)).fontWeight(.semibold)
            let reset = Text(presentation.reset(main.window))
            ViewThatFits(in: .horizontal) {
                (codeLabel + Text(" · ") + reset).fixedSize()
                VStack(alignment: .leading, spacing: 1) {
                    codeLabel
                    reset
                }
            }
            .font(SkinText.zh(layout.captionSize, .medium))
            .foregroundStyle(label)
            .fixedSize(horizontal: false, vertical: true)
        } else {
            foot(main.id == "cycle" ? presentation.footer(reading) : presentation.reset(main.window), layout: layout)
        }
    }

    private func mainNotes(_ reading: QuotaReading, main: QuotaMatrixPeriod) -> String {
        if main.id == "cycle" || main.id == "daily", reading.remaining != nil {
            return presentation.counts(reading)
        }
        if reading.planAmounts != nil { return loneCountdown == nil ? presentation.footer(reading) : updated(reading.fetchedAt) }
        return ""
    }

    private func moneyColumn(_ reading: QuotaReading, money: QuotaMoney, layout: QuotaMatrixLayout) -> some View {
        VStack(alignment: .leading, spacing: layout.gap) {
            VStack(alignment: .leading, spacing: 5) {
                name(reading.source.title, layout: layout)
                QuotaMatrixGlyph(kind: page.preferences.hideMoney ? "hide" : (reading.source == .openrouterBudget ? "key" : "money"))
                    .fill(white.opacity(0.9))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 10)
                rowLabel(presentation.title(reading), page.preferences.hideMoney ? "" : money.currency, layout: layout)
            }
            .frame(height: layout.stageHeight, alignment: .topLeading)
            moneyValue(money, size: min(layout.numberSize, unit * 2.54))
                .frame(height: layout.readoutHeight, alignment: .bottomLeading)
            foot(loneCountdown == nil ? presentation.footer(reading) : updated(reading.fetchedAt), layout: layout)
                .frame(height: layout.footerHeight, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func moneyValue(_ money: QuotaMoney, size: CGFloat) -> some View {
        Text(page.preferences.hideMoney ? "••••" : currency(money.currency) + presentation.amount(money.total))
            .font(SkinText.matrixNumber(size))
            .monospacedDigit()
            .tracking(page.preferences.hideMoney ? 4 : -size * 0.02)
            .foregroundStyle(white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .minimumScaleFactor(0.55)
    }

    private func moneyParts(_ reading: QuotaReading, paid: Decimal, granted: Decimal, currency unit: String,
                            layout: QuotaMatrixLayout) -> some View {
        let vouchers = reading.source == .moonshot || reading.source == .moonshotGlobal
        return VStack(alignment: .leading, spacing: layout.gap * 2.5) {
            moneyPart(vouchers ? (zh ? "现金余额" : "Cash") : (zh ? "充值余额" : "Paid balance"),
                      paid, currency: unit, glyph: "card", layout: layout)
            moneyPart(vouchers ? (zh ? "代金券" : "Vouchers") : (zh ? "赠送余额" : "Granted balance"),
                      granted, currency: unit, glyph: "gift", layout: layout)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func moneyPart(_ title: String, _ value: Decimal, currency unit: String, glyph: String,
                           layout: QuotaMatrixLayout) -> some View {
        HStack(spacing: 12) {
            QuotaMatrixGlyph(kind: glyph).fill(label).frame(width: 42, height: 35)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(SkinText.zh(layout.captionSize, .medium)).foregroundStyle(label)
                Text(currency(unit) + presentation.amount(value))
                    .font(SkinText.matrixNumber(min(25, layout.numberSize * 0.55)))
                    .monospacedDigit()
            }
        }
    }

    private func stacked(_ reading: QuotaReading, rows: [QuotaMatrixPeriod], layout: QuotaMatrixLayout) -> some View {
        let creditsHeight = presentation.credits == nil ? 0 : layout.captionSize * 1.4 + 6
        let height = max(30, (layout.contentHeight - creditsHeight - layout.nameSize * 1.25 - 8) / CGFloat(max(rows.count, 1)))
        return VStack(alignment: .leading, spacing: 6) {
            name(reading.source.title, layout: layout)
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(row.name).font(SkinText.zh(layout.captionSize, .medium))
                        Spacer(minLength: 1)
                        Text(presentation.percent(row.window) + "%")
                            .font(SkinText.matrixNumber(min(25, height * 0.34)))
                            .foregroundStyle(color(row.window)).fixedSize()
                    }
                    if height >= 46 {
                        QuotaMatrixBlocks(percent: row.window.percent, color: color(row.window), rows: height >= 67 ? 2 : 1)
                            .frame(height: max(8, min(29, height - 41)))
                    }
                    Text(row.id == "cycle" ? presentation.footer(reading) : presentation.reset(row.window))
                        .font(SkinText.zh(layout.captionSize, .medium)).foregroundStyle(label)
                }
                .frame(maxWidth: .infinity, minHeight: height - 6, alignment: .leading)
            }
            if let amounts = reading.planAmounts { foot(presentation.plan(amounts), layout: layout) }
            QuotaCreditsLine(presentation: presentation, matrix: true, size: layout.captionSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// 小格先保留每个周期的名称、读数与重置时间，避免继续缩小矩阵而挤掉文字。
    private func compact(_ reading: QuotaReading, rows: [QuotaMatrixPeriod], layout: QuotaMatrixLayout) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            name(reading.source.title, layout: layout)
            if let money = reading.money {
                Text(presentation.title(reading)).font(SkinText.zh(layout.captionSize, .medium)).foregroundStyle(label)
                moneyValue(money, size: min(30, layout.numberSize))
                if !page.preferences.hideMoney, let paid = money.paid, let granted = money.granted {
                    let vouchers = reading.source == .moonshot || reading.source == .moonshotGlobal
                    Text((vouchers ? (zh ? "现金 / 代金券 " : "Cash / vouchers ") : (zh ? "充值 / 赠送 " : "Paid / granted ")) + currency(money.currency)
                         + presentation.amount(paid) + " / " + presentation.amount(granted))
                        .font(SkinText.zh(layout.captionSize, .medium)).foregroundStyle(label)
                        .lineLimit(2)
                }
                foot(loneCountdown == nil ? presentation.footer(reading) : updated(reading.fetchedAt), layout: layout)
            } else {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(row.shortName).font(SkinText.zh(layout.captionSize, .medium))
                            Spacer(minLength: 1)
                            Text(presentation.percent(row.window) + "%")
                                .font(SkinText.matrixNumber(max(18, min(24, layout.numberSize))))
                                .foregroundStyle(color(row.window)).fixedSize()
                        }
                        Text(row.id == "cycle" ? presentation.footer(reading) : presentation.reset(row.window, brief: true))
                            .font(SkinText.zh(layout.captionSize, .medium)).foregroundStyle(label)
                    }
                }
                if let amounts = reading.planAmounts { foot(presentation.plan(amounts), layout: layout) }
                if reading.remaining != nil {
                    let counts = presentation.counts(reading)
                    Text(zh ? "剩余 " + counts : counts + " left")
                        .font(SkinText.zh(layout.captionSize, .medium)).foregroundStyle(label)
                        .lineLimit(2)
                }
                QuotaCreditsLine(presentation: presentation, matrix: true, size: layout.captionSize)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder private func state(_ layout: QuotaMatrixLayout) -> some View {
        if layout.compact {
            VStack(alignment: .leading, spacing: layout.gap) {
                if let source = page.source { name(source.title, layout: layout) }
                HStack(spacing: 8) {
                    QuotaMatrixGlyph(kind: stateGlyph).fill(label).frame(width: 38, height: 30)
                    Text(presentation.placeholder.title).font(SkinText.zh(16, .semibold)).lineLimit(3)
                }
                if page.issue == .signIn {
                    QuotaLoginRetry(page: page, zh: zh, compact: true)
                } else {
                    Text(presentation.placeholder.detail ?? " ")
                        .font(SkinText.zh(layout.captionSize, .medium)).foregroundStyle(label).lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: layout.gap) {
                VStack(alignment: .leading, spacing: 5) {
                    if let source = page.source { name(source.title, layout: layout) }
                    QuotaMatrixGlyph(kind: stateGlyph).fill(label)
                        .frame(width: min(122, layout.width), height: min(76, layout.stageHeight * 0.6))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: layout.stageHeight, alignment: .topLeading)
                Text(presentation.placeholder.title)
                    .font(SkinText.zh(min(23, layout.nameSize), .bold))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: layout.readoutHeight, alignment: .bottomLeading)
                Group {
                    if page.issue == .signIn {
                        QuotaLoginRetry(page: page, zh: zh)
                    } else {
                        Text(presentation.placeholder.detail ?? " ")
                            .font(SkinText.zh(layout.captionSize, .medium)).foregroundStyle(label)
                            .lineLimit(2)
                    }
                }
                .frame(height: layout.footerHeight, alignment: .topLeading)
            }
        }
    }

    private var stateGlyph: String {
        if page.source == nil { return "empty" }
        if page.loading { return "loading" }
        if page.retryAt != nil { return "retry" }
        switch page.issue {
        case .signIn, .loginFailed: return "login"
        case .missingKey, .invalidKey, .keychain: return "key"
        case .unconfigured, .missingCLI, .invalidCLI, .cliConfig: return "connect"
        case .timeout: return "timeout"
        case .rateLimited: return "limit"
        case .waitingForClaude: return "waiting"
        default: return "unavailable"
        }
    }

    private func foot(_ text: String, layout: QuotaMatrixLayout) -> some View {
        Text(text).font(SkinText.zh(layout.captionSize, .medium)).foregroundStyle(label)
            .monospacedDigit().lineLimit(2).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func color(_ window: QuotaWindow) -> Color { QuotaPresentation.color(window, matrix: true) }
    private func currency(_ code: String) -> String { code == "USD" ? "$" : code == "CNY" ? "¥" : code + " " }
    private func updated(_ date: Date?) -> String {
        guard let date else { return "" }
        return (zh ? "上次更新于 " : "Last updated at ") + presentation.time(date)
    }

    private func groupHeading(_ period: QuotaMatrixPeriod) -> String {
        switch period.id {
        case "week": return zh ? "本周" : "This week"
        case "monthTotal", "monthCode": return zh ? "本月" : "Monthly"
        case "daily": return zh ? "今日" : "Today"
        default: return zh ? "本期" : "Current period"
        }
    }

    private func periods(_ reading: QuotaReading) -> [QuotaMatrixPeriod] {
        let values: [(String, QuotaWindow?)] = [
            ("session", reading.session), ("week", reading.week), ("monthTotal", reading.monthTotal),
            ("monthCode", reading.monthCode), ("cycle", reading.cycle), ("daily", reading.daily)
        ]
        return values.compactMap { key, value in
            guard let value else { return nil }
            var isolated = QuotaReading(source: reading.source, fetchedAt: reading.fetchedAt)
            switch key {
            case "session": isolated.session = value
            case "week": isolated.week = value
            case "monthTotal": isolated.monthTotal = value
            case "monthCode": isolated.monthCode = value
            case "cycle":
                isolated.cycle = value
                isolated.planAmounts = reading.planAmounts
                isolated.remaining = reading.remaining
            default: isolated.daily = value
            }
            let short: String
            switch key {
            case "session": short = zh ? "5 小时" : "5h"
            case "week": short = zh ? "本周" : "Weekly"
            case "monthTotal": short = zh ? "月度总额" : "Monthly total"
            case "monthCode": short = zh ? "月度代码" : "Monthly code"
            case "daily": short = zh ? "今日" : "Daily"
            default: short = zh ? "本期" : "Period"
            }
            return QuotaMatrixPeriod(id: key, name: presentation.title(isolated), shortName: short, window: value)
        }
    }

    private func primaryPeriod(_ reading: QuotaReading, rows: [QuotaMatrixPeriod]) -> QuotaMatrixPeriod? {
        ["monthTotal", "monthCode", "cycle", "week", "daily", "session"].lazy.compactMap { key in
            rows.first { $0.id == key }
        }.first
    }

    private func visibleExtras(_ reading: QuotaReading, main: QuotaMatrixPeriod,
                               rows: [QuotaMatrixPeriod]) -> [QuotaMatrixPeriod] {
        rows.filter {
            $0.id != main.id && !(main.id == "monthTotal" && $0.id == "monthCode" && reading.sharedMonthlyReset)
        }
    }
}

private struct QuotaMatrixPeriod: Identifiable {
    let id: String
    let name: String
    let shortName: String
    let window: QuotaWindow
}

private struct QuotaMatrixLayout {
    let width: CGFloat
    let padding: CGFloat
    let gap: CGFloat
    let headerGap: CGFloat
    let headerSize: CGFloat
    let captionSize: CGFloat
    let nameSize: CGFloat
    let numberSize: CGFloat
    let readoutHeight: CGFloat
    let footerHeight: CGFloat
    let stageHeight: CGFloat
    let contentHeight: CGFloat
    let compact: Bool
    let wrapSubtitle: Bool

    init(size: CGSize, unit: CGFloat, regular: Bool, inset: Bool = true, tagHeader: Bool = false,
         hasSubtitle: Bool = false, hasCredits: Bool = false) {
        padding = inset ? min(unit * (regular ? 1.05 : 1.1), max(6, size.width * 0.09)) : 0
        width = max(1, size.width - 2 * padding)
        gap = max(3, min(unit * (regular ? 0.42 : 0.52), size.height * 0.028))
        headerGap = min(unit * 0.48, 9)
        headerSize = width < 177 ? 13 : min(19, width * 0.10)
        captionSize = size.height < 225 || width < 177 ? 12 : 14
        nameSize = max(18, min(30, width * 0.14))
        numberSize = max(24, min(unit * (regular ? 2.65 : 3.45), size.height * 0.21))
        readoutHeight = numberSize * 1.12
        footerHeight = ceil(captionSize * 2.6) + (hasCredits ? 6 : 0)
        wrapSubtitle = !tagHeader && hasSubtitle && width < 180
        let headerHeight = tagHeader ? captionSize * 1.2 : 2 + headerGap + headerSize * 1.2
            + (wrapSubtitle ? headerGap + ceil(captionSize * 1.3) : 0)
        contentHeight = max(1, size.height - headerHeight - gap)
        stageHeight = max(20, contentHeight - readoutHeight - footerHeight - 2 * gap)
        compact = width < 125 || size.height < 225
    }
}

/// 额度 LED 格一次合并成路径；最后一格按真实比例部分点亮，静态暗底与亮格分别绘制。
private struct QuotaMatrixGrid: Shape {
    let rows: Int
    let percent: Double
    var cap = false

    func path(in rect: CGRect) -> Path {
        guard rect.width > 0, rect.height > 0, rows > 0, percent.isFinite else { return Path() }
        let columns = 20
        let gapX = min(2.6, rect.width / 80)
        let gapY = rows > 1 ? min(3, rect.height / CGFloat(rows * 5)) : 0
        let width = max(0, (rect.width - CGFloat(columns - 1) * gapX) / CGFloat(columns))
        let height = max(0, (rect.height - CGFloat(rows - 1) * gapY) / CGFloat(rows))
        let lit = Double(rows * columns) * max(0, min(100, percent)) / 100
        var path = Path()
        for index in 0..<Int(lit.rounded(.up)) {
            let fraction = min(1, lit - Double(index))
            path.addRect(CGRect(
                x: rect.minX + CGFloat(index % columns) * (width + gapX),
                y: rect.minY + CGFloat(index / columns) * (height + gapY),
                width: width * fraction,
                height: cap ? min(height * 0.22, 1.7) : height
            ))
        }
        return path
    }
}

private struct QuotaMatrixBlocks: View {
    let percent: Double
    let color: Color
    var rows = 5

    var body: some View {
        ZStack {
            QuotaMatrixGrid(rows: rows, percent: 100).fill(MatrixPalette.unlitMem)
            QuotaMatrixGrid(rows: rows, percent: percent).fill(color)
            QuotaMatrixGrid(rows: rows, percent: percent, cap: true).fill(.white.opacity(0.19))
        }
        .accessibilityHidden(true)
    }
}

/// 不带可推算分母的余额和状态只画像素图标，不以空格或满格暗示未知的百分比。
private struct QuotaMatrixGlyph: Shape {
    let kind: String

    private var bits: [String] {
        switch kind {
        case "hourglass":
            return ["11111111111", "01000000010", "01011111010", "00101110100", "00010101000",
                    "00001010000", "00010101000", "00100000100", "01000100010", "01011111010", "11111111111"]
        case "card":
            return ["1111111111111", "1000000000001", "1111111111111", "1111111111111",
                    "1000000000001", "1011100000001", "1000000000001", "1111111111111"]
        case "gift":
            return ["0011100011100", "0010010100100", "0001111111000", "1111111111111",
                    "1000001000001", "1111111111111", "0100001000010", "0100001000010",
                    "0100001000010", "0111111111110"]
        case "hide":
            return ["0000111110000", "0001100011000", "0011000001100", "0011000001100",
                    "0111111111110", "0111110111110", "0111100011110", "0111110111110",
                    "0111110111110", "0111111111110"]
        case "loading", "refresh":
            return ["000000000000000", "000000000000000", "000000000000000",
                    "011100111001110", "011100111001110", "011100111001110",
                    "000000000000000", "000000000000000", "000000000000000"]
        case "retry", "timeout", "limit":
            return ["0000111111000", "0001100001100", "1011000000110", "1111000000010",
                    "1111000000000", "0000000001111", "0100000001111", "0110000001101",
                    "0011000011000", "0001111110000"]
        case "login", "connect", "key":
            return ["001111000000000", "011001100000000", "110000110000000",
                    "110000111111111", "110000111111111", "011001100011011", "001111000011011"]
        case "waiting", "missing", "empty", "unavailable":
            return ["0000000000000", "0000000000000", "0000000000000", "0011111111100",
                    "0011111111100", "0000000000000", "0000000000000", "0000000000000"]
        default:
            return ["000000001111000", "000011111001000", "011110000001000", "111111111111110",
                    "110000000000010", "110000000111111", "110000000100001", "110000000101101",
                    "110000000100001", "110000000111111", "110000000000010", "111111111111110"]
        }
    }

    func path(in rect: CGRect) -> Path {
        let rows = bits
        let columns = rows.map(\.count).max() ?? 1
        let pitch = min(rect.width / CGFloat(columns), rect.height / CGFloat(rows.count))
        let origin = CGPoint(x: rect.midX - pitch * CGFloat(columns) / 2,
                             y: rect.midY - pitch * CGFloat(rows.count) / 2)
        var path = Path()
        for (row, line) in rows.enumerated() {
            for (column, bit) in line.enumerated() where bit == "1" {
                path.addRect(CGRect(x: origin.x + CGFloat(column) * pitch,
                                    y: origin.y + CGFloat(row) * pitch,
                                    width: pitch * 0.8, height: pitch * 0.8))
            }
        }
        return path
    }
}
