import AppKit

/// 只在用户点登录后交给官方 CLI 处理。脚本不带凭据，不申请自动化权限。
enum QuotaLogin {
    static func script(_ executable: URL, source: QuotaSource, loginHome: URL? = nil) throws -> String {
        let arguments = QuotaCLI.loginArguments(for: source)
        guard arguments == ["login"] || arguments == ["auth", "login", "volc-sso"]
            || (source.isTrae && arguments == ["login", "--sso"]) else {
            throw QuotaIssue.unsupported
        }
        let binary = executable.path.replacingOccurrences(of: "'", with: "'\\''")
        let path = QuotaCLI.runtimePath(executable).replacingOccurrences(of: "'", with: "'\\''")
        var accountEnvironment = ""
        if source.isTrae {
            guard let home = loginHome else { throw QuotaIssue.cliConfig }
            let root = home.path.replacingOccurrences(of: "'", with: "'\\''")
            let cli = home.appendingPathComponent("cli").path.replacingOccurrences(of: "'", with: "'\\''")
            accountEnvironment = "export TRAE_HOME='\(root)'\nexport TRAECLI_HOME='\(cli)'\n"
        }
        return """
        #!/bin/sh
        /bin/rm -f "$0"
        /bin/rmdir "$(/usr/bin/dirname "$0")" 2>/dev/null
        cd "$HOME" || exit 1
        export PATH='\(path)'
        \(accountEnvironment)\
        exec '\(binary)' \(arguments.joined(separator: " "))

        """
    }

    @MainActor static func open(_ source: QuotaSource, using url: URL) async throws {
        guard let executable = QuotaCLILocator.validated(url, for: source) else { throw QuotaIssue.missingCLI }
        let home = source.isTrae ? try QuotaTraeAccount.loginHome(for: source) : nil
        let fileManager = FileManager.default
        let folder = fileManager.temporaryDirectory.appendingPathComponent("bardesk-" + UUID().uuidString)
        let file = folder.appendingPathComponent("Sign-in.command")
        let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: false, attributes: permissions)
        do {
            let command = try script(executable, source: source, loginHome: home)
            guard fileManager.createFile(atPath: file.path, contents: Data(command.utf8), attributes: permissions),
                  let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
            else { throw QuotaIssue.loginFailed }
            _ = try await NSWorkspace.shared.open([file], withApplicationAt: terminal, configuration: .init())
        } catch {
            try? fileManager.removeItem(at: folder)
            throw QuotaIssue.loginFailed
        }
    }
}

@MainActor
final class QuotaSetup: ObservableObject {
    let source: QuotaSource
    @Published var key = "" { didSet { clearResult() } }
    @Published var busy = false
    private enum KeyState { case unchecked, missing, saved, unavailable }
    @Published private var keyState: KeyState = .unchecked
    private let locator: QuotaCLILocator
    @Published private(set) var executable: URL?
    @Published private(set) var custom: URL?
    @Published var confirmRemoval = false
    // 已有条目的存在状态与本次读写结果独立，避免把保存失败误报为需要测试连接。
    enum KeyFailure { case read, save, remove }
    @Published private(set) var keyFailure: KeyFailure?
    @Published private(set) var canSaveSeparately = false
    @Published var issue: QuotaIssue?
    @Published var verified = false
    @Published var removed = false
    @Published var launched = false

    // 状态栏配置属于本机。启用同步和实际收到额度是两个独立状态。
    @Published private(set) var claudeState: ClaudeStatusLine.State?
    @Published var confirmClaude = false
    @Published var claudeWriteFailed = false
    private let statusLine: ClaudeStatusLine

    init(source: QuotaSource, locator: QuotaCLILocator = .init(), statusLine: ClaudeStatusLine = .init()) {
        self.statusLine = statusLine
        self.source = source
        self.locator = locator
        custom = locator.saved(source)
        executable = locator.locate(source, custom: custom)
    }

    private func clearResult() {
        issue = nil
        keyFailure = nil
        canSaveSeparately = false
        verified = false
        removed = false
        launched = false
    }

