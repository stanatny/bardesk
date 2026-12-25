import Foundation
import Testing
@testable import bardesk

@Suite("更新通道与最新发布选择")
struct UpdateChannelTests {
    private func release(_ tag: String, prerelease: Bool, draft: Bool = false, paired: Bool = true) -> ReleaseInfo {
        let version = SemVer(tag)!.description
        let filename = "bardesk-\(version)-macOS-arm64.zip"
        let archive = ReleaseInfo.Asset(name: filename, size: 100, browserDownloadURL: URL(string: "https://example.invalid/\(filename)")!)
        let checksum = ReleaseInfo.Asset(name: filename + ".sha256", size: 80, browserDownloadURL: URL(string: "https://example.invalid/\(filename).sha256")!)
        return ReleaseInfo(tagName: tag, draft: draft, prerelease: prerelease, body: "Notes for \(tag)", assets: paired ? [archive, checksum] : [archive])
    }

    private func selectedUpdate(_ releases: [ReleaseInfo], current: SemVer, includeAlpha: Bool = false) -> AvailableUpdate? {
        if case .available(let update) = ReleaseSelection.select(releases: releases, current: current, includeAlpha: includeAlpha) { return update }
        return nil
    }

    @Test("通道由版本决定，其他预发布类型不默认进入正式通道")
    func channels() {
        #expect(UpdateChannel(version: SemVer("0.2.0")!) == .stable)
        #expect(UpdateChannel(version: SemVer("0.2.0+build-alpha.1")!) == .stable)
        #expect(UpdateChannel(version: SemVer("0.2.1-alpha.1")!) == .alpha)
        #expect(SemVer("0.2.1-alpha.1+build-beta.1") == SemVer("0.2.1-alpha.1"))
        #expect(UpdateChannel(version: SemVer("0.2.1-beta.1")!) == nil)
        #expect(UpdateChannel(version: SemVer("0.2.1-alphabet.1")!) == nil)
        #expect(!VersionPolicy.shouldOffer(tag: "v0.3.0", draft: false, prerelease: false, current: SemVer("0.2.0-beta.1")))
    }

    @Test("Alpha 新版本按语义版本选择，不依赖列表顺序")
    func latestAlpha() throws {
        let releases = [
            release("v0.2.0-alpha.9", prerelease: true),
            release("v0.1.9", prerelease: false),
            release("v0.2.0-alpha.10", prerelease: true),
            release("v0.4.0-beta.1", prerelease: true),
            release("v0.4.0-alpha.1", prerelease: true, draft: true),
            release("v0.5.0-alpha.1", prerelease: false),
        ]
        let current = SemVer("0.2.0-alpha.1")!
        for catalogue in [releases, Array(releases.reversed())] {
            guard case .available(let update) = ReleaseSelection.select(releases: catalogue, current: current, includeAlpha: true) else {
                Issue.record("Expected a newer Alpha update")
                return
            }
            #expect(update.version == "0.2.0-alpha.10")
            #expect(update.notes == "Notes for v0.2.0-alpha.10")
            #expect(update.archive.name == "bardesk-0.2.0-alpha.10-macOS-arm64.zip")
        }
    }

    @Test("Alpha 可升级同核心版本的正式版，正式版优于该系列全部 Alpha")
    func alphaToStable() throws {
        let releases = [release("v0.2.1-alpha.4", prerelease: true),
                        release("v0.2.1", prerelease: false),
                        release("v0.2.0", prerelease: false)]
        for catalogue in [releases, Array(releases.reversed())] {
            let update = try #require(selectedUpdate(catalogue, current: SemVer("0.2.1-alpha.3")!))
            #expect(update.version == "0.2.1")
            #expect(update.notes == "Notes for v0.2.1")
            #expect(update.archive.name == "bardesk-0.2.1-macOS-arm64.zip")
            #expect(update.checksum.name == update.archive.name + ".sha256")
        }
    }

