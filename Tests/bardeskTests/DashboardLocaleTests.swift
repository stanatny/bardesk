import Foundation
import Testing
@testable import bardesk

@Suite("双语组件显示")
struct DashboardLocaleTests {
    @Test("同一分钟切换语言后，日期与星期不会沿用原语言缓存")
    func dateLanguage() throws {
        let day = try #require(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12)))
        let zh = CachedDateFormatters.entry(for: day, lang: .zhHans)
        let en = CachedDateFormatters.entry(for: day, lang: .en)
        #expect(zh.weekday == "星期五")
        #expect(en.weekday == "Fri")
        #expect(en.yearMonthDay == "Dec 25, 2026")
        #expect(en.hour == zh.hour && en.minute == zh.minute)
        #expect(CachedDateFormatters.entry(for: day, lang: .zhHans).yearMonthDay == zh.yearMonthDay)
    }

    @Test("窄格热压力采用短标签，完整标签用于宽格")
    func thermalLabel() {
        let en = L10nTable(lang: .en)
        let zh = L10nTable(lang: .zhHans)
        for state in [ThermalPressure.nominal, .fair, .serious, .critical] {
            #expect(state.label(en, compact: true).count <= 8)
            #expect(state.label(en).contains("pressure"))
            #expect(state.label(zh, compact: true).count == 2)
        }
        #expect(ThermalPressure.unknown.label(en, compact: true) == en.t(.unavailable))
    }

    @Test("圆盘只显示整数，计量单位与周期仍在标题中")
    func quotaCounts() {
        for (source, unit) in [(QuotaSource.huggingface, "Seconds"), (.openrouter, "Requests"),
                               (.mimoPlan, "Credits"), (.elevenlabs, "Characters"), (.tavily, "Credits")] {
            var reading = QuotaReading(source: source, fetchedAt: Date(), remaining: 38_000, limit: 100_000)
            if source == .huggingface || source == .openrouter {
                reading.daily = .init(percent: 38)
            } else {
                reading.cycle = .init(percent: 38)
            }
            let page = QuotaPage.make(preferences: .init(sources: [source]), index: 0, readings: [source: reading])
            let en = QuotaPresentation(page: page, zh: false)
            let zh = QuotaPresentation(page: page, zh: true)
            #expect(en.counts(reading, includeUnit: false) == "38,000 / 100,000")
            #expect(en.counts(reading).hasSuffix(unit.lowercased()))
            #expect(en.title(reading).contains(unit))
            #expect(zh.title(reading).contains(source.countUnit(true)))
        }
    }

    @Test("极窄竖屏和放大后图表高度不足时改为短行，普通长条屏仍使用图表")
    func shortRows() {
        for matrix in [true, false] {
            #expect(DashboardCellSizing.needsShortRow(height: 86, unit: 5.4, regular: true, matrix: matrix,
                                                     readoutHeight: 16, captionSize: 14))
            #expect(DashboardCellSizing.needsShortRow(height: 192, unit: 14.4, regular: true, matrix: matrix,
                                                     readoutHeight: 52, captionSize: 14))
            #expect(!DashboardCellSizing.needsShortRow(height: 227, unit: 8, regular: false, matrix: matrix,
                                                      readoutHeight: 31, captionSize: 14))
        }
    }
}
