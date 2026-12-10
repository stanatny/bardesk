import Foundation

/// 读取完整发布目录；GitHub 按发布时间分页，不能把第一页或 Latest 当作最高语义版本。
enum ReleaseCatalogue {
    static let publishedFeedURL = URL(string: "https://raw.githubusercontent.com/stanatny/bardesk/update-feed/releases.json")!
    static let publishedFeedReferenceURL = URL(string: "https://github.com/stanatny/bardesk/commits/update-feed.atom")!
    typealias Loader = (URLRequest) async throws -> (Data, URLResponse)

    struct Failure: Error {
        let reason: UpdateFailure
        let detail: String
    }

    struct Loaded {
        let releases: [ReleaseInfo]
        let usedFallback: Bool
    }

    /// 两个来源都必须完整读取成功；主目录中已取得的部分页面不能混入备用目录。
    static func load(primaryURL: URL, fallbackURL: URL?, fetch: (URL) async throws -> [ReleaseInfo]) async throws -> Loaded {
        do {
            return Loaded(releases: try await fetch(primaryURL), usedFallback: false)
        } catch {
            let primaryError = error
            guard let fallbackURL, fallbackURL != primaryURL else { throw primaryError }
            do {
                return Loaded(releases: try await fetch(fallbackURL), usedFallback: true)
            } catch {
                // 保留主请求中可采取行动的原因，避免把限流说明抹成备用源的连接错误。
                throw primaryError
            }
        }
    }

    /// 分支原始文件会被 CDN 缓存；先读取可重新验证的提交引用，再取不可变提交中的目录。
    static func fetchPublishedFeed(from branchURL: URL, referenceURL: URL, current: SemVer, using load: Loader) async throws -> [ReleaseInfo] {
        guard branchURL == publishedFeedURL else {
            throw Failure(reason: .badResponse, detail: "unexpected published update feed")
        }
        var request = URLRequest(url: referenceURL)
        request.setValue("bardesk/\(current)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/atom+xml", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let (data, response) = try await load(request)
        guard let http = response as? HTTPURLResponse else {
            throw Failure(reason: .badResponse, detail: "no feed reference response")
        }
        guard http.statusCode == 200 else { throw httpFailure(response: http, data: data) }
        let commit = try FeedCommitReference.parse(data)
        // 仓库和路径由客户端固定；不跟随 Atom 内容中的任意链接。
        let immutable = URL(string: "https://raw.githubusercontent.com/stanatny/bardesk/\(commit)/releases.json")!
        return try await fetch(from: immutable, current: current, using: load)
    }

    static func fetch(from url: URL, current: SemVer, using load: Loader) async throws -> [ReleaseInfo] {
        var next: URL? = url
        var visited = Set<URL>()
        var releases: [ReleaseInfo] = []
        while let page = next {
            guard visited.insert(page).inserted, visited.count <= 100 else {
                throw Failure(reason: .badResponse, detail: "release pagination did not finish")
            }
            var request = URLRequest(url: page)
            request.setValue("bardesk/\(current)", forHTTPHeaderField: "User-Agent")
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            let (data, response) = try await load(request)
            guard let http = response as? HTTPURLResponse else {
                throw Failure(reason: .badResponse, detail: "no HTTP response")
            }
            guard http.statusCode == 200 else {
                throw httpFailure(response: http, data: data)
            }
            let decoder = JSONDecoder()
            // 保留单条响应，供旧版端到端演练与隔离的 API 覆盖使用。
            if let list = try? decoder.decode([ReleaseInfo].self, from: data) {
                releases.append(contentsOf: list)
            } else if let single = try? decoder.decode(ReleaseInfo.self, from: data) {
                releases.append(single)
            } else {
                throw Failure(reason: .badResponse, detail: "malformed release payload")
            }
            next = try nextPage(in: http, origin: url)
        }
        return releases
    }

    /// 403 不等同于限流：只有配额头或响应说明给出证据，才显示限流文案。
    static func httpFailure(response: HTTPURLResponse, data: Data, now: Date = Date()) -> Failure {
        let status = response.statusCode
        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let message = (body?["message"] as? String ?? "").lowercased()
        let rateLimited = status == 429 || (status == 403 && (
            response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0"
                || (message.contains("rate limit") && message.contains("exceeded"))
        ))
        if rateLimited {
            return Failure(reason: .rateLimited, detail: retryDelay(response: response, now: now).map { String(Int(ceil($0))) } ?? "")
        }
        if status == 403 { return Failure(reason: .accessDenied, detail: "HTTP 403") }
        return Failure(reason: .network, detail: "HTTP \(status)")
    }

    private static func retryDelay(response: HTTPURLResponse, now: Date) -> TimeInterval? {
        var delay: TimeInterval?
        if let retry = response.value(forHTTPHeaderField: "Retry-After") {
            if let seconds = Double(retry) {
                delay = seconds
            } else {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.timeZone = TimeZone(secondsFromGMT: 0)
                formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
                delay = formatter.date(from: retry)?.timeIntervalSince(now)
            }
        }
        if delay == nil, let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(Double.init) {
            delay = reset - now.timeIntervalSince1970
        }
        guard let delay, delay.isFinite, delay > 0 else { return nil }
        return min(delay, 86_400)
    }

    private static func nextPage(in response: HTTPURLResponse, origin: URL) throws -> URL? {
        guard let links = response.value(forHTTPHeaderField: "Link") else { return nil }
        for entry in links.split(separator: ",") {
            let parts = entry.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.dropFirst().contains(where: { $0 == "rel=\"next\"" || $0 == "rel=next" }) else { continue }
            guard let target = parts.first, target.hasPrefix("<"), target.hasSuffix(">"),
                  let url = URL(string: String(target.dropFirst().dropLast())),
                  url.scheme == origin.scheme, url.host == origin.host, url.port == origin.port,
                  url.path == origin.path, url.user == nil, url.password == nil else {
                throw Failure(reason: .badResponse, detail: "invalid release pagination link")
            }
            return url
        }
        return nil
    }
}

/// 只读取 Atom 根节点下第一条 entry 的提交 ID；不解析外部实体，也不接受部分响应。
private final class FeedCommitReference: NSObject, XMLParserDelegate {
    private static let atomNamespace = "http://www.w3.org/2005/Atom"
    private var depth = 0
    private var validRoot = false
    private var firstEntrySeen = false
    private var entryDepth: Int?
    private var idDepth: Int?
    private var entryID = ""

