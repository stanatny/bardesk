import Foundation
import Testing
@testable import bardesk

@Suite("发布目录分页")
struct ReleaseCatalogueTests {
    private let origin = URL(string: "https://example.invalid/releases?per_page=100")!
    private let current = SemVer("0.2.0-alpha.1")!

    @Test("跨页找可接收的最高版本，Alpha 可发现后续页面的正式版")
    func allPages() async throws {
        let next = "https://example.invalid/releases?per_page=100&page=2"
        let catalogue = CataloguePages([
            origin.absoluteString: page([release("v0.1.9", pre: false), release("v0.2.0-alpha.9")], next: next),
            next: page([release("v0.2.0-alpha.10"), release("v0.2.0-alpha.2"), release("v0.2.0", pre: false)]),
        ])
        let releases = try await ReleaseCatalogue.fetch(from: origin, current: current, using: catalogue.load)
        let update = try #require(ReleaseSelection.select(releases: releases, current: current).update)
        #expect(update.version == "0.2.0")
        #expect(await catalogue.paths.count == 2)
        #expect(await catalogue.headersValid)
    }

    @Test("后续页失败，整次检查失败，不能把部分目录当作已是最新")
    func laterFailure() async throws {
        let next = "https://example.invalid/releases?page=2"
        let catalogue = CataloguePages([origin.absoluteString: page([], next: next), next: page([], status: 503)])
        do {
            _ = try await ReleaseCatalogue.fetch(from: origin, current: current, using: catalogue.load)
            Issue.record("partial catalogue was accepted")
        } catch let failure as ReleaseCatalogue.Failure {
            #expect(failure.reason == .network)
            #expect(failure.detail == "HTTP 503")
        }
    }

    @Test("分页循环与越域分页明确失败，不发出额外请求")
    func invalidPagination() async throws {
        for next in [origin.absoluteString, "https://elsewhere.invalid/releases?page=2"] {
            let catalogue = CataloguePages([origin.absoluteString: page([], next: next)])
            do {
                _ = try await ReleaseCatalogue.fetch(from: origin, current: current, using: catalogue.load)
                Issue.record("invalid pagination was accepted")
            } catch let failure as ReleaseCatalogue.Failure {
                #expect(failure.reason == .badResponse)
                #expect(await catalogue.paths.count == 1)
            }
        }
    }

    @Test("单条演练响应可用，损坏响应不可伪装成无更新")
    func responseValidation() async throws {
        let fixture = release("v0.2.0-alpha.2")
        let data = try JSONSerialization.data(withJSONObject: fixture)
        let catalogue = CataloguePages([origin.absoluteString: (data, 200, [:])])
        let releases = try await ReleaseCatalogue.fetch(from: origin, current: current, using: catalogue.load)
        #expect(releases.count == 1)
        let malformed = CataloguePages([origin.absoluteString: (Data("{}".utf8), 200, [:])])
        do {
            _ = try await ReleaseCatalogue.fetch(from: origin, current: current, using: malformed.load)
            Issue.record("malformed release was accepted")
        } catch let failure as ReleaseCatalogue.Failure {
            #expect(failure.reason == .badResponse)
        }
    }

    private func release(_ tag: String, pre: Bool = true) -> [String: Any] {
        let version = String(tag.dropFirst())
        let name = "bardesk-\(version)-macOS-arm64.zip"
        return ["tag_name": tag, "draft": false, "prerelease": pre,
                "assets": [name, name + ".sha256"].map {
                    ["name": $0, "size": 10, "browser_download_url": "https://example.invalid/\($0)"]
                }]
    }

    private func page(_ releases: [[String: Any]], next: String? = nil, status: Int = 200) -> CataloguePages.Page {
        (try! JSONSerialization.data(withJSONObject: releases), status, next.map { ["Link": "<\($0)>; rel=\"next\""] } ?? [:])
    }
}

private actor CataloguePages {
    typealias Page = (Data, Int, [String: String])
    let pages: [String: Page]
    private(set) var paths: [String] = []
    private(set) var headersValid = true
    init(_ pages: [String: Page]) { self.pages = pages }
    func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = request.url!
        paths.append(url.absoluteString)
        headersValid = headersValid && request.value(forHTTPHeaderField: "User-Agent") == "bardesk/0.2.0-alpha.1"
            && request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json"
        let page = pages[url.absoluteString]!
        return (page.0, HTTPURLResponse(url: url, statusCode: page.1, httpVersion: nil, headerFields: page.2)!)
    }
}

private extension ReleaseSelection {
    var update: AvailableUpdate? {
        if case .available(let update) = self { return update }
        return nil
    }
}
