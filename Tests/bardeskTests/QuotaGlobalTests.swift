import Foundation
import Testing
@testable import bardesk

@Suite("Vercel、Tavily 和 ElevenLabs 额度")
struct QuotaGlobalTests {
    private let now = Date(timeIntervalSince1970: 1_767_311_999)

    private func read(_ source: QuotaSource, _ json: String) throws -> QuotaReading {
        try QuotaAPI.decode(Data(json.utf8), source: source, now: now)
    }

    @Test("AI Gateway 只取团队余额，不扣累计费用，不叠加 Token Pass")
    func gateway() throws {
        let value = try read(.vercel, """
            {"balance":"95.50","total_used":"12.31","token_pass":{"remaining":"25.00"}}
            """)
        #expect(value == QuotaReading(source: .vercel, fetchedAt: now, money: QuotaMoney(currency: "USD", total: 95.5)))
        #expect(throws: QuotaIssue.invalidResponse) { try read(.vercel, #"{"balance":"1.0 USD"}"#) }
        #expect(throws: QuotaIssue.invalidResponse) { try read(.vercel, #"{"total_used":"42"}"#) }
    }

    @Test("Tavily 计算账户套餐余量，不混入单钥限额和按量支出，不假设重置日")
    func tavily() throws {
        let value = try read(.tavily, """
            {"key":{"usage":99,"limit":100},"account":{"plan_usage":500,"plan_limit":2000,
                "paygo_usage":25,"paygo_limit":100}}
            """)
        #expect(value.cycle == QuotaWindow(percent: 75))
        #expect(value.remaining == 1500 && value.limit == 2000)
        let fractional = try read(.tavily, #"{"account":{"plan_usage":12.5,"plan_limit":100}}"#)
        #expect(fractional.cycle == QuotaWindow(percent: 87.5))
        #expect(fractional.remaining == nil && fractional.limit == nil)
        for limit in ["null", "0"] {
            #expect(throws: QuotaIssue.unavailable) {
                try read(.tavily, #"{"account":{"plan_usage":100,"plan_limit":\#(limit)}}"#)
            }
        }
        #expect(throws: QuotaIssue.invalidResponse) {
            try read(.tavily, #"{"account":{"plan_usage":-1,"plan_limit":10}}"#)
        }
    }

    @Test("ElevenLabs 使用字符套餐的重置秒数和当前周期，不把额外付费上限算进去")
    func elevenLabs() throws {
        let value = try read(.elevenlabs, """
            {"character_count":1000,"character_limit":10000,"max_credit_limit_extension":10000,
             "billing_period":"annual_period","character_refresh_period":"3_month_period",
             "next_character_count_reset_unix":1796731215}
            """)
        #expect(value.cycle == QuotaWindow(percent: 90, reset: Date(timeIntervalSince1970: 1_796_731_215)))
        #expect(value.remaining == 9000 && value.limit == 10000)
        #expect(!value.hasMonthly && value.primaryWindow == value.cycle)
        let exhausted = try read(.elevenlabs, """
            {"character_count":11000,"character_limit":10000,"next_character_count_reset_unix":null}
            """)
        #expect(exhausted.cycle == QuotaWindow(percent: 0))
        #expect(exhausted.remaining == 0)
        for invalid in ["-1", "0", "1796731215000"] {
            #expect(throws: QuotaIssue.invalidResponse) {
                try read(.elevenlabs, """
                    {"character_count":0,"character_limit":10000,"next_character_count_reset_unix":\(invalid)}
                    """)
            }
        }
    }
}
