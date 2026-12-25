import Foundation
import Testing
@testable import bardesk

@Suite("AI 额度官方 CLI")
struct QuotaCLITests {
    private func object(_ text: String) throws -> QuotaCLI.Object {
        try QuotaCLI.json(Data(text.utf8))
    }

    @Test("只有登录型来源提供登录命令，密钥型来源不会启动 CLI")
    func authentication() {
        for source in QuotaSource.allCases {
            let login = QuotaCLI.loginArguments(for: source)
            switch source {
            case .traeX: #expect(login == ["login", "--sso"])
            case .tencent, .tencentHY: #expect(login.isEmpty)
            case .arkAgent, .arkCoding: #expect(login == ["auth", "login", "volc-sso"])
            default: #expect(login == (source.command == nil ? [] : ["login"]))
            }
            if source.command == nil { #expect(QuotaCLI.executable(for: source) == nil) }
        }
    }

    @Test("Codex 按时长识别窗口，只读 Codex 的额度，保留周额度单独返回的情况")
    func codex() throws {
        let both = try QuotaCLI.decodeCodex(object("""
            {"rateLimitsByLimitId":{"codex":{
              "primary":{"windowDurationMins":10080,"usedPercent":24.5,"resetsAt":1800000000},
              "secondary":{"windowDurationMins":300,"usedPercent":101}
            },"other":{"primary":{"windowDurationMins":300,"usedPercent":1}}}}
            """))
        #expect(both.session?.percent == 0)
        #expect(both.week?.percent == 75.5)
        #expect(both.week?.reset?.timeIntervalSince1970 == 1_800_000_000)
        let week = try QuotaCLI.decodeCodex(object("""
            {"rateLimits":{"primary":{"windowDurationMins":10080,"usedPercent":33}}}
            """))
        #expect(week.session == nil && week.week?.percent == 67)
        #expect(week.codexCredits == nil)
        #expect(throws: QuotaIssue.invalidResponse) {
            try QuotaCLI.decodeCodex(object("""
                {"rateLimits":{"limitId":"other","primary":{"windowDurationMins":300,"usedPercent":33}}}
                """))
        }
        #expect(throws: QuotaIssue.invalidResponse) {
            try QuotaCLI.decodeCodex(object("""
                {"rateLimits":{"primary":{"windowDurationMins":300,"usedPercent":false}}}
                """))
        }
    }

    @Test("Codex 积分保持原始精度，与订阅窗口、其他额度桶和重置券分开")
    func codexCredits() throws {
        let reading = try QuotaCLI.decodeCodex(object("""
            {"rateLimitsByLimitId":{"codex":{
              "primary":{"windowDurationMins":300,"usedPercent":20},
              "secondary":{"windowDurationMins":10080,"usedPercent":100},
              "credits":{"hasCredits":true,"unlimited":false,"balance":"12345.1234567890"}
            },"other":{"credits":{"balance":"99"}}},"rateLimitResetCredits":{"availableCount":5}}
            """))
        #expect(reading.codexCredits == Decimal(string: "12345.1234567890"))
        #expect(reading.session?.percent == 80)
        #expect(reading.week?.percent == 0)
        #expect(reading.money == nil && reading.remaining == nil)
        #expect(reading.separatePeriods?.session.codexCredits == nil)
        #expect(reading.separatePeriods?.longTerm.codexCredits == reading.codexCredits)
    }

    @Test("Codex 周窗口兼容数字与零积分，异常或无限余额不影响周期读数")
    func codexOptionalCredits() throws {
        func read(_ balance: Any, unlimited: Bool = false) throws -> QuotaReading {
            let limits: QuotaCLI.Object = [
                "primary": ["windowDurationMins": 10080, "usedPercent": 65],
                "credits": ["balance": balance, "unlimited": unlimited]
            ]
            return try QuotaCLI.decodeCodex(["rateLimits": limits])
        }
        #expect(try read(123.75).codexCredits == Decimal(string: "123.75"))
        #expect(try read(0).codexCredits == 0)
        #expect(try read("0.00").codexCredits == 0)
        #expect(try read("120", unlimited: true).codexCredits == nil)
        let invalid: [Any] = [NSNull(), false, true, -1, "-0.01", "", "12pts", "NaN", Double.nan, Double.infinity]
        for raw in invalid {
            let reading = try read(raw)
            #expect(reading.week?.percent == 35)
            #expect(reading.session == nil && reading.codexCredits == nil)
        }
        #expect(throws: QuotaIssue.invalidResponse) {
            try QuotaCLI.decodeCodex(["rateLimits": ["credits": ["balance": "120"]]])
        }
    }

    @Test("Codex 剩余积分随周期显示，支持中英文、精度和金额隐私")
    func codexCreditsPresentation() {
        func display(_ amount: Decimal?, zh: Bool = true, hidden: Bool = false,
                     source: QuotaSource = .codex, hasWindow: Bool = true) -> (label: String, value: String)? {
            var preferences = QuotaPreferences()
            preferences.sources = [source]
            preferences.hideMoney = hidden
            let reading = QuotaReading(source: source, fetchedAt: Date(),
                                       week: hasWindow ? QuotaWindow(percent: 0) : nil, codexCredits: amount)
            let page = QuotaPage.make(preferences: preferences, index: 0, readings: [source: reading])
            return QuotaPresentation(page: page, zh: zh).credits
        }
        let credits = display(Decimal(string: "12345.678"))
        #expect(credits?.label == "剩余积分")
        #expect(credits?.value == "12,345.68")
        #expect(display(0, zh: false)?.label == "Credits left")
        #expect(display(0)?.value == "0")
        #expect(display(Decimal(string: "0.001"))?.value == "<0.01")
        #expect(display(42, hidden: true)?.value == "••••")
        #expect(display(nil)?.value == nil)
        #expect(display(42, source: .kimi)?.value == nil)
        #expect(display(42, hasWindow: false)?.value == nil)
    }

    @Test("Kimi 仅允许本机本次子进程的端口，拒绝 URL 注入")
    func kimiOrigin() throws {
        #expect(try QuotaCLI.kimiPort(["origin": "http://127.0.0.1:55555"]) == 55555)
        for invalid in ["http://localhost:80", "http://127.0.0.1:0", "http://127.0.0.1:90000",
                        "http://127.0.0.1:80@example.com:80", "http://127.0.0.1:80/path", "http://[::1]:80"] {
            #expect(throws: QuotaIssue.invalidResponse) { try QuotaCLI.kimiPort(["origin": invalid]) }
        }
    }

    @Test("Kimi 按已用比例换算剩余，缺失窗口不补零，区分授权与协议错误")
    func kimiUsage() throws {
        let envelope = try object("""
            {"code":0,"data":{"kind":"ok","quota":{"usages":{
              "limit5h":{"usedRatio":0.125,"resetAt":"2026-12-23T12:13:14.500Z"},
              "limit7d":{"usedRatio":true},
              "monthTotal":{"usedRatio":0.75}
            }}}}
            """)
        let reading = try QuotaCLI.decodeKimi(QuotaCLI.kimiEnvelope(envelope))
        #expect(reading.session?.percent == 87.5)
        #expect(reading.session?.reset?.timeIntervalSince1970 == 1_798_027_994.5)
        #expect(reading.week == nil)
        #expect(reading.monthTotal == QuotaWindow(percent: 25))
        #expect(reading.monthCode == nil)
        let weekly = try QuotaCLI.decodeKimi(object("""
            {"kind":"ok","quota":{"usages":{"limit7d":{"usedRatio":0.25,"resetAt":"2026-12-23T12:13:14Z"}}}}
            """))
        #expect(weekly.session == nil)
        #expect(weekly.week?.percent == 75)
        #expect(weekly.week?.reset?.timeIntervalSince1970 == 1_798_027_994)
        #expect(weekly.monthTotal == nil && weekly.monthCode == nil)
        #expect(throws: QuotaIssue.signIn) { try QuotaCLI.decodeKimi(["kind": "error", "status": 401]) }
        #expect(throws: QuotaIssue.rateLimited) { try QuotaCLI.decodeKimi(["kind": "error", "status": 429]) }
        #expect(throws: QuotaIssue.invalidResponse) { try QuotaCLI.kimiEnvelope(["code": false, "data": [:]]) }
        #expect(throws: QuotaIssue.invalidResponse) { try QuotaCLI.decodeKimi(["kind": "ok"]) }
    }

    @Test("Kimi 保留 5 小时、月度总额和月度代码的独立读数与重置时刻")
    func kimiMonthlyWindows() throws {
        let reading = try QuotaCLI.decodeKimi(object("""
            {"kind":"ok","quota":{"usages":{
              "limit5h":{"usedRatio":0},
              "monthTotal":{"usedRatio":0.375,"resetAt":"2026-12-23T12:13:14Z"},
              "monthCode":{"usedRatio":0.125,"resetAt":"2026-12-23T13:13:14.500Z"}
            }}}
            """))
        #expect(reading.session?.percent == 100)
        #expect(reading.week == nil)
        #expect(reading.monthTotal?.percent == 62.5)
        #expect(reading.monthCode?.percent == 87.5)
        #expect(reading.monthTotal?.reset?.timeIntervalSince1970 == 1_798_027_994)
        #expect(reading.monthCode?.reset?.timeIntervalSince1970 == 1_798_031_594.5)
    }

    @Test("Kimi 仅返回一个有效月窗时也能读取，全部无效才报错")
    func kimiPartialMonths() throws {
        let total = try QuotaCLI.decodeKimi(object("""
            {"kind":"ok","quota":{"usages":{"monthTotal":{"usedRatio":1},"monthCode":{"usedRatio":false}}}}
            """))
        #expect(total.monthTotal == QuotaWindow(percent: 0))
        #expect(total.monthCode == nil)
        let code = try QuotaCLI.decodeKimi(object("""
            {"kind":"ok","quota":{"usages":{"monthCode":{"usedRatio":0.25,"resetAt":"invalid"}}}}
            """))
        #expect(code.monthCode == QuotaWindow(percent: 75))
        #expect(code.monthTotal == nil)
        #expect(throws: QuotaIssue.invalidResponse) {
            try QuotaCLI.decodeKimi(object("""
                {"kind":"ok","quota":{"usages":{"monthTotal":{"usedRatio":-1},"monthCode":null}}}
                """))
        }
    }

    @Test("Antigravity 一次读取两组，未触发的额度与未知重置分开")
    func antigravity() throws {
        let usage = try object("""
            {"command":{"name":"usage","data":{"groups":[
                {"name":"Gemini Models","buckets":[
                    {"window":"weekly","remaining_fraction":0.5,"reset_time":"2026-12-23T00:00:00Z"},
                    {"window":"5h","remaining_fraction":0.25}]},
                {"name":"Claude and GPT models","buckets":[
                    {"window":"5h","remaining_fraction":1},
                    {"window":"weekly","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"}]}
            ]}},"status":"SUCCESS","num_turns":0}
            """)
        let readings = try QuotaCLI.decodeAntigravity(usage)
        #expect(readings.count == 2)
        #expect(readings[.antigravity]?.week?.percent == 50)
        #expect(readings[.antigravity]?.week?.reset != nil)
        #expect(readings[.antigravity]?.session == QuotaWindow(percent: 25))
        #expect(readings[.antigravityClaude]?.session == QuotaWindow(percent: 100, inactive: true))
        #expect(readings[.antigravityClaude]?.week == QuotaWindow(percent: 100, inactive: true))
        var invalid = usage
        invalid["num_turns"] = 1
        #expect(throws: QuotaIssue.invalidResponse) { try QuotaCLI.decodeAntigravity(invalid) }
    }

    @Test("子进程能逐行读取，超时后仅清理自己的实例")
    func pipeLifecycle() throws {
        let echo = try QuotaCLIProcess(URL(fileURLWithPath: "/bin/cat"), arguments: [], interactive: true, timeout: 3)
        defer { echo.stop() }
        try echo.write(["id": 1])
        try echo.write(["id": 2])
        let first = try echo.line()
        let second = try echo.line()
        #expect(first["id"] as? Int == 1)
        #expect(second["id"] as? Int == 2)
        let idle = try QuotaCLIProcess(URL(fileURLWithPath: "/bin/sleep"), arguments: ["5"], timeout: 0.1)
        defer { idle.stop() }
        #expect(throws: QuotaIssue.timeout) { try idle.finish() }
        idle.stop()
        #expect(!idle.running)
        #expect(echo.running)
    }
}
