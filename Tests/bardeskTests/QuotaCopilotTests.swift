import Foundation
import Testing
@testable import bardesk

@Suite("GitHub Copilot 只读直连")
struct QuotaCopilotTests {
    private func decoded(_ raw: String) throws -> QuotaReading {
        try QuotaCLI.decodeCopilot(QuotaCLI.json(Data(raw.utf8)))
    }

    @Test("新旧协议均保留 Premium 剩余比例和重置时间，不计入聊天和补全")
    func snapshots() throws {
        let legacy = try decoded("""
            {"quotaSnapshots":{
              "chat":{"remainingPercentage":90},"completions":{"remainingPercentage":35},
              "premium_interactions":{"entitlementRequests":300,"usedRequests":3,
                "remainingPercentage":78.5,"resetDate":"2026-12-23T12:13:14.500Z"}}}
            """)
        #expect(legacy.source == .copilot)
        #expect(legacy.monthTotal?.percent == 78.5)
        #expect(legacy.monthTotal?.reset?.timeIntervalSince1970 == 1_798_027_994.5)
        #expect(legacy.session == nil && legacy.week == nil && legacy.daily == nil)

        let details = try decoded("""
            {"details":{"provider":"copilot","snapshots":{"premium_interactions":{
                "entitlementRequests":300,"remainingPercentage":78.5,"resetDateEpochMs":1798027994500}}}}
            """)
        #expect(legacy.monthTotal == details.monthTotal)

        let current = try decoded("""
            {"meters":[{"id":"chat","percentRemaining":100,"unlimited":false},
              {"id":"premium_interactions","percentRemaining":0,"unlimited":false,
                "resetsAt":"2026-12-23T12:13:14Z","windowDuration":"P1M"}],
             "quotaSnapshots":{"premium_interactions":{"entitlementRequests":10,"remainingPercentage":66}}}
            """)
        #expect(current.monthTotal?.percent == 0)
        #expect(current.monthTotal?.reset?.timeIntervalSince1970 == 1_798_027_994)
    }

    @Test("无额度快照、无限制、其他提供方和其他周期不补成月额度")
    func unsupported() {
        for raw in [
            #"{"quotaSnapshots":{"chat":{"entitlementRequests":20,"remainingPercentage":99}}}"#,
            #"{"quotaSnapshots":{"premium_interactions":{"entitlementRequests":-1,"remainingPercentage":100}}}"#,
            #"{"quotaSnapshots":{"premium_interactions":{"entitlementRequests":0,"remainingPercentage":0}}}"#,
            #"{"meters":[{"id":"premium_interactions","unlimited":true,"percentRemaining":100}]}"#,
            #"{"meters":[{"id":"premium_interactions","unlimited":false,"percentRemaining":89,"windowDuration":"P1W"}]}"#,
            #"{"details":{"provider":"m365"},"meters":[{"id":"premium_interactions","unlimited":false,"percentRemaining":3}]}"#
        ] {
            #expect(throws: QuotaIssue.noQuota) { try decoded(raw) }
        }
        for value in ["true", "null", "101", "-1"] {
            #expect(throws: QuotaIssue.invalidResponse) {
                try decoded("""
                    {"meters":[{"id":"premium_interactions","unlimited":false,"percentRemaining":\(value)}]}
                    """)
            }
        }
    }

    @Test("按字节读写多帧，拒绝超长头、超出总上限、截断及重复长度")
    func framing() throws {
        let echo = try QuotaCLIProcess(URL(fileURLWithPath: "/bin/cat"), arguments: [], interactive: true, timeout: 3)
        defer { echo.stop() }
        try echo.write(["id": 1, "name": "额度"], framed: true)
        try echo.write(["id": 2], framed: true)
        #expect(try echo.frame()["name"] as? String == "额度")
        #expect(try echo.frame()["id"] as? Int == 2)
        for bytes in [
            "Content-Length: 1048577\r\n\r\n",
            "Content-Length: 7\r\n\r\n{}",
            "Content-Length: 2\r\nContent-Length: 2\r\n\r\n{}",
            "Content-Length: " + String(repeating: " ", count: 4200) + "2\r\n\r\n{}"
        ] {
            let child = try QuotaCLIProcess(URL(fileURLWithPath: "/usr/bin/printf"), arguments: ["%s", bytes], timeout: 3)
            defer { child.stop() }
            #expect(throws: QuotaIssue.invalidResponse) { try child.frame() }
        }
    }

    @Test("模拟服务验证握手、登录与查询顺序，不建立模型会话或传入凭据")
    func cli() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = directory.appendingPathComponent("copilot")
        let script = #"""
            #!/bin/sh
            set -eu
            [ "$*" = "--headless --no-auto-update --stdio" ]
            [ -z "${GH_TOKEN-}${GITHUB_TOKEN-}${COPILOT_GITHUB_TOKEN-}" ]
            expect() {
                IFS=' ' read -r header length
                [ "$header" = 'Content-Length:' ]
                IFS= read -r separator
                data=$(dd bs=1 count="$(printf '%s' "$length" | tr -d '\r')" 2>/dev/null)
                case "$data" in *'"method":"'"$1"'"'*) ;; *) exit 1 ;; esac
                case "$data" in *'"params":{}'*) ;; *) exit 1 ;; esac
            }
            reply() {
                printf 'Content-Length: %s\r\n\r\n%s' "${#1}" "$1"
            }
            expect connect
            reply '{"jsonrpc":"2.0","method":"notification"}'
            reply '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":4}}'
            expect auth.getStatus
            reply '{"jsonrpc":"2.0","id":2,"result":{"isAuthenticated":true}}'
            expect account.getQuota
            reply '{"jsonrpc":"2.0","id":3,"result":{"quotaSnapshots":{"premium_interactions":{"entitlementRequests":100,"remainingPercentage":36.5}}}}'
            """#
        func install(_ text: String) throws {
            try text.write(to: executable, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        }
        try install(script)
        let result = try QuotaCLI.read(.copilot, using: executable)
        #expect(result[.copilot]?.monthTotal == QuotaWindow(percent: 36.5))

        try install(script.replacingOccurrences(of: #"{"isAuthenticated":true}"#, with: #"{"isAuthenticated":false}"#))
        #expect(throws: QuotaIssue.signIn) { try QuotaCLI.read(.copilot, using: executable) }
    }
}
