import Foundation

/// 默认只读复用日常 TraeX 员工账号；从浮屏发起的新登录始终使用独立目录。
enum QuotaTraeAccount {
    private static var accounts: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("bardesk/Accounts", isDirectory: true)
    }

    static func home(for source: QuotaSource, root: URL? = nil) -> URL? {
        guard let directory = directory(for: source, root: root ?? accounts) else { return nil }
        return FileManager.default.fileExists(atPath: directory.path) ? directory : nil
    }

    static func loginHome(for source: QuotaSource, root: URL? = nil) throws -> URL {
        guard let directory = directory(for: source, root: root ?? accounts) else { throw QuotaIssue.unsupported }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            let attributes = try fm.attributesOfItem(atPath: directory.path)
            guard attributes[.type] as? FileAttributeType == .typeDirectory,
                  let owner = attributes[.ownerAccountID] as? NSNumber, owner.uint32Value == getuid(),
                  let mode = attributes[.posixPermissions] as? Int, mode & 0o022 == 0 else {
                throw QuotaIssue.cliConfig
            }
            // 官方工具可能在未登录查询时先创建 0755 目录；写入登录前收紧当前用户的目录。
            if mode & 0o777 != 0o700 {
                try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            }
        } catch { throw QuotaIssue.cliConfig }
        return directory
    }

    private static func directory(for source: QuotaSource, root: URL) -> URL? {
        switch source {
        case .traeX: return root.appendingPathComponent("TraeX", isDirectory: true)
        default: return nil
        }
    }
}

extension QuotaCLI {
    /// 官方 app-server 只读取账号及额度，不创建会话，不发送模型请求，也不主动刷新登录。
    static func trae(_ executable: URL, source: QuotaSource, timeout: TimeInterval = 22) throws -> QuotaReading {
        guard source.isTrae else { throw QuotaIssue.unsupported }
        let process = try QuotaCLIProcess(executable, arguments: ["app-server", "--listen", "stdio://"],
                                          interactive: true, timeout: timeout,
                                          traeHome: QuotaTraeAccount.home(for: source))
        defer { process.stop() }

        func rpc(_ id: Int, _ method: String, _ params: Object = [:]) throws -> Object {
            try process.write(["id": id, "method": method, "params": params])
            while true {
                let response = try process.line()
                guard number(response["id"]) == Double(id), response["method"] == nil else { continue }
                if let error = response["error"] as? Object { throw traeIssue(error) }
                guard let result = response["result"] as? Object else { throw QuotaIssue.invalidResponse }
                return result
            }
        }

        _ = try rpc(1, "initialize", [
            "clientInfo": ["name": "bardesk", "title": "bardesk", "version": "1.0.0"],
            "capabilities": ["experimentalApi": true, "requestAttestation": false]
        ])
        try process.write(["method": "initialized", "params": Object()])
        try validateTraeAccount(rpc(2, "account/read", ["refreshToken": false]), source: source)
        return try decodeTrae(rpc(3, "account/rateLimits/read"), source: source)
    }

    static func validateTraeAccount(_ result: Object, source: QuotaSource) throws {
        guard source.isTrae else { throw QuotaIssue.unsupported }
        guard let account = result["account"] as? Object else { throw QuotaIssue.signIn }
        guard account["type"] as? String == "trae" else { throw QuotaIssue.accountMismatch }
        guard account["accountKind"] as? String == "employee" else { throw QuotaIssue.accountMismatch }
    }

    static func decodeTrae(_ result: Object, source: QuotaSource, now: Date = Date()) throws -> QuotaReading {
        var reading = QuotaReading(source: source, fetchedAt: now)
        switch source {
        case .traeX:
            guard let plan = result["agentPlan"] as? Object else { throw QuotaIssue.noQuota }
            let addon = try traeOptionalAmount(plan["addonRemainingAfp"]).map { $0 / 1000 }
            guard let period = plan["currentPeriod"] as? Object else {
                guard plan["currentPeriod"] == nil || plan["currentPeriod"] is NSNull else {
                    throw QuotaIssue.invalidResponse
                }
                guard let addon else { throw QuotaIssue.noQuota }
                reading.money = QuotaMoney(currency: "USD", total: addon)
                return reading
            }
            guard let total = try traeOptionalAmount(period["quota"]),
                  let used = try traeOptionalAmount(period["used"]) else { throw QuotaIssue.invalidResponse }
            var reset: Date?
            if let raw = period["resetsAt"], !(raw is NSNull) {
                guard let seconds = number(raw), seconds.rounded(.towardZero) == seconds,
                      (1...253_402_300_799).contains(seconds) else { throw QuotaIssue.invalidResponse }
                reset = Date(timeIntervalSince1970: seconds)
            }
            guard total > 0 else {
                guard total == 0, used == 0, let addon else { throw QuotaIssue.noQuota }
                reading.money = QuotaMoney(currency: "USD", total: addon)
                return reading
            }
            // AFP 是计量单位，1,000 AFP = 1 USD。补充余额不计入基础套餐的百分比。
            let fraction = NSDecimalNumber(decimal: max(0, total - used) / total).doubleValue
            reading.cycle = QuotaWindow(percent: fraction * 100, reset: reset)
            reading.planAmounts = QuotaPlanAmounts(currency: "USD", total: total / 1000,
                                                   used: used / 1000, supplemental: addon)
        default: throw QuotaIssue.unsupported
        }
        return reading
    }

    private static func traeOptionalAmount(_ value: Any?) throws -> Decimal? {
        guard let value, !(value is NSNull) else { return nil }
        guard let amount = number(value), amount >= 0,
              let number = value as? NSNumber,
              let decimal = Decimal(string: number.stringValue, locale: Locale(identifier: "en_US_POSIX")),
              !decimal.isNaN else { throw QuotaIssue.invalidResponse }
        return decimal
    }

    /// 只返回固定错误类型，不向日志或界面透传 CLI 的正文。
    static func traeIssue(_ error: Object) -> QuotaIssue {
        let code = number(error["code"])
        let message = (error["message"] as? String)?.lowercased() ?? ""
        if code == 401 || ["unauthorized", "not logged in", "sign in", "authentication required"].contains(where: message.contains) {
            return .signIn
        }
        if code == 403 || message.contains("forbidden") { return .forbidden }
        if code == 429 || message.contains("rate limit") { return .rateLimited }
        if code == -32601 { return .unsupported }
        if ["timed out", "timeout"].contains(where: message.contains) { return .timeout }
        if ["network", "connection", "connect", "dns", "offline"].contains(where: message.contains) { return .network }
        return .unavailable
    }
}
