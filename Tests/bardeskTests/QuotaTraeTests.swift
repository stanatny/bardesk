import Foundation
import Testing
@testable import bardesk

@Suite("TraeX 员工额度")
struct QuotaTraeTests {
    private func object(_ text: String) throws -> QuotaCLI.Object {
        try QuotaCLI.json(Data(text.utf8))
    }

    @Test("员工套餐按 AFP 换算美元，补充余额不抬高周期剩余比例")
    func agentPlan() throws {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let reading = try QuotaCLI.decodeTrae(object("""
            {"agentPlan":{"currentPeriod":{"quota":1000000,"used":125000,"resetsAt":1800000000},
             "addonRemainingAfp":25000}}
            """), source: .traeX, now: now)
        #expect(reading.source == .traeX && reading.fetchedAt == now)
        #expect(reading.cycle == QuotaWindow(percent: 87.5, reset: Date(timeIntervalSince1970: 1_800_000_000)))
        #expect(reading.planAmounts == QuotaPlanAmounts(currency: "USD", total: 1000, used: 125, supplemental: 25))
        #expect(reading.money == nil)
        #expect(reading.session == nil && reading.week == nil && reading.limit == nil)

        let precise = try QuotaCLI.decodeTrae(object("""
            {"agentPlan":{"currentPeriod":{"quota":123456.7891,"used":23456.7891}}}
            """), source: .traeX)
        #expect(precise.planAmounts?.total == Decimal(string: "123.4567891"))
        #expect(precise.planAmounts?.used == Decimal(string: "23.4567891"))
        #expect(precise.planAmounts?.supplemental == nil)
        #expect(precise.cycle?.reset == nil)
    }

