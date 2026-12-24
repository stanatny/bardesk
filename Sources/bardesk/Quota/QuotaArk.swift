import Foundation

extension QuotaCLI {
    /// 限定所选个人套餐，避免默认模式探测所有企业席位和共享池。
    static func ark(_ executable: URL, source: QuotaSource) throws -> QuotaReading {
        let product = try arkProduct(source)
        let process = try QuotaCLIProcess(executable, arguments: ["usage", "plan", "--product", product, "--format", "json"])
        defer { process.stop() }
        let result = try process.finish()
        guard result.status == 0 else {
            // 只在失败后区分未登录和服务异常。不显示或记录 CLI 的诊断正文。
            let check = try QuotaCLIProcess(executable, arguments: ["auth", "whoami", "--format", "json"], timeout: 6)
            defer { check.stop() }
            let status = try check.finish()
            if let identity = try? JSONDecoder().decode(ArkIdentity.self, from: status.data), !identity.loggedIn {
                throw QuotaIssue.signIn
            }
            throw QuotaIssue.unavailable
        }
        return try decodeArk(result.data, source: source)
    }

    private static func arkProduct(_ source: QuotaSource) throws -> String {
        switch source {
        case .arkAgent: return "agent-plan"
        case .arkCoding: return "coding-plan"
        default: throw QuotaIssue.unsupported
        }
    }

    static func decodeArk(_ data: Data, source: QuotaSource) throws -> QuotaReading {
        let product = try arkProduct(source)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let snapshot = try? decoder.decode(ArkSnapshot.self, from: data) else {
            throw QuotaIssue.invalidResponse
        }
        if snapshot.viewer?.authMethod == "none" { throw QuotaIssue.signIn }
        guard let items = snapshot.items else { throw QuotaIssue.invalidResponse }
        let plans = items.filter { $0.product == product && $0.edition == "personal" }
        guard !plans.isEmpty else { throw QuotaIssue.noQuota }
        guard plans.count == 1, let plan = plans.first else { throw QuotaIssue.invalidResponse }
        if let error = plan.error, !error.isEmpty {
            if error.localizedCaseInsensitiveContains("AccessDenied") { throw QuotaIssue.forbidden }
            throw QuotaIssue.unavailable
        }
        guard let subscribed = plan.subscribed else { throw QuotaIssue.invalidResponse }
        guard subscribed else { throw QuotaIssue.noQuota }
        let short = source == .arkAgent ? "5h" : "session"
        var reading = QuotaReading(source: source, fetchedAt: Date())
        var seen = Set<String>()
        for period in plan.periods ?? [] where [short, "weekly", "monthly"].contains(period.label) {
            guard seen.insert(period.label).inserted, let used = period.percent, (0...100).contains(used) else {
                throw QuotaIssue.invalidResponse
            }
            // 两个套餐都返回已用百分比，Coding Plan 不返回已用和总量的绝对值。
            let reset = date(period.resetAt)
            guard period.resetAt == nil || reset != nil else { throw QuotaIssue.invalidResponse }
            let window = QuotaWindow(percent: 100 - used, reset: reset, inactive: reset == nil && used == 0)
            switch period.label {
            case short: reading.session = window
            case "weekly": reading.week = window
            case "monthly": reading.monthTotal = window
            default: break
            }
        }
        guard reading.primaryWindow != nil else { throw QuotaIssue.invalidResponse }
        return reading
    }

    private struct ArkIdentity: Decodable {
        let loggedIn: Bool
        enum CodingKeys: String, CodingKey { case loggedIn = "logged_in" }
    }

    /// 省略账号、用户名、项目和席位等与仪表盘无关的字段。
    private struct ArkSnapshot: Decodable {
        struct Viewer: Decodable { let authMethod: String? }
        struct Plan: Decodable {
            struct Period: Decodable {
                let label: String
                let percent: Double?
                let resetAt: String?
            }
            let product, edition: String
            let subscribed: Bool?
            let error: String?
            let periods: [Period]?
        }
        let viewer: Viewer?
        let items: [Plan]?
    }
}
