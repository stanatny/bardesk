import Foundation
import Testing
@testable import bardesk

@Suite("AI 额度命令行工具定位")
final class QuotaCLILocatorTests {
    private let home: URL
    private let suite: String
    private let defaults: UserDefaults
    private let locator: QuotaCLILocator

    init() throws {
        let suite = "bardesk.tests.quota.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        self.suite = suite
        self.defaults = defaults
        self.home = home
        locator = QuotaCLILocator(home: home, systemBins: [], applications: nil, defaults: defaults)
    }

    deinit {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: home)
    }

    @discardableResult
    private func file(_ path: String, _ content: String = "#!/bin/sh\nexit 1\n", mode: Int = 0o700) throws -> URL {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
        return url
    }

    @Test("nvm 按版本号降序跳过无效文件，优先使用固定入口")
    func nvm() throws {
        try file(".nvm/versions/node/v22.9.0/bin/codex")
        let newer = try file(".nvm/versions/node/v22.10.0/bin/codex")
        try file(".nvm/versions/node/v24.0.0/bin/codex", mode: 0o600)
        #expect(locator.locate(.codex, custom: nil)?.path == newer.path)
        let preferred = try file(".local/bin/codex")
        #expect(locator.locate(.codex, custom: nil)?.path == preferred.path)
    }

    @Test("自装 Node 目录的 npm 入口可以自动识别，并通过同目录的 Node 启动")
    func localNodeCodex() throws {
        let node = try file("local/node/bin/node", "#!/bin/sh\nprintf 'mock-node %s' \"$2\"\n")
        let cli = node.deletingLastPathComponent().appendingPathComponent("codex")
        try file("local/node/lib/node_modules/@openai/codex/bin/codex.js", "#!/usr/bin/env node\n")
        try FileManager.default.createSymbolicLink(
            atPath: cli.path, withDestinationPath: "../lib/node_modules/@openai/codex/bin/codex.js")
        let located = try #require(locator.locate(.codex, custom: nil))
        #expect(located.path == cli.path)
        let process = try QuotaCLIProcess(located, arguments: ["app-server"], timeout: 3)
        defer { process.stop() }
        let result = try process.finish()
        #expect(result.status == 0)
        #expect(String(decoding: result.data, as: UTF8.self) == "mock-node app-server")

        let previous = try file(".nvm/versions/node/v22.10.0/bin/codex")
        #expect(locator.locate(.codex, custom: nil)?.path == previous.path)
        #expect(locator.locate(.codex, custom: cli)?.path == cli.path)
    }

    @Test("识别 fnm 的 installation 子目录")
    func fnm() throws {
        let cli = try file("Library/Application Support/fnm/node-versions/v24.1.0/installation/bin/codex")
        #expect(locator.locate(.codex, custom: nil)?.path == cli.path)
    }

    @Test("自动检测和手动选择个人应用目录中的 Codex.app")
    func desktop() throws {
        let cli = try file("Applications/Codex.app/Contents/Resources/codex")
        let app = home.appendingPathComponent("Applications/Codex.app")
        #expect(locator.locate(.codex, custom: nil)?.path == cli.path)
        #expect(locator.selection(app, for: .codex)?.path == cli.path)
        #expect(locator.selection(app, for: .kimi) == nil)
    }

    @Test("保留 npm 软链接入口，校验实际目标，失效时不回退到其他安装")
    func customLink() throws {
        try file(".local/bin/codex")
        let target = try file("custom/codex.js")
        let link = home.appendingPathComponent("custom/codex")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        #expect(locator.selection(link, for: .codex)?.path == link.path)
        #expect(locator.selection(link.deletingLastPathComponent(), for: .codex)?.path == link.path)
        #expect(locator.selection(target, for: .codex) == nil)
        #expect(locator.selection(link, for: .deepseek) == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o707], ofItemAtPath: target.path)
        #expect(locator.locate(.codex, custom: link) == nil)
        try FileManager.default.removeItem(at: target)
        #expect(locator.locate(.codex, custom: link) == nil)
    }

    @Test("手选路径拒绝错误名称、不可执行文件和不能安全写入 PATH 的目录")
    func invalidSelection() throws {
        for url in try [file("bin/kimi"), file("bin/codex", mode: 0o600),
                        file("bad:dir/codex"), file("line\nbreak/codex")] {
            #expect(locator.selection(url, for: .codex) == nil)
            #expect(locator.locate(.codex, custom: url) == nil)
        }
    }

    @Test("Antigravity 两组共用同一个工具位置，清除时不影响 Codex")
    func savedLocation() throws {
        let agy = try file("custom/agy")
        let codex = try file("custom/codex")
        locator.save(agy, for: .antigravity)
        locator.save(codex, for: .codex)
        let reopened = QuotaCLILocator(home: home, systemBins: [], applications: nil, defaults: defaults)
        #expect(reopened.saved(.antigravityClaude)?.path == agy.path)
        reopened.save(nil, for: .antigravityClaude)
        #expect(locator.saved(.antigravity) == nil)
        #expect(locator.saved(.codex)?.path == codex.path)
    }

    @Test("只有验证通过才切换位置，失效时保留手选路径，恢复自动查找也需验证")
    @MainActor func setup() async throws {
        let draft = QuotaDraft(identity: .init(displayID: 12, uuid: "cli"), profile: DisplayProfile())
        draft.select(.codex, enabled: true)
        let setup = QuotaSetup(source: .codex, locator: locator)
        #expect(!setup.canTest)
        let auto = try file(".local/bin/codex")
        await setup.inspect()
        #expect(setup.executable?.path == auto.path && setup.canTest)
        let chosen = try file("other/bin/codex")
        setup.choose(chosen.deletingLastPathComponent())
        #expect(locator.saved(.codex) == nil)
        await setup.verify(draft, query: { _, _, cli in
            #expect(cli?.path == chosen.path)
            throw QuotaIssue.signIn
        })
        #expect(locator.saved(.codex) == nil && draft.pending == [.codex])
        await setup.verify(draft, query: { _, _, cli in
            #expect(cli?.path == chosen.path)
            return [.codex: .init(source: .codex, fetchedAt: Date())]
        })
        #expect(setup.verified && draft.pending.isEmpty)
        let reopened = QuotaSetup(source: .codex, locator: locator)
        #expect(reopened.executable?.path == chosen.path)
        try FileManager.default.removeItem(at: chosen)
        await reopened.inspect()
        #expect(!reopened.canTest && reopened.custom?.path == chosen.path)
        reopened.choose(nil)
        #expect(reopened.executable?.path == auto.path && locator.saved(.codex)?.path == chosen.path)
        await reopened.verify(draft, query: { _, _, _ in throw QuotaIssue.timeout })
        #expect(!reopened.verified && locator.saved(.codex)?.path == chosen.path)
        await reopened.verify(draft, query: { _, _, cli in
            #expect(cli?.path == auto.path)
            return [.codex: .init(source: .codex, fetchedAt: Date())]
        })
        #expect(locator.saved(.codex) == nil)
    }

    @Test("查询和终端登录都优先调用同目录的 Node，空格和单引号不会破坏路径")
    func siblingNode() throws {
        let cli = try file("Node's bin/codex", "#!/usr/bin/env node\n")
        try file("Node's bin/node", "#!/bin/sh\nprintf 'mock-node %s' \"$2\"\n")
        let script = try file("launch/sign-in.command", QuotaLogin.script(cli, source: .codex))
        let cases: [(URL, [String], String)] = [(cli, ["app-server"], "app-server"), (script, [], "login")]
        for (executable, arguments, expected) in cases {
            let process = try QuotaCLIProcess(executable, arguments: arguments, timeout: 3)
            defer { process.stop() }
            let result = try process.finish()
            #expect(result.status == 0)
            #expect(String(decoding: result.data, as: UTF8.self) == "mock-node \(expected)")
        }
    }
}
