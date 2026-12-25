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

    private func release(_ version: String) -> ReleaseInfo {
        let name = "bardesk-\(version)-macOS-arm64.zip"
        return ReleaseInfo(tagName: "v" + version, draft: false, prerelease: version.contains("-alpha."),
                           body: version, assets: [name, name + ".sha256"].map {
                               .init(name: $0, size: 10, browserDownloadURL: url)
                           })
    }

    @Test("正式版和 Alpha 默认关闭，显式偏好跨启动与版本保留，不改变自动检查设置")
    func alphaPreferencePersists() throws {
        let name = "bardesk.tests.alpha.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: "app.autoCheckUpdates")
        func launch(_ version: String) -> ReleaseUpdater {
            ReleaseUpdater(apiURL: url, currentVersion: SemVer(version), defaults: defaults, releaseLoader: { _ in
                Issue.record("Changing the preference should not start a request")
                return []
            })
        }
        let stable = launch("0.2.4")
        #expect(!stable.includeAlphaUpdates)
        #expect(!launch("0.2.5-alpha.1").includeAlphaUpdates)
        #expect(launch("0.2.5").alphaPreference == nil)
        stable.setIncludeAlphaUpdates(true)
        #expect(stable.state == .idle)
        #expect(launch("0.2.4").includeAlphaUpdates)
        let alpha = launch("0.2.5-alpha.1")
        #expect(alpha.alphaPreference == true)
        alpha.setIncludeAlphaUpdates(false)
        #expect(!launch("0.2.5-alpha.1").includeAlphaUpdates)
        #expect(launch("0.2.5").alphaPreference == false)
        #expect(!defaults.bool(forKey: "app.autoCheckUpdates"))
    }

    @Test("Alpha 手动和自动检查时只有勾选后才提示 Alpha，取消时立即恢复正式版",
          arguments: [false, true], [false, true])
    func alphaOptInCheck(manual: Bool, useFallback: Bool) async throws {
        let fallback = URL(string: "https://example.invalid/feed")!
        let releases = [release("0.2.8-alpha.1"), release("0.2.6"), release("0.2.7")]
        var calls: [URL] = []
        let updater = ReleaseUpdater(apiURL: url, currentVersion: SemVer("0.2.6-alpha.6"),
                                     fallbackURL: fallback, releaseLoader: { page in
            calls.append(page)
            if useFallback && page != fallback { throw URLError(.badServerResponse) }
            return releases
        }, canInstall: { true })
        if manual { updater.checkNow() } else { updater.checkAutomatically() }
        try await finished(updater)
        #expect(updater.displayedUpdate?.version == "0.2.7")
        updater.setIncludeAlphaUpdates(true)
        #expect(updater.displayedUpdate?.version == "0.2.8-alpha.1")
        updater.setIncludeAlphaUpdates(false)
        #expect(updater.displayedUpdate?.version == "0.2.7")
        #expect(calls == (useFallback ? [url, fallback] : [url]))
    }

    @Test("正式版切换偏好后立即换候选，主目录失败时复用同一次备用目录结果")
    func refilterFallback() async throws {
        let fallback = URL(string: "https://example.invalid/feed")!
        let releases = [release("0.2.5"), release("0.2.6-alpha.1")]
        var calls: [URL] = []
        let updater = ReleaseUpdater(apiURL: url, currentVersion: SemVer("0.2.4"), fallbackURL: fallback, releaseLoader: { page in
            calls.append(page)
            if page != fallback { throw URLError(.badServerResponse) }
            return releases
        }, canInstall: { true })
        updater.checkNow()
        try await finished(updater)
        let checked = updater.lastChecked
        #expect(updater.state.available?.version == "0.2.5")
        updater.setIncludeAlphaUpdates(true)
        #expect(updater.displayedUpdate?.version == "0.2.6-alpha.1")
        updater.setIncludeAlphaUpdates(false)
        #expect(updater.displayedUpdate?.version == "0.2.5")
        #expect(updater.lastChecked == checked)
        #expect(calls == [url, fallback])
    }

    @Test("目录请求期间开启 Alpha，收到结果时按新偏好筛选，关闭后移除只读位置的提示")
    func changeWhileChecking() async throws {
        let gate = CheckGate()
        let alpha = release("0.2.5-alpha.1")
        let updater = ReleaseUpdater(apiURL: url, currentVersion: SemVer("0.2.4"), releaseLoader: { _ in
            _ = await gate.load()
            return [alpha]
        }, canInstall: { false })
        updater.checkAutomatically()
        try await gate.waitForRequest()
        updater.setIncludeAlphaUpdates(true)
        await gate.finish()
        try await finished(updater)
        guard case .needsInstallableLocation(let candidate) = updater.state else {
            Issue.record("Expected a read-only Alpha offer")
            return
        }
        #expect(candidate.version == "0.2.5-alpha.1")
        updater.setIncludeAlphaUpdates(false)
        #expect(updater.state == .upToDate(version: "0.2.4"))
        #expect(updater.displayedUpdate == nil)
        #expect(await gate.calls == 1)
    }

    @Test("取消 Alpha 后网络错误不能恢复旧候选", arguments: [true, false])
    func failureAfterOptOut(duringCheck: Bool) async throws {
        let alpha = release("0.2.5-alpha.1")
        let gate = CheckGate()
        var fail = false
        let updater = ReleaseUpdater(apiURL: url, currentVersion: SemVer("0.2.4"), releaseLoader: { _ in
            if fail {
                _ = await gate.load()
                throw URLError(.notConnectedToInternet)
            }
            return [alpha]
        }, canInstall: { true })
        updater.setIncludeAlphaUpdates(true)
        updater.checkAutomatically()
        try await finished(updater)
        #expect(updater.state.available?.version == "0.2.5-alpha.1")
        let first = updater.lastChecked
        fail = true
        updater.checkAutomatically()
        try await gate.waitForRequest()
        if duringCheck { updater.setIncludeAlphaUpdates(false) }
        await gate.finish()
        try await finished(updater, after: first)
        if !duringCheck {
            #expect(updater.state.available?.version == "0.2.5-alpha.1")
            updater.setIncludeAlphaUpdates(false)
        }
        #expect(updater.lastCheckFailure?.failure == .network)
        updater.downloadAndInstall()
        #expect(updater.displayedUpdate == nil)
        guard case .failed(.network, _) = updater.state else {
            Issue.record("Expected failure without any Alpha candidate")
            return
        }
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