    @Test("基础套餐耗尽和仅有补充余额各自展示，不补造有效周期")
    func addonsAndExhaustion() throws {
        let exhausted = try QuotaCLI.decodeTrae(object("""
            {"agentPlan":{"currentPeriod":{"quota":1000,"used":1200},"addonRemainingAfp":5000}}
            """), source: .traeX)
        #expect(exhausted.cycle?.percent == 0)
        #expect(exhausted.planAmounts?.supplemental == 5)
        let addonOnly = try QuotaCLI.decodeTrae(object("""
            {"agentPlan":{"currentPeriod":null,"addonRemainingAfp":1250.5}}
            """), source: .traeX)
        #expect(addonOnly.cycle == nil && addonOnly.planAmounts == nil)
        #expect(addonOnly.money == QuotaMoney(currency: "USD", total: Decimal(string: "1.2505")!))
        #expect(throws: QuotaIssue.noQuota) {
            try QuotaCLI.decodeTrae(["agentPlan": NSNull()], source: .traeX)
        }
    }

    @Test("只接受员工身份，不复用个人、企业或未知账号")
    func identity() throws {
        let employee: QuotaCLI.Object = ["account": ["type": "trae", "accountKind": "employee"]]
        let personal: QuotaCLI.Object = ["account": ["type": "trae", "accountKind": "personal"]]
        try QuotaCLI.validateTraeAccount(employee, source: .traeX)
        #expect(throws: QuotaIssue.accountMismatch) { try QuotaCLI.validateTraeAccount(personal, source: .traeX) }
        for kind in ["enterprise", "privateDeployment", "unknown", ""] {
            #expect(throws: QuotaIssue.accountMismatch) {
                try QuotaCLI.validateTraeAccount(["account": ["type": "trae", "accountKind": kind]], source: .traeX)
            }
        }
        #expect(throws: QuotaIssue.accountMismatch) {
            try QuotaCLI.validateTraeAccount(["account": ["type": "apiKey"]], source: .traeX)
        }
        #expect(throws: QuotaIssue.signIn) { try QuotaCLI.validateTraeAccount(["account": NSNull()], source: .traeX) }
        #expect(throws: QuotaIssue.unsupported) { try QuotaCLI.validateTraeAccount(employee, source: .codex) }
    }

    @Test("缺字段、布尔数字、负数和无效重置不冒充零余额")
    func malformed() throws {
        for period in [#"{"quota":true,"used":0}"#, #"{"quota":1000,"used":-1}"#,
                       #"{"quota":1000}"#, #"{"quota":"1000","used":0}"#,
                       #"{"quota":1000,"used":0,"resetsAt":-1}"#,
                       #"{"quota":1000,"used":0,"resetsAt":1800000000.5}"#,
                       #"{"quota":1000,"used":0,"resetsAt":true}"#] {
            #expect(throws: QuotaIssue.invalidResponse) {
                try QuotaCLI.decodeTrae(object("{\"agentPlan\":{\"currentPeriod\":\(period)}}"), source: .traeX)
            }
        }
        #expect(throws: QuotaIssue.invalidResponse) {
            try QuotaCLI.decodeTrae(["agentPlan": ["currentPeriod": false, "addonRemainingAfp": 1000]], source: .traeX)
        }
    }

    @Test("默认只读复用日常账号，新登录使用独立目录，权限异常时停止登录")
    func isolatedHomes() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        #expect(QuotaTraeAccount.home(for: .traeX, root: root) == nil)
        #expect(!fm.fileExists(atPath: root.path))
        let isolated = try QuotaTraeAccount.loginHome(for: .traeX, root: root)
        #expect(isolated.lastPathComponent == "TraeX")
        #expect(QuotaTraeAccount.home(for: .traeX, root: root) == isolated)
        let attrs = try fm.attributesOfItem(atPath: isolated.path)
        #expect((attrs[.posixPermissions] as? Int ?? 0) & 0o777 == 0o700)
        #expect(try fm.contentsOfDirectory(atPath: isolated.path).isEmpty)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: isolated.path)
        #expect(try QuotaTraeAccount.loginHome(for: .traeX, root: root) == isolated)
        let protected = try fm.attributesOfItem(atPath: isolated.path)
        #expect((protected[.posixPermissions] as? Int ?? 0) & 0o777 == 0o700)
        try fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: isolated.path)
        #expect(throws: QuotaIssue.cliConfig) { try QuotaTraeAccount.loginHome(for: .traeX, root: root) }
        #expect(throws: QuotaIssue.unsupported) { try QuotaTraeAccount.loginHome(for: .codex, root: root) }
    }

    @Test("官方 stdio 只读取账号及额度，不刷新登录、不创建会话或发送模型请求")
    func command() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: directory) }
        let cli = directory.appendingPathComponent("traex")
        let body = """
            #!/usr/bin/python3
            import json,sys
            if sys.argv[1:] != ['app-server','--listen','stdio://']: sys.exit(41)
            expected = ['initialize','initialized','account/read','account/rateLimits/read']
            for index,line in enumerate(sys.stdin):
                request = json.loads(line)
                if index >= len(expected) or request.get('method') != expected[index]: sys.exit(42)
                method = request['method']
                if method == 'initialized': continue
                if method == 'account/read':
                    if request.get('params') != {'refreshToken':False}: sys.exit(43)
                    result = {'account':{'type':'trae','accountKind':'employee'}}
                elif method == 'account/rateLimits/read':
                    result = {'agentPlan':{'currentPeriod':{'quota':10000,'used':2500},'addonRemainingAfp':2000}}
                else: result = {}
                print(json.dumps({'id':request['id'],'result':result}),flush=True)
            """
        try Data(body.utf8).write(to: cli)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        let reading = try QuotaCLI.trae(cli, source: .traeX)
        #expect(reading.source == .traeX && reading.cycle?.percent == 75)
        #expect(reading.planAmounts?.supplemental == 2)
        let personal = body.replacingOccurrences(of: "'accountKind':'employee'", with: "'accountKind':'personal'")
        try Data(personal.utf8).write(to: cli)
        #expect(throws: QuotaIssue.accountMismatch) { try QuotaCLI.trae(cli, source: .traeX) }

        try Data("#!/usr/bin/python3\nimport time\ntime.sleep(5)\n".utf8).write(to: cli)
        #expect(throws: QuotaIssue.timeout) { try QuotaCLI.trae(cli, source: .traeX, timeout: 0.1) }
    }

    @Test("错误归为安全固定类型，不透传服务端诊断正文")
    func errors() {
        #expect(QuotaCLI.traeIssue(["code": 401, "message": "private details"]) == .signIn)
        #expect(QuotaCLI.traeIssue(["code": 403]) == .forbidden)
        #expect(QuotaCLI.traeIssue(["code": 429]) == .rateLimited)
        #expect(QuotaCLI.traeIssue(["code": -32601]) == .unsupported)
        #expect(QuotaCLI.traeIssue(["message": "network: private details"]) == .network)
        #expect(QuotaCLI.traeIssue(["message": "timed out: private details"]) == .timeout)
        #expect(QuotaCLI.traeIssue(["message": "sensitive server details"]) == .unavailable)
    }
}
