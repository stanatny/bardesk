import Foundation
import Testing
@testable import bardesk

@Suite("备用目录使用不可变提交")
struct PublishedFeedReferenceTests {
    private let branch = URL(string: "https://raw.githubusercontent.com/stanatny/bardesk/update-feed/releases.json")!
    private let reference = URL(string: "https://github.com/stanatny/bardesk/commits/update-feed.atom")!
    private let sha = String(repeating: "a", count: 40)

    @Test("即使分支原始文件是旧缓存，也先解析最新提交并只取提交固定目录")
    func resolvesFreshCommit() async throws {
        let pinned = URL(string: "https://raw.githubusercontent.com/stanatny/bardesk/\(sha)/releases.json")!
        let pages = PublishedPages([
            branch.absoluteString: (try release("0.2.1-alpha.2"), [:]),
            reference.absoluteString: (atom(id: "tag:github.com,2008:Grit::Commit/" + sha), [:]),
            pinned.absoluteString: (try release("0.2.1-alpha.3"), [:]),
        ])
        let releases = try await ReleaseCatalogue.fetchPublishedFeed(from: branch, referenceURL: reference,
                                  current: SemVer("0.2.1-alpha.2")!, using: pages.load)
        #expect(releases.map(\.tagName) == ["v0.2.1-alpha.3"])
        #expect(await pages.requests == [reference.absoluteString, pinned.absoluteString])
        #expect(await pages.cacheHeadersValid)
    }

    @Test("空引用、非法首条 ID、部分 XML 和实体声明都不能退回旧分支缓存")
    func invalidReferencesFail() async throws {
        let badReferences = [
            Data(#"<feed xmlns="http://www.w3.org/2005/Atom"></feed>"#.utf8),
            atom(id: "https://elsewhere.invalid/" + sha),
            atom(id: "tag:github.com,2008:Grit::Commit/short"),
            Data(String(decoding: atom(id: "tag:github.com,2008:Grit::Commit/" + sha), as: UTF8.self).replacingOccurrences(of: "</feed>", with: "").utf8),
            Data(#"<!DOCTYPE feed [<!ENTITY remote SYSTEM "https://elsewhere.invalid/data">]><feed xmlns="http://www.w3.org/2005/Atom"><entry><id>&remote;</id></entry></feed>"#.utf8),
        ]
        for data in badReferences {
            let pages = PublishedPages([
                reference.absoluteString: (data, [:]),
                branch.absoluteString: (try release("0.2.1-alpha.2"), [:]),
            ])
            do {
                _ = try await ReleaseCatalogue.fetchPublishedFeed(from: branch, referenceURL: reference,
                                      current: SemVer("0.2.1-alpha.2")!, using: pages.load)
                Issue.record("Invalid reference was accepted")
            } catch let failure as ReleaseCatalogue.Failure {
                #expect(failure.reason == .badResponse)
                #expect(await pages.requests == [reference.absoluteString])
            }
        }
    }

    @Test("引用解析失败仍保留主 API 限流原因，不声称旧目录已是最新")
    func referenceFailureKeepsPrimaryError() async throws {
        let primary = URL(string: "https://api.example.invalid/releases")!
        let pages = PublishedPages([
            primary.absoluteString: (Data(), ["status": "403", "X-RateLimit-Remaining": "0", "Retry-After": "120"]),
            reference.absoluteString: (Data("invalid XML".utf8), [:]),
        ])
        do {
            _ = try await ReleaseCatalogue.load(primaryURL: primary, fallbackURL: branch) { url in
                if url == branch {
                    return try await ReleaseCatalogue.fetchPublishedFeed(from: branch, referenceURL: reference,
                                         current: SemVer("0.2.1-alpha.2")!, using: pages.load)
                }
                return try await ReleaseCatalogue.fetch(from: url, current: SemVer("0.2.1-alpha.2")!, using: pages.load)
            }
            Issue.record("Failed reference was accepted")
        } catch let failure as ReleaseCatalogue.Failure {
            #expect(failure.reason == .rateLimited && failure.detail == "120")
            #expect(await pages.requests == [primary.absoluteString, reference.absoluteString])
        }
    }

    private func atom(id: String) -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom"><id>repository</id>
        <entry><id>\(id)</id></entry><entry><id>tag:github.com,2008:Grit::Commit/\(String(repeating: "b", count: 40))</id></entry>
        </feed>
        """.utf8)
    }

    private func release(_ version: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: [["tag_name": "v" + version, "draft": false, "prerelease": true, "assets": []]])
    }
}

private actor PublishedPages {
    typealias Page = (Data, [String: String])
    let pages: [String: Page]
    private(set) var requests: [String] = []
    private(set) var cacheHeadersValid = true
    init(_ pages: [String: Page]) { self.pages = pages }
    func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = request.url!
        requests.append(url.absoluteString)
        let expectedAccept = url.path.hasSuffix(".atom") ? "application/atom+xml" : "application/vnd.github+json"
        cacheHeadersValid = cacheHeadersValid && request.value(forHTTPHeaderField: "Cache-Control") == "no-cache"
            && request.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData
            && request.value(forHTTPHeaderField: "Accept") == expectedAccept
        let page = try #require(pages[url.absoluteString], "Unexpected feed request")
        return (page.0, HTTPURLResponse(url: url, statusCode: Int(page.1["status"] ?? "200")!, httpVersion: nil, headerFields: page.1)!)
    }
}
