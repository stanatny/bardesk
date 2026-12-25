import AppKit
import Combine
import Foundation

/// 更新流程的界面状态
enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate(version: String)
    case available(AvailableUpdate)
    case downloading(received: Int64, total: Int64)
    case verifying
    case installing
    /// 当前运行位置不可写（只读卷，或直接运行构建产物）：先装进「应用程序」再更新
    case needsInstallableLocation(AvailableUpdate)
    case failed(UpdateFailure, String)

    /// 当前可安装的更新（包括因位置不可写而暂时装不了的）
    var available: AvailableUpdate? {
        switch self {
        case .available(let update), .needsInstallableLocation(let update): return update
        default: return nil
        }
    }

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .verifying, .installing: return true
        default: return false
        }
    }

    /// 检查失败后的状态：之前已有更新在提示就保持它（一次网络波动不能把提示擦掉），否则才是失败态
    static func afterFailedCheck(previous shown: UpdateState?, failure: UpdateFailure, message: String) -> UpdateState {
        guard let shown, shown.available != nil else { return .failed(failure, message) }
        return shown
    }

    /// 检查结果回来时要不要改状态：已有更新在提示时后台检查不置 `.checking`，
    /// 用户可能在检查返回前就点了下载，这时以安装流程为准
    static func acceptsCheckResult(in current: UpdateState) -> Bool {
        switch current {
        case .downloading, .verifying, .installing: return false
        default: return true
        }
    }
}

/// 按安装版本和用户选择检查更新：对接仓库自己的 GitHub Releases（zip + sha256），不引入任何三方更新框架。
/// 启动 10 秒后与之后每 6 小时静默检查；手动检查显示结果窗口。发现新版本时更新菜单栏状态，
/// 不发任何系统通知。
@MainActor
final class ReleaseUpdater: NSObject, ObservableObject {
    static let shared = ReleaseUpdater()

    static let defaultAPIURL = URL(string: "https://api.github.com/repos/stanatny/bardesk/releases?per_page=100")!
    static let defaultFeedURL = ReleaseCatalogue.publishedFeedURL
    static let defaultFeedReferenceURL = ReleaseCatalogue.publishedFeedReferenceURL
    static let initialDelay: TimeInterval = 10
    static let repeatInterval: TimeInterval = 6 * 60 * 60

    private static let alphaKey = "app.includeAlphaUpdates"
    private let defaults: UserDefaults?
    // 未操作过的 Alpha 安装延续原来的更新方式，切回正式版时仍默认关闭。
    @Published private(set) var alphaPreference: Bool?
    var includeAlphaUpdates: Bool {
        alphaPreference ?? (currentVersion.flatMap(UpdateChannel.init(version:)) == .alpha)
    }

    @Published private(set) var state: UpdateState = .idle
    /// 只保留最近一次完整目录对应的两个结果，切换时无需重新联网。
    private var selections: (stable: ReleaseSelection, withAlpha: ReleaseSelection)?
    @Published private(set) var lastChecked: Date?
    /// 最近一次检查失败的原因。已有更新时保持候选，原因供结果窗口与偏好页显示。
    @Published private(set) var lastCheckFailure: (failure: UpdateFailure, message: String)?
    /// 一次检查正在进行；已有更新在提示时自动检查不改状态，靠它防止重复发起
    private var checkInFlight = false
    /// 开始安装会使旧目录请求失效，迟到的结果不能覆盖安装失败或新的检查。
    private var checkGeneration = 0
    /// 自动检查的代次：重新安排或关闭时加一，之前排好的首次检查发现代次变了就不再执行
    private var scheduleGeneration = 0

    let apiURL: URL
    let fallbackURL: URL?
    /// 当前运行的版本；直接运行构建产物（没有 Info.plist）时为 nil，此时跳过检查
    let currentVersion: SemVer?

