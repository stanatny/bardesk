import Foundation
import Testing
@testable import bardesk

@Suite("接收 Alpha 版本的偏好")
struct AlphaChannelPolicyTests {
    private func release(_ version: String, alpha: Bool, complete: Bool = true) -> ReleaseInfo {
        let archive = "bardesk-\(version)-macOS-arm64.zip"
        let assets = [archive, archive + ".sha256"].map { name in
            ReleaseInfo.Asset(name: name, size: 100, browserDownloadURL: URL(string: "https://example.invalid/\(name)")!)
        }
        return ReleaseInfo(tagName: "v" + version, draft: false, prerelease: alpha,
                           body: nil, assets: complete ? assets : [])
    }

    @Test("正式版默认排除 Alpha，开启后选最高版本，同核心版本优先正式版")
    func stableOptIn() {
        let current = SemVer("0.2.4")!
        let alpha = release("0.2.6-alpha.1", alpha: true)
        let stable = release("0.2.5", alpha: false)
        let newerStable = release("0.2.6", alpha: false)
        let releases = [alpha, stable]
        let preferences: [Bool?] = [nil, false, true]
        for preference in preferences {
            guard case .available(let update) = ReleaseSelection.select(
                releases: releases, current: current, includeAlpha: preference
            ) else {
                Issue.record("Expected an eligible update")
                return
            }
            #expect(update.version == (preference == true ? "0.2.6-alpha.1" : "0.2.5"))
        }
        guard case .available(let update) = ReleaseSelection.select(
            releases: releases + [newerStable], current: current, includeAlpha: true
        ) else {
            Issue.record("Expected a stable update")
            return
        }
        #expect(update.version == "0.2.6")
    }

    @Test("已装 Alpha 且没有偏好时保留原行为，主动关闭后只可升到更高正式版")
    func alphaOptOut() {
        let current = SemVer("0.2.5-alpha.1")!
        let releases = [release("0.2.4", alpha: false), release("0.2.6-alpha.1", alpha: true)]
        guard case .available(let nextAlpha) = ReleaseSelection.select(releases: releases, current: current) else {
            Issue.record("Expected a newer Alpha update by default")
            return
        }
        #expect(nextAlpha.version == "0.2.6-alpha.1")
        #expect(ReleaseSelection.select(releases: releases, current: current, includeAlpha: false) == .upToDate)
        guard case .available(let update) = ReleaseSelection.select(
            releases: releases + [release("0.2.5", alpha: false)], current: current, includeAlpha: false
        ) else {
            Issue.record("Expected a stable update")
            return
        }
        #expect(update.version == "0.2.5")
    }

    @Test("允许 Alpha 仍排除旧版、草稿、错误标记及其他预发布类型")
    func rejectsInvalidCandidates() {
        let current = SemVer("0.2.4")!
        for (tag, draft, prerelease) in [
            ("v0.2.4-alpha.99", false, true), ("v0.2.5-alpha.1", true, true),
            ("v0.2.5-alpha.1", false, false), ("v0.2.5", false, true),
            ("v0.2.5-beta.1", false, true), ("v0.2.5-rc.1", false, true),
        ] {
            #expect(!VersionPolicy.shouldOffer(tag: tag, draft: draft, prerelease: prerelease,
                                               current: current, includeAlpha: true))
        }
    }

    @Test("仅在允许 Alpha 时才报告更高 Alpha 的附件缺失")
    func missingAssets() {
        let current = SemVer("0.2.4")!
        let releases = [release("0.2.5-alpha.1", alpha: true, complete: false)]
        #expect(ReleaseSelection.select(releases: releases, current: current, includeAlpha: false) == .upToDate)
        #expect(ReleaseSelection.select(releases: releases, current: current, includeAlpha: true)
                == .missingAssets(version: "0.2.5-alpha.1"))
    }
}
