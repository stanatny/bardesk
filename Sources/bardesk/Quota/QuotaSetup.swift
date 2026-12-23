import AppKit

/// 只在用户点登录后交给官方 CLI 处理。脚本不带凭据，不申请自动化权限。
enum QuotaLogin {
    static func script(_ executable: URL, source: QuotaSource) throws -> String {
        let arguments = QuotaCLI.loginArguments(for: source)
        guard arguments == ["login"] else { throw QuotaIssue.unsupported }
        let binary = executable.path.replacingOccurrences(of: "'", with: "'\\''")
        let path = QuotaCLI.runtimePath(executable).replacingOccurrences(of: "'", with: "'\\''")
        return """
        #!/bin/sh
        /bin/rm -f "$0"
        /bin/rmdir "$(/usr/bin/dirname "$0")" 2>/dev/null
        cd "$HOME" || exit 1
        export PATH='\(path)'
        exec '\(binary)' login

        """
    }

    @MainActor static func open(_ source: QuotaSource, using url: URL) async throws {
        guard let executable = QuotaCLILocator.validated(url, for: source) else { throw QuotaIssue.missingCLI }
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
    @Published var key = "" { didSet { clearResult() } }
    @Published var busy = false
    @Published var saved = false
    private let locator: QuotaCLILocator
    @Published private(set) var executable: URL?
    @Published private(set) var custom: URL?
    @Published var confirmRemoval = false
    @Published var issue: QuotaIssue?
    @Published var verified = false
    @Published var removed = false
    @Published var launched = false

    init(source: QuotaSource, locator: QuotaCLILocator = .init()) {
        self.source = source
        self.locator = locator
        custom = locator.saved(source)
        executable = locator.locate(source, custom: custom)
    }

    private func clearResult() {
        issue = nil
        verified = false
        removed = false
        launched = false
    }

    var hasInput: Bool { !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var canTest: Bool { source.needsKey ? hasInput || saved : executable != nil }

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

    func inspect() async {
        guard !busy else { return }
        let source = source
        if source.needsKey {
            let exists = await Task.detached { QuotaKeychain.contains(source) }.value
            if !busy && !verified && !removed { saved = exists }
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

    /// 只有用户明确点击验证且所选服务返回有效读数后，才写入用户输入的新密钥。
    func verify(_ draft: QuotaDraft,
                query: @escaping @Sendable (QuotaSource, String?, URL?) async throws
                    -> [QuotaSource: QuotaReading] = { try await QuotaRouter.query($0, candidate: $1, verifying: true, cli: $2) },
                save: @escaping @Sendable (String, QuotaSource) throws -> Void = { try QuotaKeychain.save($0, for: $1) }) async {
        guard !busy else { return }
        clearResult()
        let source = source
        let candidate = source.needsKey && hasInput ? key.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        busy = true
        defer { busy = false }
        do {
            let cli = source.needsKey ? nil : executable
            if !source.needsKey && cli == nil { throw QuotaIssue.missingCLI }
            let result = try await query(source, candidate, cli)
            guard result[source]?.source == source else { throw QuotaIssue.unavailable }
            try Task.checkCancellation()
            if let cli {
                guard QuotaCLILocator.validated(cli, for: source) != nil else { throw QuotaIssue.missingCLI }
                locator.save(custom, for: source)
            }
            if let candidate {
                try await Task.detached { try save(candidate, source) }.value
                key = ""
                saved = true
            }
            draft.connected(source, via: .direct)
            verified = true
            NotificationCenter.default.post(name: .quotaCredentialChanged, object: source)
        } catch {
            issue = error as? QuotaIssue ?? .unavailable
        }
    }

    func remove(_ draft: QuotaDraft,
                erase: @escaping @Sendable (QuotaSource) throws -> Void = { try QuotaKeychain.remove($0) }) async {
        guard !busy, source.needsKey else { return }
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