    /// 下载用的会话；初始化要用到 self（代理），所以在 super.init 之后创建
    private var session: URLSession!
    private var timer: DispatchSourceTimer?
    private var pending: AvailableUpdate?
    /// 安装过程仍展示同一版本的说明，不因状态进入下载阶段而丢失。
    var displayedUpdate: AvailableUpdate? { state.available ?? pending }
    private let releaseLoader: ((URL) async throws -> [ReleaseInfo])?
    private let canInstall: () -> Bool
    private var workDirectory: URL?
    private var checksumFile: URL?
    private let autoInstall: Bool
    private let showWindowOnUpdate: Bool
    private let reopenMode: String
    private let injectedFault: String
    /// 演练用：缩短自动检查的间隔（秒），用来验证定时检查遇到断网时的表现；正常运行时不设置
    private let debugRepeatInterval: TimeInterval?

    private enum Kind {
        static let checksum = "checksum"
        static let archive = "archive"
    }

    private override convenience init() {
        let env = ProcessInfo.processInfo.environment
        self.init(
            apiURL: env["BARDESK_UPDATE_API_URL"].flatMap(URL.init(string:)) ?? Self.defaultAPIURL,
            currentVersion: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(SemVer.init),
            fallbackURL: Self.configuredFallbackURL(environment: env),
            environment: env, defaults: BardeskDefaults.standard
        )
    }

    /// 注入版本与目录读取器，回归测试不访问真实 GitHub 或用户设置。
    init(apiURL: URL, currentVersion: SemVer?, fallbackURL: URL? = nil, environment env: [String: String] = [:],
         defaults: UserDefaults? = nil, releaseLoader: ((URL) async throws -> [ReleaseInfo])? = nil,
         canInstall: @escaping () -> Bool = { UpdateInstaller.isInstallableLocation(UpdateInstaller.runningAppBundle()) }) {
        self.defaults = defaults
        self.alphaPreference = defaults?.object(forKey: Self.alphaKey) as? Bool
        self.apiURL = apiURL
        self.fallbackURL = fallbackURL
        self.currentVersion = currentVersion
        self.releaseLoader = releaseLoader
        self.canInstall = canInstall
        // 以下四个开关只用于演练更新流程，正常运行时都不设置
        autoInstall = env["BARDESK_UPDATE_AUTO_INSTALL"] == "1"
        showWindowOnUpdate = env["BARDESK_UPDATE_SHOW_WINDOW"] == "1"
        reopenMode = env["BARDESK_UPDATE_REOPEN"] == "exec" ? "exec" : "open"
        let fault = env["BARDESK_UPDATE_FAULT"] ?? ""
        injectedFault = ["swap", "post-swap"].contains(fault) ? fault : ""
        debugRepeatInterval = env["BARDESK_UPDATE_REPEAT"].flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 600
        configuration.waitsForConnectivity = false
        super.init()
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    /// 本地 API 演练默认不碰线上备用源；显式提供备用地址时才同时演练。
    static func configuredFallbackURL(environment: [String: String]) -> URL? {
        if let override = environment["BARDESK_UPDATE_FEED_URL"] {
            return override.isEmpty ? nil : URL(string: override)
        }
        return environment["BARDESK_UPDATE_API_URL"] == nil ? defaultFeedURL : nil
    }

    /// 启动后的静默检查：`initialDelay` 秒后一次，之后每 6 小时一次
    func startAutomaticChecks(enabled: Bool) {
        scheduleGeneration += 1
        timer?.cancel()
        timer = nil
        guard enabled else {
            Log.info("update auto-check disabled in preferences")
            return
        }
        let debugManual = ProcessInfo.processInfo.environment["BARDESK_UPDATE_MANUAL"] == "1"
        let debugNow = debugManual || ProcessInfo.processInfo.environment["BARDESK_UPDATE_NOW"] == "1"
        let first = debugNow ? 1.0 : Self.initialDelay
        let generation = scheduleGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + first) { [weak self] in
            // 这 10 秒里关掉了自动检查，或者重新安排过：这一次不再执行
            guard let self, generation == self.scheduleGeneration else { return }
            if debugManual { self.checkNow() }
            else { self.checkAutomatically(reason: debugNow ? "debug-startup" : "startup") }
        }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        let repeatEvery = debugRepeatInterval ?? Self.repeatInterval
        timer.schedule(deadline: .now() + first + repeatEvery, repeating: repeatEvery, leeway: .seconds(60))
        timer.setEventHandler { [weak self] in self?.checkAutomatically(reason: "schedule") }
        timer.resume()
        self.timer = timer
        Log.info("update auto-check scheduled first=\(Int(first))s every=\(Int(Self.repeatInterval / 60))min host=\(apiURL.host ?? "-") current=\(currentVersion.map(String.init(describing:)) ?? "unknown")")
    }

