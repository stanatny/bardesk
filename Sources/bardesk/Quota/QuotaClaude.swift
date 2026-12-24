import Darwin
import Foundation

/// Claude Code 的 statusLine 事件在本地送达。只缓存两个订阅窗口，不保存原始会话 JSON。
struct QuotaClaude: Sendable {
    private static let inputLimit = 256 * 1024
    private static let folders = ["Library", "Caches", "com.stanatny.bardesk", "ClaudeQuota"]
    private static let file = "usage.json"
    private let home: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
    }

    var cacheURL: URL {
        Self.folders.reduce(home) { $0.appendingPathComponent($1) }.appendingPathComponent(Self.file)
    }

    private struct Window: Codable {
        let remaining: Double
        let reset: Date?

        init?(_ value: Any?, now: Date) {
            guard let object = value as? QuotaCLI.Object,
                  let used = QuotaCLI.number(object["used_percentage"]), (0...100).contains(used) else { return nil }
            remaining = 100 - used
            if let raw = object["resets_at"], !(raw is NSNull) {
                guard let seconds = QuotaCLI.number(raw), seconds > now.timeIntervalSince1970,
                      seconds < 253_402_300_800 else { return nil }
                reset = Date(timeIntervalSince1970: seconds)
            } else {
                reset = nil
            }
        }

        var label: String {
            if remaining > 0 && remaining < 1 { return "<1%" }
            if remaining > 99 && remaining < 100 { return ">99%" }
            return String(format: "%.0f%%", remaining)
        }

        func reading(at now: Date) -> QuotaWindow? {
            guard (0...100).contains(remaining), reset.map({ $0 > now }) ?? true else { return nil }
            return QuotaWindow(percent: remaining, reset: reset)
        }
    }

    private struct Snapshot: Codable {
        let received: Date
        let fiveHour: Window?
        let sevenDay: Window?
    }

    /// 官方命令经 stdin 推送事件，可能分多次写入。错误时也不回显会话内容。
    func statusLine(input: FileHandle = .standardInput, now: Date = Date()) -> String {
        do {
            var data = Data()
            while let part = try input.read(upToCount: min(16384, Self.inputLimit + 1 - data.count)), !part.isEmpty {
                data.append(part)
                if data.count > Self.inputLimit { return "Claude Code" }
            }
            return try record(data, now: now)
        } catch {
            return "Claude Code"
        }
    }

    func record(_ data: Data, now: Date = Date()) throws -> String {
        guard data.count <= Self.inputLimit else { throw QuotaIssue.invalidResponse }
        let limits = try QuotaCLI.json(data)["rate_limits"] as? QuotaCLI.Object
        let short = Window(limits?["five_hour"], now: now)
        let week = Window(limits?["seven_day"], now: now)
        // 新会话首次响应前没有额度。空事件不覆盖其他会话刚送达的有效读数。
        guard short != nil || week != nil else { return "Claude Code" }
        try write(JSONEncoder().encode(Snapshot(received: now, fiveHour: short, sevenDay: week)))
        var labels = ["Claude Code"]
        if let short { labels.append("5h \(short.label) left") }
        if let week { labels.append("7d \(week.label) left") }
        return labels.joined(separator: " · ")
    }

    func read(now: Date = Date()) throws -> QuotaReading {
        guard let dir = try? directory(create: false) else { throw QuotaIssue.waitingForClaude }
        defer { close(dir) }
        let fd = openat(dir, Self.file, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw QuotaIssue.waitingForClaude }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, Self.privateFile(info), info.st_size <= 4096,
              let data = try? file.read(upToCount: 4097), data.count == info.st_size,
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            throw QuotaIssue.waitingForClaude
        }
        // 读取不更新事件时间。即使未提供重置时间，也不能无限展示旧百分比。
        let age = now.timeIntervalSince(snapshot.received)
        guard age >= 0, age < 86400 else { throw QuotaIssue.waitingForClaude }
        let session = age < 18000 ? snapshot.fiveHour?.reading(at: now) : nil
        let week = snapshot.sevenDay?.reading(at: now)
        guard session != nil || week != nil else { throw QuotaIssue.waitingForClaude }
        return QuotaReading(source: .claude, fetchedAt: snapshot.received, session: session, week: week)
    }

    func clear() throws {
        guard let dir = try directory(create: false) else { return }
        defer { close(dir) }
        guard unlinkat(dir, Self.file, 0) == 0 || errno == ENOENT else { throw QuotaIssue.unavailable }
    }

    private static func privateFile(_ info: stat) -> Bool {
        info.st_mode & S_IFMT == S_IFREG && info.st_uid == getuid() && info.st_nlink == 1 && info.st_mode & 0o077 == 0
    }

    /// 只在私有目录内按文件描述符读写，逐级拒绝软链接，避免跳转到外部路径。
    private func directory(create: Bool) throws -> Int32? {
        let flags = O_DIRECTORY | O_NOFOLLOW | O_RDONLY | O_CLOEXEC
        var dir = open(home.path, flags)
        guard dir >= 0 else { throw QuotaIssue.unavailable }
        for name in Self.folders {
            if create && mkdirat(dir, name, 0o700) != 0 && errno != EEXIST {
                close(dir)
                throw QuotaIssue.unavailable
            }
            let next = openat(dir, name, flags)
            let missing = next < 0 && errno == ENOENT
            close(dir)
            if !create && missing { return nil }
            guard next >= 0 else { throw QuotaIssue.unavailable }
            dir = next
        }
        var info = stat()
        guard fstat(dir, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o077 == 0 else {
            close(dir)
            throw QuotaIssue.unavailable
        }
        return dir
    }

    private func write(_ data: Data) throws {
        guard let dir = try directory(create: true) else { throw QuotaIssue.unavailable }
        defer { close(dir) }
        var existing = stat()
        if fstatat(dir, Self.file, &existing, AT_SYMLINK_NOFOLLOW) == 0 {
            guard Self.privateFile(existing) else { throw QuotaIssue.unavailable }
        } else if errno != ENOENT {
            throw QuotaIssue.unavailable
        }
        // 多个终端会话可能并发刷新，读者只能看到完整的一次采样。
        let name = UUID().uuidString
        let fd = openat(dir, name, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw QuotaIssue.unavailable }
        defer { unlinkat(dir, name, 0) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try file.write(contentsOf: data)
        try file.close()
        guard renameat(dir, name, dir, Self.file) == 0 else { throw QuotaIssue.unavailable }
    }
}
