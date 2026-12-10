import Foundation

/// 读取完整发布目录；GitHub 按发布时间分页，不能把第一页或 Latest 当作最高语义版本。
enum ReleaseCatalogue {
    typealias Loader = (URLRequest) async throws -> (Data, URLResponse)

    struct Failure: Error {
        let reason: UpdateFailure
        let detail: String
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
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await load(request)
            guard let http = response as? HTTPURLResponse else {
                throw Failure(reason: .badResponse, detail: "no HTTP response")
            }
            guard http.statusCode == 200 else {
                throw Failure(reason: .network, detail: "HTTP \(http.statusCode)")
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