    /// 两个入口共用此处。检查中的响应按最新偏好处理，用户已确认的安装则不可中途切换。
    func setIncludeAlphaUpdates(_ enabled: Bool) {
        guard enabled != includeAlphaUpdates, UpdateState.acceptsCheckResult(in: state) else { return }
        defaults?.set(enabled, forKey: Self.alphaKey)
        alphaPreference = enabled
        pending = nil
        if checkInFlight {
            state = .checking
        } else if let selections, let currentVersion {
            applySelection(enabled ? selections.withAlpha : selections.stable, current: currentVersion, shown: nil)
        } else if state.available != nil, eligiblePrevious(state) == nil {
            // 目录不可用时撤下不符合偏好的旧提示，保留最近检查失败的原因。
            state = lastCheckFailure.map { .failed($0.failure, $0.message) } ?? .idle
        }
    }

    /// 用户主动检查（菜单栏 / 偏好设置）
    func checkNow() {
        // 先打开窗口：已有检查或安装在进行时也让用户看到当前状态，不重复请求。
        NotificationCenter.default.post(name: .bardeskShowUpdateWindow, object: self)
        if checkInFlight, !state.isBusy { state = .checking }
        check(reason: "manual")
    }

    func checkAutomatically(reason: String = "schedule") {
        check(reason: reason)
    }

    func downloadAndInstall() {
        guard case .available(let update) = state else { return }
        checkGeneration += 1
        checkInFlight = false
        pending = update
        let work = FileManager.default.temporaryDirectory.appending(path: "bardesk-update-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        } catch {
            Log.warn("update download could not start: \(error.localizedDescription)")
            state = .failed(.installer, "cannot create work directory")
            return
        }
        workDirectory = work
        checksumFile = nil
        state = .downloading(received: 0, total: Int64(update.archive.size))
        Log.info("update download started version=\(update.version) size=\(update.archive.size)B")
        // 先取校验和（几百字节），再下更新包
        startDownload(update.checksum.browserDownloadURL, kind: Kind.checksum, work: work)
    }

    private func startDownload(_ url: URL, kind: String, work: URL) {
        let task = session.downloadTask(with: url)
        task.taskDescription = "\(kind)|\(work.path)"
        task.resume()
    }

    // MARK: - 检查

