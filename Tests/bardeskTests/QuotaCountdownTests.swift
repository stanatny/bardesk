import Foundation
import Testing
@testable import bardesk

@Suite("双格落单与倒计时")
struct QuotaCountdownTests {
    private let now = Date(timeIntervalSince1970: 1_798_115_280)

    private func countdown(_ item: QuotaReading, period: QuotaPeriod = .both) -> QuotaCountdown? {
        let prefs = QuotaPreferences(sources: [item.source], periods: [item.source: period], countdown: true)
        let page = QuotaPage.make(preferences: prefs, index: 0, readings: [item.source: item], now: now)
        return QuotaPresentation(page: page, zh: true).resetCountdown
    }

    @Test("只认有效单周期，额度为零仍展示，未触发、未知、过期不补值")
    func eligibility() throws {
        let reset = now.addingTimeInterval(62 * 3600)
        var item = QuotaReading(source: .codex, fetchedAt: now, week: .init(percent: 0, reset: reset))
        let result = try #require(countdown(item))
        #expect(result.text == "2天 14小时")
        #expect(result.absolute.hasSuffix(" 重置"))
        item.session = .init(percent: 72, reset: now.addingTimeInterval(60))
        #expect(countdown(item) == nil)
        #expect(countdown(item, period: .session)?.text == "1分钟")
        #expect(countdown(item, period: .week) == result)
        item.session = nil
        item.week?.inactive = true
        #expect(countdown(item) == nil)
        item.week?.inactive = false
        for date in [nil, now, now.addingTimeInterval(-1)] {
            item.week?.reset = date
            #expect(countdown(item) == nil)
        }
    }

    @Test("截止与重置措辞分开，金额明细不会被计时挤掉")
    func types() {
        let end = now.addingTimeInterval(4220)
        let plan = QuotaReading(source: .mimoPlan, fetchedAt: now, cycle: .init(percent: 35, reset: end))
        #expect(countdown(plan)?.title == "距离结束")
        #expect(countdown(plan)?.absolute.hasSuffix(" 结束") == true)
        var money = QuotaReading(source: .openrouterBudget, fetchedAt: now, money: .init(currency: "USD", total: 1, reset: end))
        #expect(countdown(money)?.text == "1小时 11分")
        money.money?.paid = 1
        money.money?.granted = 0
        #expect(countdown(money) == nil)
    }

    @Test("时钟显示当地重置时间，时长向上取到分钟，短于一小时仅显示分钟")
    func resetClock() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 8 * 3600))
        let detail = try #require(QuotaCountdown(date: now.addingTimeInterval(62 * 3600), now: now,
                                                 zh: false, periodEnd: false, calendar: calendar))
        #expect(detail.absolute == "Reset 12/27 10:28")
        #expect(detail.weekday == "Sun")
        #expect(detail.handMinutes == 628)
        #expect(detail.text == "2d 14h")
        for (seconds, label) in [(1, "1m"), (60, "1m"), (61, "2m"), (3600, "1h 0m"), (86400, "1d 0h")] {
            let value = QuotaCountdown(date: now.addingTimeInterval(Double(seconds)), now: now, zh: false, periodEnd: false)
            #expect(value?.text == label)
        }
    }

    @Test("预览按同一规则配对，模拟失败只影响指定来源，奇数末页不复用第一页")
    func preview() throws {
        var env = ["BARDESK_PREVIEW_DATA": "1", "BARDESK_DEFAULTS_SUITE": "isolated",
                   "BARDESK_QUOTA_SOURCES": "traeX,codex,kimi", "BARDESK_QUOTA_PREVIEW": "codex",
                   "BARDESK_QUOTA_STATE": "retry"]
        let context = try #require(QuotaPreview.context(environment: env))
        let pair = try #require(QuotaPreview.spread(context: context, span: 2))
        #expect(pair.first.source == .traeX && pair.first.reading?.planAmounts != nil)
        #expect(pair.first.count == 2 && pair.first.index == 0)
        #expect(pair.second?.source == .codex && pair.second?.retryAt != nil)
        #expect(pair.first.retryAt == nil && pair.second?.reading == nil)
        #expect(QuotaPreview.spread(context: context, span: 1)?.first.count == 3)
        env["BARDESK_QUOTA_PREVIEW"] = "kimi"
        env["BARDESK_QUOTA_STATE"] = "ready"
        let finalContext = try #require(QuotaPreview.context(environment: env))
        let last = try #require(QuotaPreview.spread(context: finalContext, span: 2))
        #expect(last.first.source == .kimi && last.first.index == 1)
        #expect(last.first.reading?.separatePeriods != nil && last.second == nil)
    }
}
