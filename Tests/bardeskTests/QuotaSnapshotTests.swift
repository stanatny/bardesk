import Foundation
import Testing
@testable import bardesk

@Suite("AI 额度快照")
struct QuotaSnapshotTests {
    private func decode(_ accounts: String) throws -> [QuotaSource: QuotaReading] {
        let input = """
            {"schema_version":1,"complete":false,"fetched_at":"2026-01-01T08:00:00+08:00",
             "accounts":{\(accounts)}}
            """
        return try QuotaSnapshot.decode(Data(input.utf8))
    }

    @Test("Codex 不依赖桶序号与主次字段，保留来源采集时刻和各周期的重置时刻")
    func codex() throws {
        let readings = try decode("""
            "codex":{"ok":true, "fetched_at":"2026-01-01T07:59:59.123456+08:00", "buckets":[
                {"limit_id":"other","primary":{"remaining_percent":1,"window_minutes":300}},
                {"limit_id":"codex",
                 "primary":{"remaining_percent":70.5,"window_minutes":10080,"resets_at_local":"2026-01-08T08:00:00+08:00"},
                 "secondary":{"remaining_percent":0,"window_minutes":300,"resets_at_local":"2026-01-01T05:00:00Z"}}]}
            """)
        let reading = try #require(readings[.codex])
        #expect(abs(reading.fetchedAt.timeIntervalSince1970 - 1767225599.123456) < 0.001)
        #expect(reading.week == QuotaWindow(percent: 70.5, reset: Date(timeIntervalSince1970: 1767830400)))
        #expect(reading.session == QuotaWindow(percent: 0, reset: Date(timeIntervalSince1970: 1767243600)))
    }

    @Test("仅有一周的 Codex、部分成功的 Kimi 和完全失败的来源可以共存")
    func partial() throws {
        let readings = try decode("""
            "codex":{"ok":true,"buckets":[{"limit_id":null,"primary":{"window_minutes":10080,"remaining_percent":28}}]},
            "kimi":{"ok":false,"partial":true,"windows":[
                {"window_minutes":300,"remaining_percent":37,"resets_at_local":"bad"},
                {"window_minutes":10080,"remaining_percent":null},
                {"window_minutes":null,"name":"month_total","remaining_percent":50}]},
            "zhipu":{"ok":false,"quota_limits":[{"type":"TOKENS_LIMIT","window":"weekly","remaining_percent":10}]}
            """)
        #expect(readings.count == 2)
        #expect(readings[.codex]?.fetchedAt == Date(timeIntervalSince1970: 1767225600))
        #expect(readings[.codex]?.week == QuotaWindow(percent: 28))
        #expect(readings[.codex]?.session == nil)
        #expect(readings[.kimi]?.session == QuotaWindow(percent: 37))
        #expect(readings[.kimi]?.week == nil)
    }

    @Test("Antigravity 两套模型分组隔离，区分未触发和重置时间未知")
    func antigravity() throws {
        let readings = try decode("""
            "antigravity":{"ok":true,"quota_buckets":[
                {"group":"Other","window_minutes":300,"remaining_percent":29},
                {"group":"Claude and GPT models","window_minutes":300,"remaining_percent":100,
                 "reset_state":"untriggered","resets_at_local":"1970-01-01T00:00:00Z"},
                {"group":"Gemini Models","window_minutes":10080,"remaining_percent":65,"reset_state":"unknown"},
                {"group":"Gemini Models","window_minutes":300,"remaining_percent":74,
                 "reset_state":"scheduled","resets_at_local":"2026-01-01T13:00:00+08:00"}]}
            """)
        #expect(readings[.antigravity]?.session == QuotaWindow(percent: 74, reset: Date(timeIntervalSince1970: 1767243600)))
        #expect(readings[.antigravity]?.week == QuotaWindow(percent: 65))
        #expect(readings[.antigravityClaude]?.session == QuotaWindow(percent: 100, inactive: true))
        #expect(readings[.antigravityClaude]?.week == nil)
    }