    @Test("Alpha 在有效 Alpha 与正式版中选择最高版本，不隐式降级到较旧正式版")
    func latestEligibleAlphaOrStable() throws {
        let current = SemVer("0.2.1-alpha.3")!
        #expect(ReleaseSelection.select(releases: [release("v0.2.0", prerelease: false)], current: current) == .upToDate)
        let releases = [release("v0.2.1", prerelease: false), release("v0.3.0-alpha.1", prerelease: true)]
        let update = try #require(selectedUpdate(releases, current: current, includeAlpha: true))
        #expect(update.version == "0.3.0-alpha.1")
        let stable = try #require(selectedUpdate(releases + [release("v0.3.0", prerelease: false)], current: current, includeAlpha: true))
        #expect(stable.version == "0.3.0")
    }

    @Test("Alpha 不接收正式版草稿、暂存正式版、误标 Alpha 或其他预发布类型")
    func alphaRejectsInvalidReleaseFlags() {
        let current = SemVer("0.2.1-alpha.3")!
        for invalid in [release("v0.2.1", prerelease: false, draft: true),
                        release("v0.3.0", prerelease: true),
                        release("v0.3.0-alpha.1", prerelease: false),
                        release("v0.3.0-beta.1", prerelease: true)] {
            #expect(ReleaseSelection.select(releases: [invalid], current: current, includeAlpha: true) == .upToDate)
        }
    }

    @Test("正式通道排除未标预发布的 Alpha、草稿和暂存正式版")
    func latestStable() {
        let releases = [
            release("v0.2.1", prerelease: false),
            release("v9.0.0-alpha.1", prerelease: true),
            release("v0.2.9-alpha.1", prerelease: false),
            release("v0.3.0", prerelease: true),
            release("v0.4.0", prerelease: false, draft: true),
            release("v0.2.2", prerelease: false),
        ]
        guard case .available(let update) = ReleaseSelection.select(releases: releases, current: SemVer("0.2.0")!) else {
            Issue.record("Expected the highest stable version")
            return
        }
        #expect(update.version == "0.2.2")
    }

    @Test("空列表、同版与旧版本不提示更新，其他通道不影响最新状态")
    func noNewerVersion() {
        let alpha = SemVer("0.2.0-alpha.10")!
        #expect(ReleaseSelection.select(releases: [], current: alpha, includeAlpha: true) == .upToDate)
        #expect(ReleaseSelection.select(releases: [
            release("v0.2.0-alpha.10", prerelease: true),
            release("v0.2.0-alpha.9", prerelease: true),
            release("v0.1.9", prerelease: false),
        ], current: alpha, includeAlpha: true) == .upToDate)
        #expect(ReleaseSelection.select(releases: [
            release("v0.2.0", prerelease: false),
            release("v0.1.9", prerelease: false),
            release("v0.3.0-alpha.1", prerelease: true),
        ], current: SemVer("0.2.0")!) == .upToDate)
    }

    @Test("最高版本缺附件时明确失败，不把旧包或已是最新当成结果")
    func incompleteLatestRelease() {
        #expect(ReleaseSelection.select(releases: [
            release("v0.2.0-alpha.2", prerelease: true),
            release("v0.2.0-alpha.3", prerelease: true, paired: false),
        ], current: SemVer("0.2.0-alpha.1")!, includeAlpha: true) == .missingAssets(version: "0.2.0-alpha.3"))
        #expect(ReleaseSelection.select(releases: [
            release("v0.2.1-alpha.4", prerelease: true),
            release("v0.2.1", prerelease: false, paired: false),
        ], current: SemVer("0.2.1-alpha.3")!) == .missingAssets(version: "0.2.1"))
        #expect(ReleaseSelection.select(releases: [
            release("v0.2.2", prerelease: false, paired: false),
        ], current: SemVer("0.2.1")!) == .missingAssets(version: "0.2.2"))
    }
}
