import Foundation

extension QuotaCLI {
    /// Kimi 的 --json 会为本次子进程创建一次性本地令牌，不读取用户登录文件。
    static func kimi(_ executable: URL) throws -> QuotaReading {
        let marker = "bardesk-" + UUID().uuidString
        let process = try QuotaCLIProcess(executable, arguments: [
            "web", "--json", "--no-open", "--host", "127.0.0.1", "--port", "0",
            "--log-level", "silent", "--web-title", marker
        ], timeout: 12)
        defer { process.stop() }
        let ready = try process.line()
        let port = try kimiPort(ready)
        guard let token = ready["token"] as? String, (1...4096).contains(token.utf8.count),
              token.utf8.allSatisfy({ (33...126).contains($0) }) else { throw QuotaIssue.invalidResponse }

        func get(_ route: String, timeout: TimeInterval) throws -> Object {
            guard process.running else { throw QuotaIssue.unavailable }
            var url = URLComponents()
            url.scheme = "http"
            url.host = "127.0.0.1"
            url.port = port
            url.path = "/api/v1/" + route
            guard let endpoint = url.url else { throw QuotaIssue.invalidResponse }
            var request = URLRequest(url: endpoint)
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let response = try KimiLoopback().get(request, timeout: timeout)
            guard process.running else { throw QuotaIssue.unavailable }
            return try kimiEnvelope(json(response))
        }

        let meta = try get("meta", timeout: 3)
        guard meta["web_title"] as? String == marker, meta["dangerous_bypass_auth"] as? Bool == false else {
            throw QuotaIssue.invalidResponse
        }
        return try decodeKimi(get("oauth/usage", timeout: 15))
    }

    static func kimiPort(_ ready: Object) throws -> Int {
        guard let origin = ready["origin"] as? String, let parts = URLComponents(string: origin),
              let port = parts.port, (1...65535).contains(port),
              origin == "http://127.0.0.1:" + String(port) else { throw QuotaIssue.invalidResponse }
        return port
    }

    static func kimiEnvelope(_ response: Object) throws -> Object {
        if let code = number(response["code"]), [401, 403].contains(code) { throw QuotaIssue.signIn }
        guard number(response["code"]) == 0, let data = response["data"] as? Object else {
            throw QuotaIssue.invalidResponse
        }
        return data
    }

    static func decodeKimi(_ data: Object) throws -> QuotaReading {
        guard data["kind"] as? String == "ok" else {
            switch number(data["status"]) {
            case 401, 403: throw QuotaIssue.signIn
            case 408, 504: throw QuotaIssue.timeout
            case 429: throw QuotaIssue.rateLimited
            default:
                if data["kind"] == nil { throw QuotaIssue.invalidResponse }
                throw QuotaIssue.unavailable
            }
        }
        guard let quota = data["quota"] as? Object, let usage = quota["usages"] as? Object else {
            throw QuotaIssue.invalidResponse
        }
        func window(_ key: String) -> QuotaWindow? {
            guard let row = usage[key] as? Object, let used = number(row["usedRatio"]), used >= 0 else { return nil }
            return QuotaWindow(percent: max(0, 100 - used * 100), reset: date(row["resetAt"]))
        }
        let reading = QuotaReading(
            source: .kimi, fetchedAt: Date(), session: window("limit5h"), week: window("limit7d"),
            monthTotal: window("monthTotal"), monthCode: window("monthCode")
        )
        guard reading.primaryWindow != nil else {
            throw QuotaIssue.invalidResponse
        }
        return reading
    }
}

/// 每次仅发出一个本机请求。串行委托收集有限响应，完成回调通过信号量交还给后台查询线程。
private final class KimiLoopback: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let done = DispatchSemaphore(value: 0)
    private var bytes = Data()
    private var issue: QuotaIssue?

    func get(_ request: URLRequest, timeout: TimeInterval) throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.connectionProxyDictionary = ["HTTPEnable": false, "HTTPSEnable": false, "SOCKSEnable": false,
                                            "ProxyAutoConfigEnable": false, "ProxyAutoDiscoveryEnable": false]
        config.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        session.dataTask(with: request).resume()
        guard done.wait(timeout: .now() + timeout) == .success else { throw QuotaIssue.timeout }
        if let issue { throw issue }
        return bytes
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard bytes.count + data.count <= 256 * 1024 else {
            issue = .invalidResponse
            dataTask.cancel()
            return
        }
        bytes.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        defer { done.signal() }
        guard issue == nil else { return }
        if let error {
            issue = (error as? URLError)?.code == .timedOut ? .timeout : .network
            return
        }
        switch (task.response as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 401, 403: issue = .signIn
        case 408, 504: issue = .timeout
        case 429: issue = .rateLimited
        case 500, 502, 503: issue = .unavailable
        default: issue = .invalidResponse
        }
    }
}
