import AppKit

/// 只在用户点登录后交给官方 CLI 处理。脚本不带凭据，不申请自动化权限。
enum QuotaLogin {
    static func script(_ executable: URL, source: QuotaSource) throws -> String {
        let arguments = QuotaCLI.loginArguments(for: source)
        guard arguments == ["login"] else { throw QuotaIssue.unsupported }
        let binary = executable.path.replacingOccurrences(of: "'", with: "'\\''")
        return """
        #!/bin/sh
        /bin/rm -f "$0"
        /bin/rmdir "$(/usr/bin/dirname "$0")" 2>/dev/null
        cd "$HOME" || exit 1
        export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
        exec '\(binary)' login

        """
    }

    @MainActor static func open(_ source: QuotaSource) async throws {
        guard let executable = QuotaCLI.executable(for: source) else { throw QuotaIssue.missingCLI }
        let fileManager = FileManager.default
        let folder = fileManager.temporaryDirectory.appendingPathComponent("bardesk-" + UUID().uuidString)
        let file = folder.appendingPathComponent("Sign-in.command")
        let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: false, attributes: permissions)
        do {
            let command = try script(executable, source: source)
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
    @Published var mode: QuotaAccess { didSet { clearResult(); key = "" } }
    @Published var key = "" { didSet { clearResult() } }
    @Published var busy = false
    @Published var saved = false
    @Published var installed = false
    @Published var confirmRemoval = false
    @Published var issue: QuotaIssue?
    @Published var verified = false
    @Published var removed = false
    @Published var launched = false

    init(source: QuotaSource, mode: QuotaAccess) {
        self.source = source
        self.mode = mode == .unconfigured ? .direct : mode
        installed = !source.needsKey && QuotaCLI.executable(for: source) != nil
    }

    private func clearResult() {
        issue = nil
        verified = false
        removed = false
        launched = false
    }

    var needsKey: Bool { source.needsKey && mode == .direct }
    var hasInput: Bool { !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func inspect() async {
        let source = source
        if source.needsKey {
            let exists = await Task.detached { QuotaKeychain.contains(source) }.value
            if !busy && !verified && !removed { saved = exists }
        } else {
            installed = QuotaCLI.executable(for: source) != nil
        }
    }

    func login() async {
        guard !busy else { return }
        clearResult()
        busy = true
        defer { busy = false }
        do {
            try await QuotaLogin.open(source)
            launched = true
        } catch { issue = error as? QuotaIssue ?? .loginFailed }
    }

    /// 只有用户明确点击验证且所选服务返回有效读数后，才写入用户输入的新密钥。
    func verify(_ draft: QuotaDraft,
                query: @escaping @Sendable (QuotaAccess, [QuotaSource], String?, Bool) async throws
                    -> [QuotaSource: QuotaReading] = { try await QuotaRouter.query($0, $1, candidate: $2, verifying: $3) },
                save: @escaping @Sendable (String, QuotaSource) throws -> Void = { try QuotaKeychain.save($0, for: $1) }) async {
        guard !busy else { return }
        clearResult()
        let source = source, mode = mode
        let candidate = needsKey && hasInput ? key.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        busy = true
        defer { busy = false }
        do {
            let result = try await query(mode, [source], candidate, true)
            guard let reading = result[source], reading.source == source else {
                throw mode == .snapshot ? QuotaIssue.snapshotMissing : QuotaIssue.unavailable
            }
            try Task.checkCancellation()
            if let candidate {
                try await Task.detached { try save(candidate, source) }.value
                key = ""
                saved = true
            }
            draft.connected(source, via: mode)
            verified = true
            if mode == .direct {
                NotificationCenter.default.post(name: .quotaCredentialChanged, object: source)
            }
        } catch {
            issue = error as? QuotaIssue ?? .unavailable
        }
    }

    func remove(_ draft: QuotaDraft,
                erase: @escaping @Sendable (QuotaSource) throws -> Void = { try QuotaKeychain.remove($0) }) async {
        guard !busy, needsKey else { return }
        busy = true
        defer { busy = false }
        let source = source
        do {
            try await Task.detached { try erase(source) }.value
            key = ""
            saved = false
            removed = true
            if draft.preferences.access(source) == .direct { draft.connected(source, via: .unconfigured) }
            NotificationCenter.default.post(name: .quotaCredentialChanged, object: source)
        } catch { issue = .keychain }
    }
}
