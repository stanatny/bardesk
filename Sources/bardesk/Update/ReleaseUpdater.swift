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
}

/// 正式版静默更新器：对接仓库自己的 GitHub Releases（zip + sha256），不引入任何三方更新框架。
/// 启动 10 秒后与之后每 6 小时各检查一次；网络异常只记日志。发现新版本时更新菜单栏状态，
/// 不发任何系统通知。
@MainActor
final class ReleaseUpdater: NSObject, ObservableObject {
    static let shared = ReleaseUpdater()

    static let defaultAPIURL = URL(string: "https://api.github.com/repos/stanatny/bardesk/releases/latest")!
    static let initialDelay: TimeInterval = 10
    static let repeatInterval: TimeInterval = 6 * 60 * 60

    @Published private(set) var state: UpdateState = .idle
    @Published private(set) var lastChecked: Date?

    let apiURL: URL
    /// 当前运行的版本；直接运行构建产物（没有 Info.plist）时为 nil，此时跳过检查
    let currentVersion: SemVer?

    /// 下载用的会话；初始化要用到 self（代理），所以在 super.init 之后创建
    private var session: URLSession!
    private var timer: DispatchSourceTimer?
    private var pending: AvailableUpdate?
    private var workDirectory: URL?
    private var checksumFile: URL?
    private let autoInstall: Bool
    private let showWindowOnUpdate: Bool
    private let reopenMode: String
    private let injectedFault: String

    private enum Kind {
        static let checksum = "checksum"
        static let archive = "archive"
    }

    private override init() {
        let env = ProcessInfo.processInfo.environment
        apiURL = env["BARDESK_UPDATE_API_URL"].flatMap(URL.init(string:)) ?? Self.defaultAPIURL
        currentVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(SemVer.init)
        // 以下四个开关只用于演练更新流程，正常运行时都不设置
        autoInstall = env["BARDESK_UPDATE_AUTO_INSTALL"] == "1"
        showWindowOnUpdate = env["BARDESK_UPDATE_SHOW_WINDOW"] == "1"
        reopenMode = env["BARDESK_UPDATE_REOPEN"] == "exec" ? "exec" : "open"
        let fault = env["BARDESK_UPDATE_FAULT"] ?? ""
        injectedFault = ["swap", "post-swap"].contains(fault) ? fault : ""
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 600
        configuration.waitsForConnectivity = false
        super.init()
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    /// 启动后的静默检查：`initialDelay` 秒后一次，之后每 6 小时一次
    func startAutomaticChecks(enabled: Bool) {
        timer?.cancel()
        timer = nil
        guard enabled else {
            Log.info("update auto-check disabled in preferences")
            return
        }
        let debugNow = ProcessInfo.processInfo.environment["BARDESK_UPDATE_NOW"] == "1"
        let first = debugNow ? 1.0 : Self.initialDelay
        DispatchQueue.main.asyncAfter(deadline: .now() + first) { [weak self] in
            self?.check(reason: debugNow ? "debug-startup" : "startup")
        }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + first + Self.repeatInterval, repeating: Self.repeatInterval, leeway: .seconds(60))
        timer.setEventHandler { [weak self] in self?.check(reason: "schedule") }
        timer.resume()
        self.timer = timer
        Log.info("update auto-check scheduled first=\(Int(first))s every=\(Int(Self.repeatInterval / 60))min host=\(apiURL.host ?? "-") current=\(currentVersion.map(String.init(describing:)) ?? "unknown")")
    }

    /// 用户主动检查（菜单栏 / 偏好设置）
    func checkNow() {
        check(reason: "manual")
    }

    func downloadAndInstall() {
        guard case .available(let update) = state else { return }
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
        guard !state.isBusy else { return }
        guard let currentVersion else {
            Log.info("update check skipped: version unknown (not running from an app bundle)")
            if reason == "manual" {
                state = .failed(.notWritable, "not running from an app bundle")
            }
            return
        }
        state = .checking
        var request = URLRequest(url: apiURL)
        request.setValue("bardesk/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let task = session.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async { self?.handleCheck(data: data, response: response, error: error) }
        }
        task.resume()
    }

    private func handleCheck(data: Data?, response: URLResponse?, error: Error?) {
        lastChecked = Date()
        if let error {
            // 网络异常静默记日志：自动检查不打扰用户，手动检查在偏好页显示原因
            Log.warn("update check failed (network): \(error.localizedDescription)")
            state = .failed(.network, error.localizedDescription)
            return
        }
        guard let http = response as? HTTPURLResponse else {
            Log.warn("update check failed: no HTTP response")
            state = .failed(.badResponse, "no HTTP response")
            return
        }
        guard http.statusCode == 200 else {
            Log.warn("update check failed: HTTP \(http.statusCode)")
            state = .failed(.network, "HTTP \(http.statusCode)")
            return
        }
        guard let data, let release = try? JSONDecoder().decode(ReleaseInfo.self, from: data) else {
            Log.warn("update check failed: malformed release payload")
            state = .failed(.badResponse, "malformed release payload")
            return
        }
        let current = currentVersion.map(String.init(describing:)) ?? "?"
        guard VersionPolicy.shouldOffer(tag: release.tagName, draft: release.draft, prerelease: release.prerelease, current: currentVersion) else {
            Log.info("update check: up to date (latest=\(release.tagName) current=\(current))")
            state = .upToDate(version: release.tagName)
            return
        }
        guard let version = SemVer(release.tagName),
              let update = ReleasePicking.pick(assets: release.assets, version: version.description, notes: release.body ?? "") else {
            Log.warn("update check: release \(release.tagName) has no zip + sha256 pair")
            state = .failed(.noCompatibleAsset, release.tagName)
            return
        }
        let installable = UpdateInstaller.isInstallableLocation(UpdateInstaller.runningAppBundle())
        Log.info("update available version=\(update.version) current=\(current) installable=\(installable)")
        state = installable ? .available(update) : .needsInstallableLocation(update)
        if showWindowOnUpdate {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                NotificationCenter.default.post(name: .bardeskShowUpdateWindow, object: nil)
            }
        }
        if autoInstall && installable {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in self?.downloadAndInstall() }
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
        guard let error else { return }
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
    /// 演练开关触发：发现更新后打开更新窗口。菜单栏与偏好页直接调用应用委托，不走这个通知
    static let bardeskShowUpdateWindow = Notification.Name("bardesk.showUpdateWindow")
}
