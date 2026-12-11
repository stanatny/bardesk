import Foundation
import Testing
@testable import bardesk

/// 手动入口的回归：即使没有新版或版本不可读，也必须打开结果窗口。
@Suite("手动更新反馈", .serialized)
@MainActor
struct UpdateFeedbackTests {
    @Test("点击检查立即请求打开结果窗口")
    func manualCheckOpensWindow() {
        let updater = ReleaseUpdater(apiURL: URL(string: "https://example.invalid/releases")!, currentVersion: nil)
        let requests = WindowRequests()
        let token = NotificationCenter.default.addObserver(forName: .bardeskShowUpdateWindow, object: updater, queue: nil) { _ in
            requests.record()
        }
        defer { NotificationCenter.default.removeObserver(token) }
        updater.checkNow()
        #expect(requests.count == 1)
        #expect(updater.state == .failed(.notWritable, "not running from an app bundle"))
    }
}

private final class WindowRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func record() { lock.lock(); defer { lock.unlock() }; value += 1 }
    var count: Int { lock.lock(); defer { lock.unlock() }; return value }
}

@Suite("检查状态与静默后台", .serialized)
@MainActor
struct UpdateCheckFlowTests {
    private let url = URL(string: "https://example.invalid/releases")!

    @Test("后台没有新版不打开窗口，结果显示已安装版本")
    func automaticIsQuiet() async throws {
        let updater = ReleaseUpdater(apiURL: url, currentVersion: SemVer("0.2.0"), releaseLoader: { _ in [] })
        let requests = WindowRequests()
        let token = NotificationCenter.default.addObserver(forName: .bardeskShowUpdateWindow, object: updater, queue: nil) { _ in requests.record() }
        defer { NotificationCenter.default.removeObserver(token) }
        updater.checkAutomatically()
        try await finished(updater)
        #expect(updater.state == .upToDate(version: "0.2.0"))
        #expect(requests.count == 0)
    }

    @Test("手动检查立即显示进度，重复点击复用检查")
    func manualJoinsInFlight() async throws {
        let gate = CheckGate()
        let updater = ReleaseUpdater(apiURL: url, currentVersion: SemVer("0.2.0"), releaseLoader: { _ in await gate.load() })
        updater.checkNow()
        #expect(updater.state == .checking)
        updater.checkNow()
        try await gate.waitForRequest()
        #expect(await gate.calls == 1)
        await gate.finish()
        try await finished(updater)
        #expect(updater.state == .upToDate(version: "0.2.0"))
    }

    @Test("Alpha 手动发现正式版后等待用户确认，当前安装仍为 Alpha")
    func alphaWaitsForStableInstallConfirmation() async throws {
        let release = ReleaseInfo(tagName: "v0.2.1", draft: false, prerelease: false, body: "Stable release", assets: [
            .init(name: "bardesk-0.2.1-macOS-arm64.zip", size: 10, browserDownloadURL: url),
            .init(name: "bardesk-0.2.1-macOS-arm64.zip.sha256", size: 10, browserDownloadURL: url),
        ])
        let updater = ReleaseUpdater(apiURL: url, currentVersion: SemVer("0.2.1-alpha.3"), releaseLoader: { _ in [release] }, canInstall: { true })
        updater.checkNow()
        try await finished(updater)
        #expect(updater.state.available?.version == "0.2.1")
        #expect(updater.displayedUpdate?.notes == "Stable release")
        #expect(updater.currentVersion == SemVer("0.2.1-alpha.3"))
        #expect(!updater.state.isBusy)
        #expect(updater.lastCheckFailure == nil)
    }

    @Test("检查失败保留已知候选，同时明确记录失败供窗口显示")
    func failureKeepsCandidate() async throws {
        let release = ReleaseInfo(tagName: "v0.2.1", draft: false, prerelease: false, body: "Fixes", assets: [
            .init(name: "bardesk-0.2.1-macOS-arm64.zip", size: 10, browserDownloadURL: url),
            .init(name: "bardesk-0.2.1-macOS-arm64.zip.sha256", size: 10, browserDownloadURL: url),
        ])
        var fail = false
        let updater = ReleaseUpdater(apiURL: url, currentVersion: SemVer("0.2.0"), releaseLoader: { _ in
            if fail { throw URLError(.notConnectedToInternet) }
            return [release]
        })
        updater.checkNow()
        try await finished(updater)
        #expect(updater.state.available?.version == "0.2.1")
        fail = true
        let first = updater.lastChecked
        updater.checkNow()
        try await finished(updater, after: first)
        #expect(updater.state.available?.version == "0.2.1")
        #expect(updater.lastCheckFailure?.failure == .network)
    }

    @Test("不支持的预发布通道明确失败，不发网络请求")
    func unknownChannel() {
        let updater = ReleaseUpdater(apiURL: url, currentVersion: SemVer("0.3.0-beta.1"), releaseLoader: { _ in
            Issue.record("unsupported channel fetched releases")
            return []
        })
        updater.checkNow()
        #expect(updater.state == .failed(.badResponse, "unsupported update channel"))
    }

    @Test("安装失败后，迟到的目录结果不能抹掉失败提示")
    func lateCheckPreservesInstallFailure() async throws {
        let gate = CheckGate()
        let file = URL(fileURLWithPath: "/nonexistent-bardesk-regression/asset.zip")
        let release = ReleaseInfo(tagName: "v0.2.1", draft: false, prerelease: false, body: "Fixes", assets: [
            .init(name: "bardesk-0.2.1-macOS-arm64.zip", size: 10, browserDownloadURL: file),
            .init(name: "bardesk-0.2.1-macOS-arm64.zip.sha256", size: 10, browserDownloadURL: file),
        ])
        var calls = 0
        let updater = ReleaseUpdater(apiURL: url, currentVersion: SemVer("0.2.0"), releaseLoader: { _ in
            calls += 1
            if calls == 1 { return [release] }
            return await gate.load()
        }, canInstall: { true })
        updater.checkAutomatically()
        try await finished(updater)
        #expect(updater.state.available?.version == "0.2.1")
        updater.checkAutomatically()
        try await gate.waitForRequest()
        updater.downloadAndInstall()
        let deadline = ContinuousClock.now + .seconds(2)
        while updater.state.isBusy, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        guard case .failed = updater.state else { Issue.record("fixture download did not fail"); await gate.finish(); return }
        let failure = updater.state
        await gate.finish()
        // 让目录完成任务与主 actor 回调都经过调度。
        try await Task.sleep(for: .milliseconds(50))
        #expect(updater.state == failure)
    }

    private func finished(_ updater: ReleaseUpdater, after previous: Date? = nil) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while (updater.lastChecked == nil || updater.lastChecked == previous), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(updater.lastChecked != nil && updater.lastChecked != previous)
        #expect(updater.state != .checking)
    }
}

private actor CheckGate {
    private(set) var calls = 0
    private var continuations: [CheckedContinuation<[ReleaseInfo], Never>] = []
    func load() async -> [ReleaseInfo] {
        calls += 1
        return await withCheckedContinuation { continuations.append($0) }
    }
    func waitForRequest() async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while calls == 0, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(calls > 0)
    }
    func finish() {
        let waiting = continuations
        continuations.removeAll()
        for continuation in waiting { continuation.resume(returning: []) }
    }
}
