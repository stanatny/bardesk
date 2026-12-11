import Foundation
import Testing
@testable import bardesk

@Suite("更新检查的 HTTP 拒绝反馈")
struct UpdateHTTPFailureTests {
    private let url = URL(string: "https://example.invalid/releases")!

    @Test("普通 403 明确为访问拒绝，不能未经证实就称为限流")
    func denied() async throws {
        do {
            _ = try await ReleaseCatalogue.fetch(from: url, current: SemVer("0.2.1-alpha.1")!) { request in
                (Data(#"{"message":"Forbidden"}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: [:])!)
            }
            Issue.record("403 was accepted")
        } catch let failure as ReleaseCatalogue.Failure {
            #expect(failure.reason.rawValue == "accessDenied")
        }
    }

    @Test("限流 403 使用响应证据和等待时间")
    func limited() async throws {
        do {
            _ = try await ReleaseCatalogue.fetch(from: url, current: SemVer("0.2.1-alpha.1")!) { request in
                (Data(#"{"message":"API rate limit exceeded"}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil,
                       headerFields: ["X-RateLimit-Remaining": "0", "Retry-After": "120"])!)
            }
            Issue.record("rate limit was accepted")
        } catch let failure as ReleaseCatalogue.Failure {
            #expect(failure.reason.rawValue == "rateLimited")
            #expect(failure.detail == "120")
        }
    }
}

@Suite("完整备用更新目录")
struct UpdateSourceFallbackTests {
    private let primary = URL(string: "https://api.example.invalid/releases")!
    private let fallback = URL(string: "https://raw.example.invalid/releases.json")!
    private let current = SemVer("0.2.1-alpha.1")!

    @Test("主目录 403 后备用目录使用相同规则，Alpha 可升级正式版")
    func deniedUsesFallback() async throws {
        let pages = FeedPages([
            primary.absoluteString: (Data(#"{"message":"Forbidden"}"#.utf8), 403, [:]),
            fallback.absoluteString: (try releases([("0.2.1-alpha.2", true), ("0.2.1", false)]), 200, [:]),
        ])
        let loaded = try await ReleaseCatalogue.load(primaryURL: primary, fallbackURL: fallback) { url in
            try await ReleaseCatalogue.fetch(from: url, current: current, using: pages.load)
        }
        #expect(loaded.usedFallback)
        guard case .available(let update) = ReleaseSelection.select(releases: loaded.releases, current: current) else {
            Issue.record("fallback did not offer the stable release"); return
        }
        #expect(update.version == "0.2.1")
        #expect(await pages.paths == [primary.absoluteString, fallback.absoluteString])
        #expect(await pages.requestsBypassCaches)
    }

    @Test("主目录后续页失败时，已读部分不污染备用目录")
    func partialPrimaryDiscarded() async throws {
        let second = URL(string: "https://api.example.invalid/releases?page=2")!
        let pages = FeedPages([
            primary.absoluteString: (try releases([("9.0.0-alpha.1", true)]), 200, ["Link": "<\(second)>; rel=\"next\""]),
            second.absoluteString: (Data(), 503, [:]),
            fallback.absoluteString: (try releases([("0.2.1-alpha.2", true)]), 200, [:]),
        ])
        let loaded = try await ReleaseCatalogue.load(primaryURL: primary, fallbackURL: fallback) { url in
            try await ReleaseCatalogue.fetch(from: url, current: current, using: pages.load)
        }
        #expect(loaded.usedFallback)
        #expect(loaded.releases.map(\.tagName) == ["v0.2.1-alpha.2"])
        #expect(await pages.paths == [primary.absoluteString, second.absoluteString, fallback.absoluteString])
    }

    @Test("主目录成功不读备用源，主备都失败保留有意义的主错误")
    func successfulPrimaryAndDoubleFailure() async throws {
        let good = FeedPages([primary.absoluteString: (try releases([]), 200, [:])])
        let loaded = try await ReleaseCatalogue.load(primaryURL: primary, fallbackURL: fallback) { url in
            try await ReleaseCatalogue.fetch(from: url, current: current, using: good.load)
        }
        #expect(!loaded.usedFallback && loaded.releases.isEmpty)
        #expect(await good.paths == [primary.absoluteString])
        let bad = FeedPages([
            primary.absoluteString: (Data(), 403, ["X-RateLimit-Remaining": "0", "Retry-After": "120"]),
            fallback.absoluteString: (Data("broken feed".utf8), 200, [:]),
        ])
        do {
            _ = try await ReleaseCatalogue.load(primaryURL: primary, fallbackURL: fallback) { url in
                try await ReleaseCatalogue.fetch(from: url, current: current, using: bad.load)
            }
            Issue.record("invalid sources were accepted")
        } catch let failure as ReleaseCatalogue.Failure {
            #expect(failure.reason == .rateLimited && failure.detail == "120")
        }
    }

    @Test("403 的消息证据、429 和重试日期分别得到准确反馈")
    func rateLimitEvidence() throws {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let reset = HTTPURLResponse(url: primary, statusCode: 403, httpVersion: nil,
                                    headerFields: ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "2000000180"])!
        let resetFailure = ReleaseCatalogue.httpFailure(response: reset, data: Data(), now: now)
        #expect(resetFailure.reason == .rateLimited && resetFailure.detail == "180")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
        let limited = HTTPURLResponse(url: primary, statusCode: 429, httpVersion: nil,
                                      headerFields: ["Retry-After": formatter.string(from: now.addingTimeInterval(120))])!
        let limitedFailure = ReleaseCatalogue.httpFailure(response: limited, data: Data(), now: now)
        #expect(limitedFailure.reason == .rateLimited && limitedFailure.detail == "120")
        let response = HTTPURLResponse(url: primary, statusCode: 403, httpVersion: nil, headerFields: [:])!
        #expect(ReleaseCatalogue.httpFailure(response: response, data: Data(#"{"message":"You have exceeded a secondary rate limit"}"#.utf8)).reason == .rateLimited)
        #expect(UpdateFailure.text(.accessDenied, detail: "HTTP 403", table: L10nTable(lang: .en)).contains("network and proxy"))
        #expect(UpdateFailure.text(.rateLimited, detail: "120", table: L10nTable(lang: .zhHans)).contains("2 分钟"))
    }

    private func releases(_ versions: [(String, Bool)]) throws -> Data {
        let records = versions.map { version, pre -> [String: Any] in
            let name = "bardesk-\(version)-macOS-arm64.zip"
            return ["tag_name": "v" + version, "draft": false, "prerelease": pre,
                    "assets": [name, name + ".sha256"].map { ["name": $0, "size": 10, "browser_download_url": "https://example.invalid/\($0)"] }]
        }
        return try JSONSerialization.data(withJSONObject: records)
    }
}

private actor FeedPages {
    typealias Page = (Data, Int, [String: String])
    let pages: [String: Page]
    private(set) var paths: [String] = []
    private(set) var requestsBypassCaches = true
    init(_ pages: [String: Page]) { self.pages = pages }
    func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = request.url!
        paths.append(url.absoluteString)
        requestsBypassCaches = requestsBypassCaches && request.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData
            && request.value(forHTTPHeaderField: "Cache-Control") == "no-cache"
        let response = try #require(pages[url.absoluteString], "Unexpected extra request")
        return (response.0, HTTPURLResponse(url: url, statusCode: response.1, httpVersion: nil, headerFields: response.2)!)
    }
}

@Suite("更新器备用源配置和状态", .serialized)
@MainActor
struct UpdateFallbackFlowTests {
    @Test("默认启用线上目录；本地 API 演练保持隔离，显式配置可覆盖")
    func sourceConfiguration() {
        #expect(ReleaseUpdater.configuredFallbackURL(environment: [:]) == ReleaseUpdater.defaultFeedURL)
        #expect(ReleaseUpdater.configuredFallbackURL(environment: ["BARDESK_UPDATE_API_URL": "http://127.0.0.1/releases"]) == nil)
        #expect(ReleaseUpdater.configuredFallbackURL(environment: ["BARDESK_UPDATE_FEED_URL": ""]) == nil)
        #expect(ReleaseUpdater.configuredFallbackURL(environment: ["BARDESK_UPDATE_API_URL": "http://127.0.0.1/releases", "BARDESK_UPDATE_FEED_URL": "http://127.0.0.1/feed"]) == URL(string: "http://127.0.0.1/feed"))
    }

    @Test("备用目录成功时更新器结束检查，不下载或遗留失败状态")
    func updaterUsesFeed() async throws {
        let primary = URL(string: "https://api.example.invalid/releases")!
        let fallback = URL(string: "https://raw.example.invalid/releases.json")!
        var calls: [URL] = []
        let updater = ReleaseUpdater(apiURL: primary, currentVersion: SemVer("0.2.1-alpha.1"), fallbackURL: fallback, releaseLoader: { url in
            calls.append(url)
            if url == primary { throw ReleaseCatalogue.Failure(reason: .accessDenied, detail: "HTTP 403") }
            return []
        })
        updater.checkNow()
        let deadline = ContinuousClock.now + .seconds(2)
        while updater.lastChecked == nil, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(updater.state == .upToDate(version: "0.2.1-alpha.1"))
        #expect(updater.lastCheckFailure == nil)
        #expect(calls == [primary, fallback])
    }
}
