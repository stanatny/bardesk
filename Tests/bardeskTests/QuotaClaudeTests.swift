import Foundation
import Testing
@testable import bardesk

@Suite("Claude Code 本机状态栏")
final class QuotaClaudeTests {
    private let home: URL
    private let store: QuotaClaude
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let sample = #"""
        {"session_id":"never-save","workspace":{"current_dir":"/private/project"},
         "context_window":{"used_percentage":99},"rate_limits":{
            "five_hour":{"used_percentage":23.5,"resets_at":1800000600,"extra":"never-save"},
            "seven_day":{"used_percentage":100,"resets_at":1800518400},
            "spend_limit":{"used_percentage":10,"used_usd":77}}}
        """#

    init() throws {
        let home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("bardesk.tests.claude.\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
        self.home = home
        store = QuotaClaude(home: home)
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    @Test("只交付剩余额度和时间，丢弃用户、工作区、上下文、付费额度等其余输入")
    func roundTrip() throws {
        let pipe = Pipe()
        try pipe.fileHandleForWriting.write(contentsOf: Data(sample.utf8))
        try pipe.fileHandleForWriting.close()
        let line = store.statusLine(input: pipe.fileHandleForReading, now: now)
        #expect(line.contains("5h") && line.contains("7d") && !line.contains("never-save"))
        let reading = try store.read(now: now)
        #expect(reading.source == .claude)
        #expect(reading.fetchedAt == now)
        #expect(reading.session == QuotaWindow(percent: 76.5, reset: now.addingTimeInterval(600)))
        #expect(reading.week == QuotaWindow(percent: 0, reset: now.addingTimeInterval(518400)))
        let file = store.cacheURL
        let body = try String(contentsOf: file, encoding: .utf8)
        for field in ["never-save", "session_id", "/private/project", "context_window", "spend_limit", "usd"] {
            #expect(!body.contains(field))
        }
        for (url, mode) in [(file, 0o600), (file.deletingLastPathComponent(), 0o700)] {
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            #expect(attrs[.posixPermissions] as? Int == mode)
        }
        try store.clear()
        try store.clear()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(throws: QuotaIssue.waitingForClaude) { try store.read(now: now) }
    }

    @Test("新会话空事件不冲掉有效值，窗口分别过期，超期缓存不再展示")
    func expiry() throws {
        #expect(throws: QuotaIssue.waitingForClaude) { try store.read(now: now) }
        _ = try store.record(Data(sample.utf8), now: now)
        for input in ["{}", #"{"rate_limits":{}}"#, #"{"rate_limits":{"spend_limit":{"used_percentage":77}}}"#] {
            let title = try store.record(Data(input.utf8), now: now.addingTimeInterval(5))
            #expect(title == "Claude Code")
        }
        let partial = try store.read(now: now.addingTimeInterval(600))
        #expect(partial.session == nil && partial.week?.percent == 0)
        #expect(partial.fetchedAt == now)
        #expect(throws: QuotaIssue.waitingForClaude) { try store.read(now: now.addingTimeInterval(86400)) }
    }

    @Test("按有效字段替换，单窗口可用，布尔值、越界值与过期窗口不能伪造额度")
    func individualWindows() throws {
        _ = try store.record(Data(sample.utf8), now: now)
        let single = #"{"rate_limits":{"five_hour":{"used_percentage":0},"seven_day":{"used_percentage":true}}}"#
        _ = try store.record(Data(single.utf8), now: now)
        let reading = try store.read(now: now)
        #expect(reading.session == QuotaWindow(percent: 100) && reading.week == nil)
        #expect(throws: QuotaIssue.waitingForClaude) { try store.read(now: now.addingTimeInterval(18000)) }
        let week = #"{"rate_limits":{"five_hour":{"used_percentage":29,"resets_at":1800000000},"seven_day":{"used_percentage":70}}}"#
        _ = try store.record(Data(week.utf8), now: now)
        let updated = try store.read(now: now)
        #expect(updated.session == nil && updated.week == QuotaWindow(percent: 30))
        let invalid = #"{"rate_limits":{"five_hour":{"used_percentage":101},"seven_day":{"used_percentage":-1}}}"#
        #expect(try store.record(Data(invalid.utf8), now: now) == "Claude Code")
        #expect(try store.read(now: now) == updated)
        let edge = #"{"rate_limits":{"five_hour":{"used_percentage":99.9},"seven_day":{"used_percentage":0.1}}}"#
        let line = try store.record(Data(edge.utf8), now: now)
        #expect(line.contains("<1%") && line.contains(">99%"))
    }

    @Test("拒绝超长输入、损坏的缓存以及目录和文件软链接")
    func invalidAndLinked() throws {
        let tooLong = Data((sample + String(repeating: " ", count: 1024 * 1024)).utf8)
        #expect(throws: QuotaIssue.invalidResponse) { try store.record(tooLong, now: now) }
        let fm = FileManager.default
        let library = home.appendingPathComponent("Library")
        let other = home.appendingPathComponent("other")
        try fm.createDirectory(at: other, withIntermediateDirectories: false)
        try fm.createSymbolicLink(at: library, withDestinationURL: other)
        #expect(throws: (any Error).self) { try store.record(Data(sample.utf8), now: now) }
        #expect(try fm.contentsOfDirectory(atPath: other.path).isEmpty)
        try fm.removeItem(at: library)
        _ = try store.record(Data(sample.utf8), now: now)
        try Data("broken".utf8).write(to: store.cacheURL)
        #expect(throws: QuotaIssue.waitingForClaude) { try store.read(now: now) }
        let target = other.appendingPathComponent("target")
        try fm.moveItem(at: store.cacheURL, to: target)
        try fm.createSymbolicLink(at: store.cacheURL, withDestinationURL: target)
        #expect(throws: QuotaIssue.waitingForClaude) { try store.read(now: now) }
        #expect(throws: (any Error).self) { try store.record(Data(sample.utf8), now: now) }
        #expect(try String(contentsOf: target, encoding: .utf8) == "broken")
    }
}
