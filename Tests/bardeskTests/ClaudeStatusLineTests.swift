import Foundation
import Testing
@testable import bardesk

@Suite("Claude Code 状态栏注册")
final class ClaudeStatusLineTests {
    private let home: URL
    private let line: ClaudeStatusLine
    private var folder: URL { home.appendingPathComponent(".claude", isDirectory: true) }
    private var settings: URL { folder.appendingPathComponent("settings.json") }

    init() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("bardesk.tests.statusline.\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let executable = root.appendingPathComponent("Test App's $HOME.app/Contents/MacOS/bardesk")
        try fm.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #require(fm.createFile(atPath: executable.path, contents: Data(), attributes: [.posixPermissions: 0o700]))
        home = root
        line = ClaudeStatusLine(home: root, executable: executable)
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    private func prepare(_ json: String? = nil) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        if let json { try Data(json.utf8).write(to: settings) }
    }

    private func object() throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as? [String: Any])
    }

    @Test("尚未安装时不创建目录，首次注册只写私有配置，路径按 shell 单引号转义")
    func register() throws {
        #expect(line.inspect() == .missing)
        #expect(throws: QuotaIssue.forbidden) { try line.setEnabled(true) }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        try prepare()
        #expect(line.inspect() == .available)
        try line.setEnabled(true)
        #expect(line.inspect() == .connected)
        let expected = "'\(home.path)/Test App'\\''s $HOME.app/Contents/MacOS/bardesk' --claude-statusline"
        let entry = try object()["statusLine"] as? [String: String]
        #expect(entry == ["type": "command", "command": expected])
        let attrs = try FileManager.default.attributesOfItem(atPath: settings.path)
        #expect(attrs[.posixPermissions] as? Int == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["settings.json"])
    }

    @Test("注册和撤销只改 statusLine，保留其他设置及用户随后写入的字段")
    func preserve() throws {
        try prepare(#"{"permissions":{"allow":["Read"]},"enabled":true}"#)
        try line.setEnabled(true)
        var current = try object()
        #expect(current["permissions"] as? [String: [String]] == ["allow": ["Read"]])
        #expect(current["enabled"] as? Bool == true)
        current["model"] = "changed"
        try JSONSerialization.data(withJSONObject: current).write(to: settings)
        try line.setEnabled(false)
        #expect(line.inspect() == .available)
        let after = try object()
        #expect(after["statusLine"] == nil)
        #expect(after["permissions"] as? [String: [String]] == ["allow": ["Read"]])
        #expect(after["model"] as? String == "changed")
    }

    @Test("已有自定义命令不覆盖，注册后改由第三方接管时也不删除", arguments: [false, true])
    func custom(afterRegistration: Bool) throws {
        try prepare()
        if afterRegistration { try line.setEnabled(true) }
        let data = Data(#"{"statusLine":{"type":"command","command":"other","padding":2}}"#.utf8)
        try data.write(to: settings)
        #expect(line.inspect() == .custom)
        #expect(throws: QuotaIssue.forbidden) { try line.setEnabled(!afterRegistration) }
        #expect(try Data(contentsOf: settings) == data)
    }

    @Test("拒绝将状态栏命令写成临时挂载、转移运行或含控制字符的路径",
          arguments: ["/Volumes/Example.app", "/tmp/AppTranslocation/Example.app", "/tmp/Bad\nName.app"])
    func unsafeExecutable(_ bundle: String) throws {
        try prepare()
        let candidate = ClaudeStatusLine(home: home, executable: URL(fileURLWithPath: bundle + "/Contents/MacOS/bardesk"))
        #expect(candidate.inspect() == .moveApp)
        #expect(throws: QuotaIssue.forbidden) { try candidate.setEnabled(true) }
        #expect(!FileManager.default.fileExists(atPath: settings.path))
    }

    @Test("拒绝链接到其他位置的配置目录和文件", arguments: [false, true])
    func symlink(directory: Bool) throws {
        let fm = FileManager.default
        let other = home.appendingPathComponent("other", isDirectory: true)
        try fm.createDirectory(at: other, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let target = other.appendingPathComponent("settings.json")
        let initial = Data("{}".utf8)
        try initial.write(to: target)
        if !directory { try prepare() }
        let link = directory ? folder : settings
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: (directory ? other : target).path)
        #expect(line.inspect() == .unsafe)
        #expect(throws: QuotaIssue.forbidden) { try line.setEnabled(true) }
        #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == (directory ? other : target).path)
        #expect(try Data(contentsOf: target) == initial)
    }

    @MainActor
    @Test("连接成功不等于收到额度，撤销后回到待连接并清除缓存")
    func setup() async throws {
        try prepare()
        let draft = QuotaDraft(identity: .init(displayID: 42, uuid: "isolated"), profile: DisplayProfile())
        draft.select(.claude, enabled: true)
        let suite = home.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let locator = QuotaCLILocator(home: home, systemBins: [], applications: nil, defaults: defaults)
        let setup = QuotaSetup(source: .claude, locator: locator, statusLine: line)
        await setup.inspect()
        #expect(setup.claudeState == .available && draft.pending == [.claude])
        await setup.setClaudeEnabled(true, draft: draft)
        #expect(setup.claudeState == .connected && !setup.claudeWriteFailed)
        #expect(draft.preferences.access(.claude) == .direct)
        #expect(draft.verified.isEmpty && !setup.verified)
        let cache = QuotaClaude(home: home)
        _ = try cache.record(Data(#"{"rate_limits":{"five_hour":{"used_percentage":10}}}"#.utf8))
        #expect(FileManager.default.fileExists(atPath: cache.cacheURL.path))
        await setup.setClaudeEnabled(false, draft: draft)
        #expect(setup.claudeState == .available && draft.pending == [.claude])
        #expect(!FileManager.default.fileExists(atPath: cache.cacheURL.path))
    }
}