    @Test("GLM 按服务端精度标为估算，不用工具次数和时间区间推算模型额度")
    func zhipu() throws {
        let readings = try decode("""
            "zhipu":{"ok":true,"quota_limits":[
                {"type":"TIME_LIMIT","window":"monthly","remaining_percent":1},
                {"type":"TOKENS_LIMIT","window":"weekly","remaining_percent":88},
                {"type":"CREDIT_LIMIT","window":"five_hours","remaining_percent":32,
                 "resets_at_local":"2026-01-01T05:00:00Z"}]}
            """)
        #expect(readings[.zhipu]?.week == QuotaWindow(percent: 88, approximate: true))
        #expect(readings[.zhipu]?.session == QuotaWindow(
            percent: 32, reset: Date(timeIntervalSince1970: 1767243600), approximate: true))
    }

    @Test("金额保留十进制精度，分列赠金和充值，不跨币种相加")
    func deepseek() throws {
        let readings = try decode("""
            "deepseek":{"ok":true,"is_available":false,"balances":[
                {"currency":"EUR","total_balance":"8"},
                {"currency":"CNY","total_balance":"7.98 USD"},
                {"currency":"USD","total_balance":"0.1234567890123456789","granted_balance":"1E-10","topped_up_balance":"0.1234567889123456789"},
                {"currency":"CNY","total_balance":"20"}]}
            """)
        let reading = try #require(readings[.deepseek])
        let wallet = try #require(reading.money)
        #expect(wallet.currency == "USD")
        #expect(wallet.available == false)
        #expect(wallet.total == Decimal(string: "0.1234567890123456789"))
        #expect(wallet.paid == Decimal(string: "0.1234567889123456789"))
        #expect(wallet.granted == Decimal(string: "0.0000000001"))
        #expect(reading.daily == nil)
    }

    @Test("OpenRouter 使用免费请求数，ZeroGPU 使用 GPU 秒数，均不混入付费余额")
    func daily() throws {
        let readings = try decode("""
            "openrouter":{"ok":true,"credits":{"remaining":"12"},"free_model_daily_requests":{
                "limit":1000,"remaining":750,"resets_at_local":"2026-01-02T08:00:00+08:00"}},
            "huggingface":{"ok":true,"credits":{"balance_usd":"1.75"},"zero_gpu":{
                "base_seconds":100,"remaining_seconds":22.5,"resets_at_local":null}}
            """)
        #expect(readings[.openrouter]?.daily == QuotaWindow(percent: 75, reset: Date(timeIntervalSince1970: 1767312000)))
        #expect(readings[.openrouter]?.remaining == 750)
        #expect(readings[.openrouter]?.limit == 1000)
        #expect(readings[.huggingface]?.daily == QuotaWindow(percent: 22.5))
        #expect(readings[.huggingface]?.remaining == 22)
        #expect(readings[.huggingface]?.limit == 100)
        #expect(readings.values.allSatisfy { $0.money == nil })
        let inactive = try decode("""
            "huggingface":{"ok":true,"zero_gpu":{"base_seconds":180,"remaining_seconds":180,"resets_at_local":null}}
            """)
        #expect(inactive[.huggingface]?.daily == QuotaWindow(percent: 100, inactive: true))
    }

    @Test("拒绝越界读数、混淆布尔值、无效时间及无法识别的来源")
    func invalidValues() throws {
        let readings = try decode("""
            "codex":{"ok":true,"buckets":[{"limit_id":"other","primary":{"window_minutes":300,"remaining_percent":85}}]},
            "kimi":{"ok":true,"windows":[null,{"window_minutes":300,"remaining_percent":true},
                 {"window_minutes":300,"remaining_percent":-0.1},{"window_minutes":10080,"remaining_percent":101}]},
            "deepseek":{"ok":1,"balances":[{"currency":"CNY","total_balance":"15"}]},
            "antigravity":{"ok":true,"quota_buckets":[{"group":"Other","window_minutes":300,"remaining_percent":26}]},
            "zhipu":{"ok":true,"fetched_at":"bad","quota_limits":[{"type":"CREDIT_LIMIT","window":"weekly","remaining_percent":5}]},
            "openrouter":{"ok":true,"free_model_daily_requests":{"limit":1e90,"remaining":123}},
            "huggingface":{"ok":true,"zero_gpu":{"base_seconds":5,"remaining_seconds":7}},
            "other":{"ok":true}
            """)
        #expect(readings.isEmpty)
    }

    @Test("格式损坏和未知版本统一失败，不暴露原文", arguments: [
        "broken-json", "[]", #"{"schema_version":2,"accounts":{}}"#,
        #"{"schema_version":true,"accounts":{}}"#, #"{"schema_version":1,"accounts":[]}"#
    ])
    func invalidInput(input: String) {
        #expect(throws: (any Error).self) { try QuotaSnapshot.decode(Data(input.utf8)) }
    }
}