    private func check(reason: String) {
        guard !checkInFlight, !state.isBusy else { return }
        guard let currentVersion else {
            Log.info("update check skipped: version unknown (not running from an app bundle)")
            if reason == "manual" {
                state = .failed(.notWritable, "not running from an app bundle")
            }
            return
        }
        guard let channel = UpdateChannel(version: currentVersion) else {
            lastCheckFailure = (.badResponse, "unsupported update channel")
            state = .failed(.badResponse, "unsupported update channel")
            return
        }
        // 自动检查保留已知更新；手动检查显示进度，失败后恢复候选并单独显示原因。
        pending = nil
        let shown = state.available != nil ? state : nil
        if shown == nil || reason == "manual" { state = .checking }
        if reason == "manual" { lastCheckFailure = nil }
        checkInFlight = true
        checkGeneration += 1
        let generation = checkGeneration
        Log.info("update check started reason=\(reason) channel=\(channel) includeAlpha=\(includeAlphaUpdates) current=\(currentVersion)")
        Task { [weak self] in
            guard let self else { return }
            do {
                let loaded = try await ReleaseCatalogue.load(primaryURL: self.apiURL, fallbackURL: self.fallbackURL) { url in
                    if let releaseLoader = self.releaseLoader {
                        return try await releaseLoader(url)
                    }
                    if url == Self.defaultFeedURL {
                        return try await ReleaseCatalogue.fetchPublishedFeed(from: url, referenceURL: Self.defaultFeedReferenceURL,
                                                                             current: currentVersion) {
                            try await self.session.data(for: $0)
                        }
                    }
                    return try await ReleaseCatalogue.fetch(from: url, current: currentVersion) {
                        try await self.session.data(for: $0)
                    }
                }
                guard generation == self.checkGeneration else { return }
                if loaded.usedFallback { Log.info("update catalogue loaded from fallback host=\(self.fallbackURL?.host ?? "-")") }
                self.finishCheck(releases: loaded.releases, shown: shown, current: currentVersion)
            } catch {
                guard generation == self.checkGeneration else { return }
                self.checkInFlight = false
                self.lastChecked = Date()
                guard UpdateState.acceptsCheckResult(in: self.state) else { return }
                self.selections = nil
                let failure = error as? ReleaseCatalogue.Failure
                self.failCheck(failure?.reason ?? .network, failure?.detail ?? error.localizedDescription, shown: shown)
            }
        }
    }

    /// 检查发出后用户可能取消接收 Alpha，失败时也不能恢复旧的 Alpha 提示。
    private func eligiblePrevious(_ shown: UpdateState?) -> UpdateState? {
        guard let version = shown?.available?.version, let parsed = SemVer(version),
              includeAlphaUpdates || !parsed.isPreRelease else { return nil }
        return shown
    }

    /// 检查失败时保留仍可安装的候选，失败原因仍在结果窗口里明确显示。
    private func failCheck(_ failure: UpdateFailure, _ message: String, shown: UpdateState?) {
        Log.warn("update check failed (\(failure.rawValue)): \(message)")
        lastCheckFailure = (failure, message)
        state = UpdateState.afterFailedCheck(previous: eligiblePrevious(shown), failure: failure, message: message)
    }

