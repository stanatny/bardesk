import Foundation
import Testing
@testable import bardesk

@Suite("火山方舟个人订阅")
struct QuotaArkTests {
    private func snapshot(_ text: String, source: QuotaSource = .arkAgent) throws -> QuotaReading {
        try QuotaCLI.decodeArk(Data(text.utf8), source: source)
    }

    @Test("同一账号的两个个人套餐分开显示，忽略团队席位，以各自的重置时间为准")
    func periods() throws {
        let data = """
            {"viewer":{"auth_method":"sso","user_name":"not retained"},"items":[
                {"product":"agent-plan-team","edition":"team","subscribed":true,
                 "periods":[{"label":"5h","percent":75}]},
                {"product":"agent-plan","edition":"personal","subscribed":true,
                 "periods":[{"label":"monthly","percent":25,"reset_at":"2026-12-25T00:00:00+08:00"},
                            {"label":"weekly","percent":12.5,"reset_at":"2026-12-24T00:00:00+08:00"},
                            {"label":"5h","percent":0,"used":0,"total":1000},
                            {"label":"daily","percent":90}]},
                {"product":"coding-plan","edition":"personal","subscribed":true,
                 "periods":[{"label":"session","percent":100,"reset_at":"2026-12-23T12:13:14.500Z"},
                            {"label":"weekly","percent":50},{"label":"monthly","percent":60}]}
            ]}
            """
        let agent = try snapshot(data)
        #expect(agent.source == .arkAgent)
        #expect(agent.session == QuotaWindow(percent: 100, inactive: true))
        #expect(agent.week == QuotaWindow(percent: 87.5, reset: QuotaCLI.date("2026-12-23T16:00:00Z")))
        #expect(agent.monthTotal == QuotaWindow(percent: 75, reset: QuotaCLI.date("2026-12-24T16:00:00Z")))
        #expect(agent.monthCode == nil && agent.daily == nil)
        let coding = try snapshot(data, source: .arkCoding)
        #expect(coding.source == .arkCoding)
        #expect(coding.session == QuotaWindow(percent: 0, reset: Date(timeIntervalSince1970: 1_798_027_994.5)))
        #expect(coding.week == QuotaWindow(percent: 50))
        #expect(coding.monthTotal == QuotaWindow(percent: 40))
        #expect(throws: QuotaIssue.unsupported) { try snapshot(data, source: .codex) }
    }

    @Test("无订阅、失去授权和服务错误不冒充用尽，也不透传诊断内容")
    func errors() {
        let plan = #""product":"agent-plan","edition":"personal""#
        #expect(throws: QuotaIssue.signIn) { try snapshot(#"{"viewer":{"auth_method":"none"}}"#) }
        #expect(throws: QuotaIssue.noQuota) { try snapshot(#"{"items":[]}"#) }
        #expect(throws: QuotaIssue.noQuota) { try snapshot(#"{"items":[{\#(plan),"subscribed":false}]}"#) }
        #expect(throws: QuotaIssue.forbidden) {
            try snapshot(#"{"items":[{\#(plan),"error":"AccessDenied: private details"}]}"#)
        }
        #expect(throws: QuotaIssue.unavailable) {
            try snapshot(#"{"items":[{\#(plan),"error":"network: private details"}]}"#)
        }
    }

    @Test("拒绝错误类型、越界比例、无效日期和重复窗口")
    func malformed() {
        for rows in [#"{"label":"5h","percent":true}"#, #"{"label":"5h","percent":101}"#,
                     #"{"label":"5h","percent":-1}"#, #"{"label":"5h","percent":33,"reset_at":"invalid"}"#,
                     #"{"label":"weekly","percent":4},{"label":"weekly","percent":6}"#,
                     #"{"label":"unexpected","percent":30}"#] {
            #expect(throws: QuotaIssue.invalidResponse) {
                try snapshot("""
                    {"items":[{"product":"agent-plan","edition":"personal","subscribed":true,"periods":[\(rows)]}]}
                    """)
            }
        }
    }

    @Test("只查询选中套餐，使用非交互 JSON，查询失败时只读检查登录状态")
    func command() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        let cli = dir.appendingPathComponent("arkcli")
        let stub = """
            #!/bin/sh
            [ "$ARKCLI_NO_UPDATE_NOTIFIER" = 1 ] || exit 42
            case "$*" in
              "usage plan --product agent-plan --format json")
                echo '{"items":[{"product":"agent-plan","edition":"personal","subscribed":true,"periods":[{"label":"weekly","percent":10}]}]}' ;;
              "usage plan --product coding-plan --format json") exit 1 ;;
              "auth whoami --format json") echo '{"logged_in":false}' ;;
              *) exit 43 ;;
            esac
            """
        try Data(stub.utf8).write(to: cli)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        let results = try QuotaCLI.read(.arkAgent, using: cli)
        #expect(results.count == 1)
        #expect(results[.arkAgent]?.week == QuotaWindow(percent: 90))
        #expect(results[.arkAgent]?.session == nil && results[.arkAgent]?.monthTotal == nil)
        #expect(throws: QuotaIssue.signIn) { try QuotaCLI.read(.arkCoding, using: cli) }
    }
}