    static func parse(_ data: Data) throws -> String {
        guard data.count <= 1_048_576, let text = String(data: data, encoding: .utf8),
              !text.localizedCaseInsensitiveContains("<!DOCTYPE"),
              !text.localizedCaseInsensitiveContains("<!ENTITY") else {
            throw ReleaseCatalogue.Failure(reason: .badResponse, detail: "invalid update feed reference")
        }
        let delegate = FeedCommitReference()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), delegate.validRoot, delegate.firstEntrySeen else {
            throw ReleaseCatalogue.Failure(reason: .badResponse, detail: "malformed update feed reference")
        }
        let id = delegate.entryID.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "tag:github.com,2008:Grit::Commit/"
        guard id.hasPrefix(prefix) else {
            throw ReleaseCatalogue.Failure(reason: .badResponse, detail: "missing update feed commit")
        }
        let commit = String(id.dropFirst(prefix.count))
        guard commit.count == 40, commit.allSatisfy({ $0.isASCII && ($0.isNumber || ("a"..."f").contains(String($0))) }) else {
            throw ReleaseCatalogue.Failure(reason: .badResponse, detail: "invalid update feed commit")
        }
        return commit
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        depth += 1
        if depth == 1 {
            validRoot = elementName == "feed" && namespaceURI == Self.atomNamespace
        } else if validRoot, depth == 2, elementName == "entry", namespaceURI == Self.atomNamespace, !firstEntrySeen {
            firstEntrySeen = true
            entryDepth = depth
        } else if let entryDepth, depth == entryDepth + 1, elementName == "id", namespaceURI == Self.atomNamespace {
            idDepth = depth
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if idDepth != nil { entryID += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if depth == idDepth { idDepth = nil }
        if depth == entryDepth { entryDepth = nil }
        depth -= 1
    }
}
