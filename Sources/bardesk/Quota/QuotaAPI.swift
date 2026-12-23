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
        case .zhipu: endpoint = "https://open.bigmodel.cn/api/monitor/usage/quota/limit"
        case .deepseek: endpoint = "https://api.deepseek.com/user/balance"
        case .openrouter: endpoint = "https://openrouter.ai/api/v1/key"
        case .huggingface: endpoint = "https://huggingface.co/api/spaces/zero-gpu/quota"
        default: throw QuotaIssue.unsupported
        }
        guard (1...4096).contains(key.utf8.count), key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw QuotaIssue.invalidKey
        }
        var request = URLRequest(url: URL(string: endpoint)!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(source == .zhipu ? key : "Bearer \(key)", forHTTPHeaderField: "Authorization")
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
        case .zhipu:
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
                case (6, 1) where value.week == nil: value.week = window
                default: continue
                }
            }
            guard value.session != nil || value.week != nil else { throw QuotaIssue.unavailable }
        case .deepseek:
            let wallet = try parse(Wallet.self)
            // 与本地快照一致，只显示首种支持的币种，不跨币种求和。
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

    private static func amount(_ text: String) throws -> Decimal {
        guard text.utf8.count <= 38,
              text.range(of: #"\A-?[0-9]+(?:\.[0-9]+)?\z"#, options: .regularExpression) != nil,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), value.isFinite else {
            throw QuotaIssue.invalidResponse
        }
        return value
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