    private func finishCheck(releases: [ReleaseInfo], shown: UpdateState?, current: SemVer) {
        checkInFlight = false
        lastChecked = Date()
        // 自动检查期间用户可能已开始安装；目录结果不能覆盖安装状态。
        guard UpdateState.acceptsCheckResult(in: state) else { return }
        let stable = ReleaseSelection.select(releases: releases, current: current, includeAlpha: false)
        let withAlpha = ReleaseSelection.select(releases: releases, current: current, includeAlpha: true)
        selections = (stable, withAlpha)
        applySelection(includeAlphaUpdates ? withAlpha : stable, current: current, shown: shown)
        guard let update = state.available, lastCheckFailure == nil else { return }
        if showWindowOnUpdate {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard self?.state.available == update else { return }
                NotificationCenter.default.post(name: .bardeskShowUpdateWindow, object: nil)
            }
        }
        if autoInstall {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
                guard self?.state.available == update else { return }
                self?.downloadAndInstall()
            }
        }
    }

    private func applySelection(_ selection: ReleaseSelection, current: SemVer, shown: UpdateState?) {
        lastCheckFailure = nil
        switch selection {
        case .upToDate:
            Log.info("update check: up to date current=\(current)")
            state = .upToDate(version: current.description)
        case .missingAssets(let version):
            failCheck(.noCompatibleAsset, version, shown: shown)
        case .available(let update):
            let installable = canInstall()
            Log.info("update available version=\(update.version) current=\(current) installable=\(installable)")
            state = installable ? .available(update) : .needsInstallableLocation(update)
        }
    }

    // MARK: - 下载完成后的流程

    private func downloadFinished(kind: String, file: URL?) {
        guard let file else {
            state = .failed(.installer, "downloaded file could not be saved")
            return
        }
        if kind == Kind.checksum {
            checksumFile = file
            guard let pending else { return }
            startDownload(pending.archive.browserDownloadURL, kind: Kind.archive, work: file.deletingLastPathComponent())
        } else {
            beginPreparing(archive: file)
        }
    }

    private func beginPreparing(archive: URL) {
        guard let pending, let checksumFile else { return }
        state = .verifying
        let work = archive.deletingLastPathComponent()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try UpdateInstaller.prepare(archive: archive, checksum: checksumFile, version: pending.version, workDirectory: work) }
            DispatchQueue.main.async { self?.handlePrepared(result, update: pending) }
        }
    }

    private func handlePrepared(_ result: Result<UpdateInstaller.Prepared, Error>, update: AvailableUpdate) {
        switch result {
        case .success(let prepared):
            launchInstaller(prepared)
        case .failure(let error):
            guard case UpdateInstaller.PrepareError.failed(let failure, let detail) = error else {
                Log.warn("update prepare failed: \(error.localizedDescription)")
                state = .failed(.installer, error.localizedDescription)
                return
            }
            Log.warn("update prepare failed: \(failure.rawValue) \(detail)")
            state = failure == .notWritable ? .needsInstallableLocation(update) : .failed(failure, detail)
        }
    }

    /// 启动独立的替换脚本，随后退出：脚本等本进程消失后再换包并重新启动
    private func launchInstaller(_ prepared: UpdateInstaller.Prepared) {
        let logFile = Log.logURL.deletingLastPathComponent().appending(path: "update.log")
        let script = FileManager.default.temporaryDirectory.appending(path: "bardesk-replace-\(UUID().uuidString).sh")
        do {
            try UpdateInstaller.writeScript(to: script, logFile: logFile)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [
                script.path, prepared.target.path, prepared.stagedApp.path, prepared.backup.path, prepared.staging.path,
                String(ProcessInfo.processInfo.processIdentifier), logFile.path, reopenMode, injectedFault,
                prepared.targetRequirement, prepared.stagedRequirement,
            ]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            Log.info("update installer started pid=\(process.processIdentifier) version=\(pending?.version ?? "?") fault=\(injectedFault.isEmpty ? "none" : injectedFault) reopen=\(reopenMode)")
            state = .installing
            // 给更新窗口留出画出「正在安装」的时间，再退出让脚本接手
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NSApp.terminate(nil) }
        } catch {
            try? FileManager.default.removeItem(at: prepared.staging)
            Log.error("update installer could not start: \(error.localizedDescription)")
            state = .failed(.installer, error.localizedDescription)
        }
    }
}

extension ReleaseUpdater: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // 必须在返回前把临时文件挪走；目标目录编码在 taskDescription 里，避免跨 actor 取状态
        let description = downloadTask.taskDescription ?? ""
        guard let separator = description.firstIndex(of: "|") else { return }
        let kind = String(description[..<separator])
        let work = URL(fileURLWithPath: String(description[description.index(after: separator)...]), isDirectory: true)
        let destination = work.appending(path: kind == Kind.checksum ? "release.sha256" : "release.zip")
        try? FileManager.default.removeItem(at: destination)
        let saved = (try? FileManager.default.moveItem(at: location, to: destination)) != nil
        Task { @MainActor [weak self] in
            self?.downloadFinished(kind: kind, file: saved ? destination : nil)
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard downloadTask.taskDescription?.hasPrefix(Kind.archive) == true, totalBytesExpectedToWrite > 0 else { return }
        Task { @MainActor [weak self] in
            guard let self, case .downloading = self.state else { return }
            self.state = .downloading(received: totalBytesWritten, total: totalBytesExpectedToWrite)
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // 目录请求也使用同一会话；它的失败由检查流程处理，不能覆盖已知更新。
        guard task is URLSessionDownloadTask, let error else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            Log.warn("update download failed: \(error.localizedDescription)")
            if let work = self.workDirectory {
                try? FileManager.default.removeItem(at: work)
            }
            self.state = .failed(.network, error.localizedDescription)
        }
    }
}

extension Notification.Name {
    /// 手动检查立即展示状态；演练也可在发现更新后打开窗口。
    static let bardeskShowUpdateWindow = Notification.Name("bardesk.showUpdateWindow")
}
