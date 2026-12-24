import Foundation

extension QuotaCLI {
    /// 仅执行 Copilot SDK 的协议握手、登录检查和账号查询，不创建会话，不发提示词。
    static func copilot(_ executable: URL) throws -> QuotaReading {
        let process = try QuotaCLIProcess(executable, arguments: ["--headless", "--no-auto-update", "--stdio"],
                                          interactive: true)
        defer { process.stop() }

        func rpc(_ id: Int, _ method: String) throws -> Object {
            try process.write(["jsonrpc": "2.0", "id": id, "method": method, "params": Object()], framed: true)
            while true {
                let response = try process.frame()
                guard response["jsonrpc"] as? String == "2.0" else { throw QuotaIssue.invalidResponse }
                guard number(response["id"]) == Double(id), response["method"] == nil else { continue }
                if let error = response["error"] as? Object {
                    let message = (error["message"] as? String)?.lowercased() ?? ""
                    // 和官方 SDK 一致，仅在旧版明确未实现 connect 时改用 ping 握手。
                    if method == "connect", number(error["code"]) == -32601 || message == "unhandled method connect" {
                        return try rpc(4, "ping")
                    }
                    if ["unauthorized", "not logged in", "not authenticated", "sign in", "401"]
                        .contains(where: message.contains) { throw QuotaIssue.signIn }
                    if message.contains("403") { throw QuotaIssue.forbidden }
                    if message.contains("429") { throw QuotaIssue.rateLimited }
                    throw QuotaIssue.unavailable
                }
                guard let result = response["result"] as? Object else { throw QuotaIssue.invalidResponse }
                return result
            }
        }

        guard number(try rpc(1, "connect")["protocolVersion"]) == 4 else { throw QuotaIssue.invalidResponse }
        guard let authenticated = try rpc(2, "auth.getStatus")["isAuthenticated"] as? NSNumber,
              CFGetTypeID(authenticated) == CFBooleanGetTypeID() else { throw QuotaIssue.invalidResponse }
        guard authenticated.boolValue else { throw QuotaIssue.signIn }
        return try decodeCopilot(rpc(3, "account.getQuota"))
    }

    /// GitHub Copilot Premium 月度权益。聊天、补全、Microsoft 365 及无限量权益不可替代该数值。
    static func decodeCopilot(_ result: Object) throws -> QuotaReading {
        let key = "premium_interactions"
        let details = result["details"] as? Object
        if let details, details["provider"] as? String != "copilot" { throw QuotaIssue.noQuota }
        let meters = result["meters"] as? [Object] ?? []
        let meter = meters.first { $0["id"] as? String == key }
        let snapshots = details?["snapshots"] as? Object ?? result["quotaSnapshots"] as? Object
        let snapshot = snapshots?[key] as? Object
        let percent: Double?
        let reset: Date?
        if let meter {
            guard meter["unlimited"] as? Bool == false,
                  meter["windowDuration"] == nil || meter["windowDuration"] as? String == "P1M" else {
                throw QuotaIssue.noQuota
            }
            percent = number(meter["percentRemaining"])
            reset = date(meter["resetsAt"])
        } else if let snapshot {
            guard snapshot["isUnlimitedEntitlement"] as? Bool != true,
                  let entitlement = number(snapshot["entitlementRequests"]), entitlement > 0 else {
                throw QuotaIssue.noQuota
            }
            percent = number(snapshot["remainingPercentage"])
            if let ms = number(snapshot["resetDateEpochMs"]), ms > 0,
               snapshot["resetDateEstimated"] as? Bool != true {
                reset = Date(timeIntervalSince1970: ms / 1000)
            } else {
                reset = date(snapshot["resetDate"])
            }
        } else {
            throw QuotaIssue.noQuota
        }
        guard let percent, (0...100).contains(percent) else { throw QuotaIssue.invalidResponse }
        return QuotaReading(source: .copilot, fetchedAt: Date(), monthTotal: QuotaWindow(percent: percent, reset: reset))
    }
}