    var hasInput: Bool { !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var saved: Bool { keyState == .saved }
    var canTryStoredKey: Bool { saved || keyState == .unavailable }
    var canTest: Bool { source.needsKey ? hasInput || canTryStoredKey : source == .claude || executable != nil }

    private func connectionChanged(verified: [QuotaSource: QuotaReading] = [:], draft: QuotaDraft? = nil,
                                   revoked: Bool = false) {
        QuotaRefreshCache.dashboard.invalidate(source, verified: verified, display: draft?.identity,
                                               preferences: draft?.preferences)
        ProfileStoreModel.shared.quotaConnectionsChanged()
        // 撤销时由更新后的适配档停用该来源，避免按旧的直连状态再次请求。
        if !revoked { NotificationCenter.default.post(name: .quotaCredentialChanged, object: source) }
    }

    func setClaudeEnabled(_ enabled: Bool, draft: QuotaDraft) async {
        guard source == .claude, !busy else { return }
        busy = true
        defer { busy = false }
        clearResult()
        claudeWriteFailed = false
        let line = statusLine
        do {
            try await Task.detached {
                try line.setEnabled(enabled)
                if !enabled { try QuotaClaude(home: line.home).clear() }
            }.value
            draft.allowStatusLine(enabled)
            connectionChanged(revoked: !enabled)
        } catch { claudeWriteFailed = true }
        claudeState = await Task.detached { line.inspect() }.value
    }

    func choose(_ location: URL?) {
        guard !busy, !source.needsKey else { return }
        clearResult()
        if let location {
            guard let valid = locator.selection(location, for: source) else {
                issue = .invalidCLI
                return
            }
            custom = valid
        } else {
            custom = nil
        }
        executable = locator.locate(source, custom: custom)
    }

    func inspect(contains: @Sendable (QuotaSource) async throws -> Bool = {
        try await QuotaCredentials.contains($0)
    }) async {
        guard !busy else { return }
        let source = source
        if source == .claude {
            let line = statusLine
            let state = await Task.detached { line.inspect() }.value
            if !busy { claudeState = state }
        } else if source.needsKey {
            // 静默检查失败时，允许用户主动测试，但不宣称密钥已保存，也不开放删除。
            let state: KeyState
            do { state = try await contains(source) ? .saved : .missing }
            catch { state = .unavailable }
            if !busy && !verified && !removed && !Task.isCancelled { keyState = state }
        } else {
            let found = locator.locate(source, custom: custom)
            if found != executable || (found != nil && issue == .missingCLI) { clearResult() }
            executable = found
        }
    }

    func login() async {
        guard !busy, let executable else { return }
        clearResult()
        busy = true
        defer { busy = false }
        do {
            try await QuotaLogin.open(source, using: executable)
            launched = true
        } catch { issue = error as? QuotaIssue ?? .loginFailed }
    }

    // 只有已验证的服务明确报告旧条目读写失败，才为本次输入提供主动另存。
    func saveSeparately(_ draft: QuotaDraft,
                        query: @escaping @Sendable (QuotaSource, String?, URL?) async throws
                            -> [QuotaSource: QuotaReading] = { try await QuotaRouter.query($0, candidate: $1, verifying: true, cli: $2) },
                        save: @Sendable (String, QuotaSource) async throws -> Void = {
                            try await QuotaCredentials.save($0, for: $1, asReplacement: true)
                        }) async {
        guard canSaveSeparately, hasInput, source.needsKey else { return }
        await verify(draft, query: query, save: save)
    }

    /// 只有用户明确点击验证且所选服务返回有效读数后，才写入用户输入的新密钥。
    func verify(_ draft: QuotaDraft, usingStoredKey: Bool = false,
                query: @escaping @Sendable (QuotaSource, String?, URL?) async throws
                    -> [QuotaSource: QuotaReading] = { try await QuotaRouter.query($0, candidate: $1, verifying: true, cli: $2) },
                save: @Sendable (String, QuotaSource) async throws -> Void = { try await QuotaCredentials.save($0, for: $1) }) async {
        guard !busy, !usingStoredKey || (source.needsKey && canTryStoredKey) else { return }
        clearResult()
        let source = source
        let candidate = source.needsKey && !usingStoredKey && hasInput ? key.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        busy = true
        defer { busy = false }
        do {
            let cli = source.needsKey ? nil : executable
            if source.command != nil && cli == nil { throw QuotaIssue.missingCLI }
            let result = try await query(source, candidate, cli)
            guard result[source]?.source == source else { throw QuotaIssue.unavailable }
            try Task.checkCancellation()
            if let cli {
                guard QuotaCLILocator.validated(cli, for: source) != nil else { throw QuotaIssue.missingCLI }
                locator.save(custom, for: source)
            }
            if let candidate {
                do {
                    try await save(candidate, source)
                } catch QuotaCredentials.SaveFailure.canReplace {
                    keyFailure = .save
                    canSaveSeparately = true
                    throw QuotaIssue.keychain
                } catch {
                    keyFailure = .save
                    throw error
                }
                key = ""
            }
            if source.needsKey { keyState = .saved }
            draft.connected(source, via: .direct)
            verified = true
            connectionChanged(verified: result, draft: draft)
        } catch {
            issue = error as? QuotaIssue ?? .unavailable
            if source.needsKey && candidate == nil {
                if issue == .missingKey { keyState = .missing }
                if issue == .keychain { keyFailure = .read }
            }
        }
    }

    func remove(_ draft: QuotaDraft,
                erase: @Sendable (QuotaSource) async throws -> Void = { try await QuotaCredentials.remove($0) }) async {
        guard !busy, source.needsKey, saved else { return }
        clearResult()
        busy = true
        defer { busy = false }
        let source = source
        do {
            try await erase(source)
            key = ""
            keyState = .missing
            removed = true
            draft.connected(source, via: .unconfigured)
            connectionChanged(revoked: true)
        } catch {
            keyFailure = .remove
            issue = .keychain
        }
    }
}
