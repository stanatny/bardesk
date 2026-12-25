import Foundation

/// 应用内直连只访问选中来源的只读端点。密钥只进入该请求的请求头。
enum QuotaAPI {
    private static let byteLimit = 256 * 1024

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func request(_ source: QuotaSource, key: String) throws -> URLRequest {
        let endpoint: String
        switch source {
        case .zai: endpoint = "https://api.z.ai/api/monitor/usage/quota/limit"
        case .moonshot: endpoint = "https://api.moonshot.cn/v1/users/me/balance"
        case .moonshotGlobal: endpoint = "https://api.moonshot.ai/v1/users/me/balance"
        case .mimoPlan: endpoint = "https://token-plan-cn.xiaomimimo.com/v1/platform/token_plan"
        case .mimo: endpoint = "https://api.xiaomimimo.com/v1/platform/balance"
        case .vercel: endpoint = "https://ai-gateway.vercel.sh/v1/credits"
        case .tavily: endpoint = "https://api.tavily.com/usage"
        case .elevenlabs: endpoint = "https://api.elevenlabs.io/v1/user/subscription"
        case .zhipu: endpoint = "https://open.bigmodel.cn/api/monitor/usage/quota/limit"
        case .minimax: endpoint = "https://api.minimax.cn/backend/account/token_plan/remains_percent"
        case .minimaxGlobal: endpoint = "https://api.minimax.io/backend/account/token_plan/remains_percent"
        case .deepseek: endpoint = "https://api.deepseek.com/user/balance"
        case .openrouter, .openrouterBudget: endpoint = "https://openrouter.ai/api/v1/key"
        case .huggingface: endpoint = "https://huggingface.co/api/spaces/zero-gpu/quota"
        default: throw QuotaIssue.unsupported
        }
        guard (1...4096).contains(key.utf8.count), key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw QuotaIssue.invalidKey
        }
        var request = URLRequest(url: URL(string: endpoint)!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        switch source {
        case .zhipu, .zai: request.setValue(key, forHTTPHeaderField: "Authorization")
        case .elevenlabs: request.setValue(key, forHTTPHeaderField: "xi-api-key")
        default: request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    static func read(_ source: QuotaSource, key: String) async throws -> QuotaReading {
        let query = try request(source, key: key)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            try Task.checkCancellation()
            let (bytes, response) = try await session.bytes(for: query)
            guard let http = response as? HTTPURLResponse, http.url == query.url else {
                throw QuotaIssue.invalidResponse
            }
            try checkStatus(http.statusCode)
            guard http.expectedContentLength <= byteLimit else { throw QuotaIssue.invalidResponse }
            // 不信任 Content-Length；分块和解压后的正文也受大小限制。
            var data = Data()
            for try await byte in bytes {
                guard data.count < byteLimit else { throw QuotaIssue.invalidResponse }
                data.append(byte)
            }
            try Task.checkCancellation()
            return try decode(data, source: source, now: Date())
        } catch let issue as QuotaIssue {
            throw issue
        } catch {
            // 不向上游透传可能携带请求上下文的网络错误。
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            if (error as? URLError)?.code == .timedOut { throw QuotaIssue.timeout }
            throw QuotaIssue.network
        }
    }

    static func checkStatus(_ status: Int) throws {
        switch status {
        case 200: return
        case 401: throw QuotaIssue.invalidKey
        case 403: throw QuotaIssue.forbidden
        case 408, 504: throw QuotaIssue.timeout
        case 429: throw QuotaIssue.rateLimited
        case 500...599: throw QuotaIssue.unavailable
        default: throw QuotaIssue.invalidResponse
        }
    }

    static func decode(_ data: Data, source: QuotaSource, now: Date) throws -> QuotaReading {
        guard data.count <= byteLimit else { throw QuotaIssue.invalidResponse }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        func parse<T: Decodable>(_ type: T.Type) throws -> T {
            guard let result = try? decoder.decode(type, from: data) else { throw QuotaIssue.invalidResponse }
            return result
        }
        var value = QuotaReading(source: source, fetchedAt: now)
        switch source {
        case .moonshot, .moonshotGlobal:
            return try QuotaChina.decode(data, source: source, now: now)
        case .vercel, .tavily, .elevenlabs:
            return try QuotaGlobal.decode(data, source: source, now: now)
        case .mimoPlan:
            let plan = try parse(MiMoPlan.self)
            let points = plan.quota
            guard plan.object == "token_plan", points.totalCredits > 0,
                  (0...points.totalCredits).contains(points.remainingCredits) else { throw QuotaIssue.invalidResponse }
            let end = try plan.period.endAt.map(MiMoPlan.parseEnd)
            value.cycle = QuotaWindow(percent: Double(points.remainingCredits) / Double(points.totalCredits) * 100,
                                      reset: end)
            value.remaining = points.remainingCredits
            value.limit = points.totalCredits
        case .mimo:
            let wallet = try parse(MiMoBalance.self)
            guard wallet.object == "balance", wallet.balanceInfos.count == 1,
                  let row = wallet.balanceInfos.first, ["CNY", "USD"].contains(row.currency)
            else { throw QuotaIssue.invalidResponse }
            // 总额包含可用授信，扣掉冻结资金才是还能消费的金额。
            let frozen = try amount(row.frozenBalance)
            let usable = try amount(row.totalAvailable) - frozen
            guard frozen >= 0, usable.isFinite else { throw QuotaIssue.invalidResponse }
            value.money = QuotaMoney(currency: row.currency, total: usable, available: wallet.isAvailable)
        case .openrouterBudget:
            let key = try parse(RouterBudget.self).data
            guard let limit = key.limit, let remaining = key.limitRemaining else { throw QuotaIssue.noBudget }
            guard limit >= 0, remaining <= limit else { throw QuotaIssue.invalidResponse }
            // 只看这把密钥的限额，忽略团队和工作区的其他预算。
            let reset = key.budgets?.first { $0.scope == "key_limit" }?.resetsAt
            value.money = QuotaMoney(currency: "USD", total: remaining, reset: try reset.map { raw in
                guard let date = QuotaDate.parse(raw) else { throw QuotaIssue.invalidResponse }
                return date
            })
        case .zhipu, .zai:
            // 智谱会在 HTTP 200 的正文内单独报告业务错误。
            let status = try parse(GLMStatus.self)
            try checkStatus(status.code)
            guard status.success else { throw QuotaIssue.unavailable }
            let limits = try parse(GLM.self).data.limits
            for row in limits where row.type == "TOKENS_LIMIT" || row.type == "CREDIT_LIMIT" {
                guard let used = row.percentage, (0...100).contains(used) else { continue }
                let reset = row.nextResetTime.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0 / 1000) : nil }
                let window = QuotaWindow(percent: 100 - used, reset: reset, approximate: true)
                switch (row.unit, row.number) {
                case (3, 5) where value.session == nil: value.session = window
                case (6, _) where value.week == nil: value.week = window
                default: continue
                }
            }
            guard value.session != nil || value.week != nil else { throw QuotaIssue.unavailable }
        case .minimax, .minimaxGlobal:
            let response = try parse(MiniMax.self)
            switch response.baseResp.statusCode {
            case 0: break
            case 1016: throw QuotaIssue.invalidKey
            case 1003: throw QuotaIssue.forbidden
            default: throw QuotaIssue.unavailable
            }
            // M Plan 和 Token Plan 共享 general 额度池，不能将不同模型的限额相加。
            guard let plan = response.modelRemains?.first(where: { $0.modelName == "general" }) else {
                throw QuotaIssue.unavailable
            }
            value.session = try plan.window(status: plan.currentIntervalStatus, used: plan.currentIntervalUsedPercent,
                                            end: plan.endTime)
            value.week = try plan.window(status: plan.currentWeeklyStatus, used: plan.currentWeeklyUsedPercent,
                                         end: plan.weeklyEndTime)
            guard value.session != nil || value.week != nil else { throw QuotaIssue.unavailable }
        case .deepseek:
            let wallet = try parse(Wallet.self)
            // 只显示首种支持的币种，不跨币种求和。
            guard let row = wallet.balanceInfos.first(where: { ["USD", "CNY"].contains($0.currency) }) else {
                throw QuotaIssue.invalidResponse
            }
            value.money = try QuotaMoney(currency: row.currency, total: amount(row.totalBalance),
                                         paid: row.toppedUpBalance.map(amount), granted: row.grantedBalance.map(amount),
                                         available: wallet.isAvailable)
        case .openrouter:
            guard let count = try parse(Router.self).data.freeModelDailyRequests else { throw QuotaIssue.unavailable }
            guard count.limit > 0, (0...count.limit).contains(count.remaining) else { throw QuotaIssue.invalidResponse }
            // 免费模型次数按 UTC 自然日重置，与用户时区及账户的余额无关。
            let reset = Date(timeIntervalSince1970: (floor(now.timeIntervalSince1970 / 86400) + 1) * 86400)
            value.daily = QuotaWindow(percent: Double(count.remaining) / Double(count.limit) * 100, reset: reset)
            value.remaining = count.remaining
            value.limit = count.limit
        case .huggingface:
            let gpu = try parse(ZeroGPU.self)
            guard gpu.base >= 1, (0...gpu.base).contains(gpu.current),
                  let limit = Int(exactly: floor(gpu.base)), let left = Int(exactly: floor(gpu.current)) else {
                throw QuotaIssue.invalidResponse
            }
            var reset: Date?
            if let raw = gpu.resetsAt {
                let format = Date.ISO8601FormatStyle(includingFractionalSeconds: raw.contains("."))
                guard let date = try? Date(raw, strategy: format), date.timeIntervalSince1970 > 0 else {
                    throw QuotaIssue.invalidResponse
                }
                reset = date
            }
            // 以剩余秒数的原始精度算比例，不把尚未触发的 24 小时周期推算成午夜重置。
            value.daily = QuotaWindow(percent: gpu.current / gpu.base * 100, reset: reset,
                                      inactive: reset == nil && gpu.current == gpu.base)
            value.remaining = left
            value.limit = limit
        default: throw QuotaIssue.unsupported
        }
        return value
    }

    static func amount(_ text: String) throws -> Decimal {
        guard text.utf8.count <= 38,
              text.range(of: #"\A-?[0-9]+(?:\.[0-9]+)?\z"#, options: .regularExpression) != nil,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), value.isFinite else {
            throw QuotaIssue.invalidResponse
        }
        return value
    }

    private struct MiMoPlan: Decodable {
        struct Points: Decodable { let totalCredits, remainingCredits: Int }
        struct Period: Decodable { let endAt: String? }
        let object: String
        let quota: Points
        let period: Period

        static func parseEnd(_ text: String) throws -> Date {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = TimeZone(secondsFromGMT: 0)
            format.dateFormat = "yyyy-MM-dd HH:mm:ss"
            guard text.utf8.count == 19, let date = format.date(from: text),
                  format.string(from: date) == text else { throw QuotaIssue.invalidResponse }
            return date
        }
    }

    private struct MiMoBalance: Decodable {
        struct Balance: Decodable { let currency, totalAvailable, frozenBalance: String }
        let object: String
        let balanceInfos: [Balance]
        let isAvailable: Bool
    }

    private struct RouterBudget: Decodable {
        struct Plan: Decodable {
            struct Budget: Decodable { let scope: String; let resetsAt: String? }
            let limit, limitRemaining: Decimal?
            let budgets: [Budget]?
        }
        let data: Plan
    }

    private struct GLMStatus: Decodable {
        let code: Int
        let success: Bool
    }

    private struct GLM: Decodable {
        struct Plan: Decodable {
            struct Limit: Decodable {
                let type: String?
                let unit, number: Int?
                let percentage, nextResetTime: Double?
            }
            let limits: [Limit]
        }
        let data: Plan
    }

    private struct MiniMax: Decodable {
        struct Response: Decodable { let statusCode: Int }
        let baseResp: Response
        let modelRemains: [Plan]?

        struct Plan: Decodable {
            let modelName: String
            let currentIntervalStatus, currentWeeklyStatus: Int?
            let currentIntervalUsedPercent, currentWeeklyUsedPercent: String?
            let endTime, weeklyEndTime: Int64?

            // 只使用服务端给出的重置时刻，不能把两种独立的窗口按当前时间重新起算。
            func window(status: Int?, used: String?, end: Int64?) throws -> QuotaWindow? {
                let remaining: Double
                switch status {
                case 3: return nil // 无此限制，例如 Scale 的 5 小时窗口。
                case nil where used == nil: return nil
                case 2: remaining = 0
                case 1:
                    guard let used, used.utf8.count <= 32,
                          used.wholeMatch(of: #/\d{1,3}(?:\.\d+)?%/#) != nil,
                          let percent = Double(used.dropLast()), (0...100).contains(percent) else {
                        throw QuotaIssue.invalidResponse
                    }
                    remaining = 100 - percent
                default: throw QuotaIssue.invalidResponse
                }
                let reset = end.flatMap { $0 > 0 ? Date(timeIntervalSince1970: Double($0) / 1000) : nil }
                return QuotaWindow(percent: remaining, reset: reset, inactive: remaining == 100 && end == 0)
            }
        }
    }

    private struct Wallet: Decodable {
        struct Balance: Decodable {
            let currency, totalBalance: String
            let toppedUpBalance, grantedBalance: String?
        }
        let isAvailable: Bool?
        let balanceInfos: [Balance]
    }

    private struct Router: Decodable {
        struct Account: Decodable {
            struct Counter: Decodable { let limit, remaining: Int }
            let freeModelDailyRequests: Counter?
        }
        let data: Account
    }

    private struct ZeroGPU: Decodable {
        let base, current: Double
        let resetsAt: String?
    }
}
