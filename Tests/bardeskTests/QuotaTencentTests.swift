import Foundation
import Testing
@testable import bardesk

@Suite("腾讯云 TokenHub 个人套餐")
struct QuotaTencentTests {
    @Test("按套餐总额度计算剩余比例，周期配额与截止日期均不当成重置")
    func package() throws {
        let fixture = try QuotaCLI.json(Data("""
            {"Response":{
              "ProductType":"personal","PackageStatus":"active",
              "TotalCredits":"50000000","TotalUsed":"8362150","CycleCredits":"5000000",
              "PeriodEndDate":"2026-07-15T00:00:00Z","ExpireTime":"2027-03-15T10:30:00Z"}}
            """.utf8))
        let reading = try QuotaCLI.decodeTencent(fixture, source: .tencent)
        let cycle = try #require(reading.cycle)
        #expect(abs(cycle.percent - 83.2757) < 0.000001)
        #expect(cycle.reset == nil && reading.monthTotal == nil && reading.week == nil)
        #expect(throws: QuotaIssue.invalidResponse) {
            try QuotaCLI.decodeTencent(fixture, source: .tencentHY)
        }
        let hy = try QuotaCLI.decodeTencent([
            "ProductType": "personal-hunyuan", "PackageStatus": "active",
            "TotalCredits": "780", "TotalUsed": "32.613264"
        ], source: .tencentHY)
        #expect(hy.source == .tencentHY)
        let percent = try #require(hy.cycle?.percent)
        #expect(abs(percent - (780 - 32.613264) / 780 * 100) < 0.000001)
    }

    @Test("用尽、未购买和无效额度分别处理")
    func statuses() throws {
        let empty: QuotaCLI.Object = ["ProductType": "personal", "PackageStatus": "used_up"]
        #expect(try QuotaCLI.decodeTencent(empty, source: .tencent).cycle?.percent == 0)
        for status in ["unpurchased", "stopped", "isolated", "destroyed"] {
            #expect(throws: QuotaIssue.noQuota) {
                try QuotaCLI.decodeTencent(["ProductType": "personal", "PackageStatus": status], source: .tencent)
            }
        }
        for total: Any in ["0", "1.0oops", "-2", "NaN", "Inf", true, NSNull()] as [Any] {
            #expect(throws: QuotaIssue.invalidResponse) {
                try QuotaCLI.decodeTencent(["ProductType": "personal", "PackageStatus": "active",
                                            "TotalCredits": total, "TotalUsed": "0"], source: .tencent)
            }
        }
    }

    @Test("仅调用官方个人版只读查询，两种套餐独立验证，不传递凭据或触发登录")
    func cli() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = directory.appendingPathComponent("tccli")
        let script = #"""
            #!/bin/sh
            set -eu
            [ -z "${TENCENTCLOUD_SECRET_ID-}${TENCENTCLOUD_SECRET_KEY-}${TENCENTCLOUD_TOKEN-}" ]
            [ "$1 $2 $3" = 'tokenhub DescribeTokenPlanPersonalPackage --ProductType' ]
            case "$4" in personal|personal-hunyuan) product="$4";; *) exit 1 ;; esac
            shift 4
            [ "$*" = '--version 2026-03-22 --endpoint tokenhub.tencentcloudapi.com --output json --timeout 15 --filter {ProductType:ProductType,PackageStatus:PackageStatus,TotalCredits:TotalCredits,TotalUsed:TotalUsed}' ]
            printf '{"ProductType":"%s","PackageStatus":"active","TotalCredits":"10","TotalUsed":"1.5"}' "$product"
            """#
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        for source in [QuotaSource.tencent, .tencentHY] {
            #expect(QuotaCLI.loginArguments(for: source).isEmpty)
            let result = try QuotaCLI.read(source, using: executable)
            #expect(result.count == 1 && result[source]?.cycle == QuotaWindow(percent: 85))
        }
        #expect(throws: QuotaIssue.unsupported) { try QuotaCLI.tencent(executable, source: .codex) }
    }
}
