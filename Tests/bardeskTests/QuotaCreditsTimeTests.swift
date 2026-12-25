import Foundation
import Testing
@testable import bardesk

@Suite("Codex 积分读取时间")
struct QuotaCreditsTimeTests {
    @Test("周额度为零时仍显示上次读取时间，失败或刷新中不推进时间")
    func lastSuccessfulRead() throws {
        let calendar = Calendar.autoupdatingCurrent
        let fetched = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 9, minute: 5)))
        let now = fetched.addingTimeInterval(15 * 60)
        let preferences = QuotaPreferences(sources: [.codex])
        var reading = QuotaReading(source: .codex, fetchedAt: fetched, week: .init(percent: 0), codexCredits: 1234)
        let stale = QuotaPage.make(preferences: preferences, index: 0, readings: [.codex: reading],
                                   issues: [.codex: .network], loading: true, now: now)
        #expect(QuotaPresentation(page: stale, zh: true).lastRead?.label == "09:05 更新")
        #expect(QuotaPresentation(page: stale, zh: false).lastRead?.label == "Updated 09:05")

        reading = QuotaReading(source: .codex, fetchedAt: now, week: .init(percent: 0), codexCredits: 1234)
        let fresh = QuotaPage.make(preferences: preferences, index: 0, readings: [.codex: reading], now: now)
        #expect(QuotaPresentation(page: fresh, zh: true).lastRead?.stamp == "09:20")
    }

    @Test("跨日旧读数标明日期，隐藏金额仍保留时间，未读取时没有时间")
    func previousDay() throws {
        let calendar = Calendar.autoupdatingCurrent
        let fetched = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 23, minute: 59)))
        let now = fetched.addingTimeInterval(300)
        let preferences = QuotaPreferences(sources: [.codex], hideMoney: true)
        let reading = QuotaReading(source: .codex, fetchedAt: fetched, week: .init(percent: 75), codexCredits: 1234)
        let page = QuotaPage.make(preferences: preferences, index: 0, readings: [.codex: reading], now: now)
        let display = QuotaPresentation(page: page, zh: false)
        #expect(display.credits?.value == "••••")
        #expect(display.lastRead?.label == "Updated 12/24 23:59")
        let empty = QuotaPage.make(preferences: preferences, index: 0, readings: [:], now: now)
        #expect(QuotaPresentation(page: empty, zh: true).lastRead == nil)
    }
}
