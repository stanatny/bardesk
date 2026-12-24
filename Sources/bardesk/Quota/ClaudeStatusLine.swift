import Foundation

/// 仅在用户确认后注册浮屏自己的原生入口。不接管用户已有的状态栏命令。
struct ClaudeStatusLine: Sendable {
    enum State: Equatable { case available, connected, custom, missing, unsafe, moveApp }
    let home: URL
    let executable: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         executable: URL = Bundle.main.executableURL ?? Bundle.main.bundleURL) {
        self.home = home
        self.executable = executable
    }

    var command: String {
        let escaped = executable.path.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)' --claude-statusline"
    }

    private var folder: URL { home.appendingPathComponent(".claude", isDirectory: true) }
    private var file: URL { folder.appendingPathComponent("settings.json") }
    private var entry: [String: String] { ["type": "command", "command": command] }
    private struct Snapshot {
        var state: State
        var original: Data? = nil
        var settings: [String: Any] = [:]
    }

    func inspect() -> State { (try? snapshot().state) ?? .unsafe }

    private func snapshot() throws -> Snapshot {
        let fm = FileManager.default
        let path = executable.path
        guard path.hasSuffix(".app/Contents/MacOS/bardesk"),
              !path.hasPrefix("/Volumes/"), !path.contains("/AppTranslocation/"),
              path.rangeOfCharacter(from: .controlCharacters) == nil else { return Snapshot(state: .moveApp) }
        func attributes(_ url: URL, _ type: FileAttributeType) throws -> [FileAttributeKey: Any]? {
            do {
                let attrs = try fm.attributesOfItem(atPath: url.path)
                guard attrs[.type] as? FileAttributeType == type,
                      (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                      let mode = attrs[.posixPermissions] as? Int, mode & 0o022 == 0
                else { throw QuotaIssue.forbidden }
                return attrs
            } catch CocoaError.fileReadNoSuchFile { return nil }
        }
        guard try attributes(folder, .typeDirectory) != nil else { return Snapshot(state: .missing) }
        guard let attrs = try attributes(file, .typeRegular) else { return Snapshot(state: .available) }
        guard let size = attrs[.size] as? Int, size <= 1_048_576,
              (attrs[.referenceCount] as? Int) == 1 else { return Snapshot(state: .unsafe) }
        let data = try Data(contentsOf: file)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Snapshot(state: .unsafe)
        }
        let state: State
        if let value = object["statusLine"] {
            state = value as? [String: String] == entry ? .connected : .custom
        } else { state = .available }
        return Snapshot(state: state, original: data, settings: object)
    }

    func setEnabled(_ enabled: Bool) throws {
        let before = try snapshot()
        guard before.state == (enabled ? .available : .connected) else { throw QuotaIssue.forbidden }
        var settings = before.settings
        settings["statusLine"] = enabled ? entry : nil
        let data = try JSONSerialization.data(withJSONObject: settings,
                                               options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        let temporary = folder.appendingPathComponent(".bardesk-\(UUID().uuidString).tmp")
        let fm = FileManager.default
        guard fm.createFile(atPath: temporary.path, contents: data,
                            attributes: [.posixPermissions: 0o600]) else { throw QuotaIssue.forbidden }
        defer { try? fm.removeItem(at: temporary) }
        // 写回前再次比对，拒绝覆盖编辑中的设置。首次创建时不替换已有文件。
        let current = try snapshot()
        guard current.state == before.state, current.original == before.original,
              try Data(contentsOf: temporary) == data else { throw QuotaIssue.forbidden }
        if before.original == nil {
            try fm.linkItem(at: temporary, to: file)
        } else {
            guard rename(temporary.path, file.path) == 0 else { throw QuotaIssue.forbidden }
        }
    }
}
