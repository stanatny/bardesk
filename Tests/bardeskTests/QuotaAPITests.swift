import Foundation
import Testing
@testable import bardesk

@Suite("AI 额度直连接口")
struct QuotaAPITests {
    private let now = Date(timeIntervalSince1970: 1_767_311_999) // UTC 零点前一秒

    private func response(_ source: QuotaSource, _ json: String) throws -> QuotaReading {
        try QuotaAPI.decode(Data(json.utf8), source: source, now: now)
    }

    @Test("只向选中的固定端点发送 GET，智谱密钥不加 Bearer，密钥不进入 URL")
    func requests() throws {
        let endpoints: [QuotaSource: String] = [
            .minimax: "https://api.minimax.cn/backend/account/token_plan/remains_percent",
            .minimaxGlobal: "https://api.minimax.io/backend/account/token_plan/remains_percent",
            .zhipu: "https://open.bigmodel.cn/api/monitor/usage/quota/limit",
            .zai: "https://api.z.ai/api/monitor/usage/quota/limit",
            .moonshot: "https://api.moonshot.cn/v1/users/me/balance",
            .moonshotGlobal: "https://api.moonshot.ai/v1/users/me/balance",
            .mimoPlan: "https://token-plan-cn.xiaomimimo.com/v1/platform/token_plan",
            .mimo: "https://api.xiaomimimo.com/v1/platform/balance",
            .vercel: "https://ai-gateway.vercel.sh/v1/credits",
            .tavily: "https://api.tavily.com/usage",
            .elevenlabs: "https://api.elevenlabs.io/v1/user/subscription",
            .openrouterBudget: "https://openrouter.ai/api/v1/key",
            .deepseek: "https://api.deepseek.com/user/balance",
            .openrouter: "https://openrouter.ai/api/v1/key",
            .huggingface: "https://huggingface.co/api/spaces/zero-gpu/quota"
        ]
        for (source, endpoint) in endpoints {
            let request = try QuotaAPI.request(source, key: "test-only")
            #expect(request.url?.absoluteString == endpoint)
            #expect(request.httpMethod == "GET")
            #expect(request.httpBody == nil)
            let authorization: String? = switch source {
            case .zhipu, .zai: "test-only"
            case .elevenlabs: nil
            default: "Bearer test-only"
            }
            #expect(request.value(forHTTPHeaderField: "xi-api-key") == (source == .elevenlabs ? "test-only" : nil))
            #expect(request.value(forHTTPHeaderField: "Authorization") == authorization)
        }
        for source in QuotaSource.allCases where endpoints[source] == nil {
            #expect(throws: QuotaIssue.unsupported) { try QuotaAPI.request(source, key: "test-only") }
        }
        for invalid in ["", "a\r\nx:y", "Bearer test", "\u{0}", "中文", String(repeating: "a", count: 4097)] {
            #expect(throws: QuotaIssue.invalidKey) { try QuotaAPI.request(.zhipu, key: invalid) }
        }
    }

    @Test("错误映射不携带上游正文，拒绝重定向和超长响应")
    func failures() throws {
        try QuotaAPI.checkStatus(200)
        let statuses: [Int: QuotaIssue] = [
            301: .invalidResponse, 307: .invalidResponse, 401: .invalidKey, 403: .forbidden,
            408: .timeout, 429: .rateLimited, 503: .unavailable, 504: .timeout
        ]
        for (code, issue) in statuses {
            #expect(throws: issue) { try QuotaAPI.checkStatus(code) }
        }
        #expect(throws: QuotaIssue.invalidResponse) {
            try response(.huggingface, #"{"base":60,"current":20}"# + String(repeating: " ", count: 256 * 1024))
        }
        #expect(throws: QuotaIssue.invalidKey) {
            try response(.zhipu, #"{"code":401,"success":false,"message":"private details"}"#)
        }
    }

    @Test("智谱使用各窗口服务端已用比例和毫秒时间，排除工具限额")
    func glm() throws {
        let reading = try response(.zhipu, """
            {"code":200, "success":true, "data":{"limits":[
              {"type":"TIME_LIMIT","unit":5,"number":1,"percentage":99},
              {"type":"CREDIT_LIMIT","unit":6,"number":1,"percentage":12.5,"nextResetTime":1767830400000},
              {"type":"TOKENS_LIMIT","unit":3,"number":5,"percentage":100,"nextResetTime":0}
            ]}}
            """)
        #expect(reading.week == QuotaWindow(percent: 87.5, reset: Date(timeIntervalSince1970: 1767830400), approximate: true))
        #expect(reading.session == QuotaWindow(percent: 0, approximate: true))
        #expect(throws: QuotaIssue.unavailable) {
            try response(.zhipu, #"{"code":200,"success":true,"data":{"limits":[]}}"#)
        }
    }

    @Test("DeepSeek 只展示同一币种的十进制余额，不把不足状态视为密钥失效")
    func wallet() throws {
        let reading = try response(.deepseek, """
            {"is_available":false,"balance_infos":[
              {"currency":"CNY","total_balance":"-0.01","granted_balance":"0.00","topped_up_balance":"-0.01"},
              {"currency":"USD","total_balance":"12.50"}
            ]}
            """)
        #expect(reading.money == QuotaMoney(currency: "CNY", total: -0.01, paid: -0.01, granted: 0, available: false))
        #expect(throws: QuotaIssue.invalidResponse) {
            try response(.deepseek, #"{"balance_infos":[{"currency":"CNY","total_balance":"12.99abc"}]}"#)
        }
    }

    @Test("OpenRouter 只取免费次数，UTC 午夜重置，不误读密钥金额")
    func freeModelRequests() throws {
        let reading = try response(.openrouter, """
            {"data":{"limit":999,"free_model_daily_requests":{"remaining":25,"limit":50,"used":25}}}
            """)
        #expect(reading.daily == QuotaWindow(percent: 50, reset: now.addingTimeInterval(1)))
        #expect(reading.remaining == 25)
        #expect(reading.limit == 50)
        #expect(reading.money == nil)
        #expect(throws: QuotaIssue.unavailable) { try response(.openrouter, #"{"data":{"limit":999}}"#) }
        #expect(throws: QuotaIssue.invalidResponse) {
            try response(.openrouter, #"{"data":{"free_model_daily_requests":{"remaining":2,"limit":1}}}"#)
        }
    }

    @Test("ZeroGPU 保留小数秒精度并区分周期尚未开始")
    func gpu() throws {
        let reading = try response(.huggingface, """
            {"base":100,"current":62.5,"resetsAt":"2026-01-08T00:00:00.000Z","overquotaUsed":0}
            """)
        #expect(reading.daily == QuotaWindow(percent: 62.5, reset: Date(timeIntervalSince1970: 1767830400)))
        #expect(reading.remaining == 62)
        #expect(reading.limit == 100)
        let unused = try response(.huggingface, #"{"base":600,"current":600,"resetsAt":null}"#)
        #expect(unused.daily == QuotaWindow(percent: 100, inactive: true))
        for invalid in [#"{"base":0,"current":0}"#, #"{"base":20,"current":-1}"#,
                        #"{"base":20,"current":true}"#, #"{"base":20,"current":1,"resetsAt":"bad"}"#] {
            #expect(throws: QuotaIssue.invalidResponse) { try response(.huggingface, invalid) }
        }
    }
}
