import Foundation
import Testing
@testable import bardesk

@Suite("MiniMax 订阅额度")
struct QuotaMiniMaxTests {
    private let now = Date(timeIntervalSince1970: 1_796_729_661)

    private func decode(_ json: String, source: QuotaSource = .minimax) throws -> QuotaReading {
        try QuotaAPI.decode(Data(json.utf8), source: source, now: now)
    }

    private func plan(_ fields: String) throws -> QuotaReading {
        try decode("""
            {"base_resp":{"status_code":0},"model_remains":[{"model_name":"general",\(fields)}]}
            """)
    }

    @Test("各站单独授权，连接中国站不能触发国际站查询")
    func regionalAuthorization() async {
        let prefs = QuotaPreferences(sources: [.minimax, .minimaxGlobal], connections: [.minimax: .direct])
        let results = await QuotaRouter.fetch(prefs) { sources in
            #expect(sources == [.minimax])
            return [.minimax: QuotaReading(source: .minimax, fetchedAt: Date(), week: QuotaWindow(percent: 50))]
        }
        #expect(results.readings[.minimax]?.week?.percent == 50)
        #expect(results.readings[.minimaxGlobal] == nil)
        #expect(results.issues[.minimaxGlobal] == .unconfigured)
    }

    @Test("两站按官方 general 字段显示同一页的两个剩余比例和独立重置时刻")
    func regions() throws {
        #expect(QuotaSource.minimax.provider != QuotaSource.minimaxGlobal.provider)
        for source in [QuotaSource.minimax, .minimaxGlobal] {
            let reading = try decode("""
                {"base_resp":{"status_code":0}, "model_remains":[
                    {"model_name":"other","current_interval_status":1,"current_interval_used_percent":"77%"},
                    {"model_name":"general",
                     "current_interval_used_percent":"8%","current_interval_total_percent":"100%",
                     "current_interval_status":1,"end_time":1796731215319,"remains_time":1553506,
                     "current_weekly_used_percent":"19%","current_weekly_total_percent":"100%",
                     "current_weekly_status":1,"weekly_end_time":1797274352477,"weekly_remains_time":544690664}
                ]}
                """, source: source)
            #expect(reading.source == source)
            #expect(reading.session == QuotaWindow(percent: 92, reset: Date(timeIntervalSince1970: 1_796_731_215.319)))
            #expect(reading.week == QuotaWindow(percent: 81, reset: Date(timeIntervalSince1970: 1_797_274_352.477)))
            #expect(reading.money == nil)
        }
    }

    @Test("无短期限额、额度用尽、尚未开始三个状态不同")
    func limits() throws {
        let scale = try plan("""
            "current_interval_status":3,"current_interval_used_percent":"0%","end_time":0,
            "current_weekly_status":1,"current_weekly_used_percent":"15.5%"
            """)
        #expect(scale.session == nil)
        #expect(scale.week == QuotaWindow(percent: 84.5))
        let exhausted = try plan("""
            "current_interval_status":2,"end_time":1796731215000,
            "current_weekly_status":1,"current_weekly_used_percent":"0%","weekly_end_time":0
            """)
        #expect(exhausted.session == QuotaWindow(percent: 0, reset: Date(timeIntervalSince1970: 1_796_731_215)))
        #expect(exhausted.week == QuotaWindow(percent: 100, inactive: true))
        let weeklyOnly = try plan(#""current_weekly_status":2"#)
        #expect(weeklyOnly.session == nil && weeklyOnly.week?.percent == 0)
    }

    @Test("订阅错误不透传原文，无可用窗口和异常百分比不伪造读数")
    func invalidResponses() {
        for (code, error) in [(1016, QuotaIssue.invalidKey), (1003, .forbidden), (9999, .unavailable)] {
            #expect(throws: error) {
                try decode("""
                    {"base_resp":{"status_code":\(code),"status_msg":"server details"}}
                    """)
            }
        }
        #expect(throws: QuotaIssue.unavailable) {
            try decode(#"{"base_resp":{"status_code":0},"model_remains":[{"model_name":"other"}]}"#)
        }
        #expect(throws: QuotaIssue.unavailable) {
            try plan(#""current_interval_status":3,"current_weekly_status":3"#)
        }
        for bad in ["101%", "-2%", "6", "1%%", "3%tail", "NaN%", "1e1%"] {
            #expect(throws: QuotaIssue.invalidResponse) {
                try plan(#""current_interval_status":1,"current_interval_used_percent":"\#(bad)""#)
            }
        }
        #expect(throws: QuotaIssue.invalidResponse) {
            try plan(#""current_weekly_status":1"#)
        }
    }
}
