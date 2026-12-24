import Darwin
import Foundation

/// 只在后台队列使用。总时限同时覆盖启动消息、通知与应答，避免异常 CLI 阻塞下一次刷新。
final class QuotaCLIProcess {
    private let child = Process()
    private let output = Pipe()
    private let input: Pipe?
    private var buffer = Data()
    private var remainingBytes = 1_048_576
    private let deadline: TimeInterval

    init(_ executable: URL, arguments: [String], interactive: Bool = false, timeout: TimeInterval = 22,
         traeHome: URL? = nil) throws {
        deadline = ProcessInfo.processInfo.systemUptime + timeout
        input = interactive ? Pipe() : nil
        let home = FileManager.default.homeDirectoryForCurrentUser
        child.executableURL = executable
        child.arguments = arguments
        child.currentDirectoryURL = home
        child.environment = [
            "HOME": home.path, "USER": NSUserName(), "LANG": "en_US.UTF-8",
            "PATH": QuotaCLI.runtimePath(executable),
            "NO_COLOR": "1"
        ]
        if executable.lastPathComponent == "arkcli" { child.environment?["ARKCLI_NO_UPDATE_NOTIFIER"] = "1" }
        if executable.lastPathComponent == "traex", let traeHome {
            child.environment?["TRAE_HOME"] = traeHome.path
            child.environment?["TRAECLI_HOME"] = traeHome.appendingPathComponent("cli").path
        }
        child.standardInput = input ?? (FileHandle.nullDevice as Any)
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        if let fd = input?.fileHandleForWriting.fileDescriptor {
            // 命令意外退出后，向已关闭的管道写入只能让本次查询失败。
            guard fcntl(fd, F_SETNOSIGPIPE, 1) != -1, fcntl(fd, F_SETFL, O_NONBLOCK) != -1 else {
                throw QuotaIssue.unavailable
            }
        }
        do { try child.run() } catch { throw QuotaIssue.unavailable }
    }

    var running: Bool { child.isRunning }

    func stop() {
        try? input?.fileHandleForWriting.close()
        try? output.fileHandleForReading.close()
        guard child.isRunning else { return }
        child.terminate()
        let limit = ProcessInfo.processInfo.systemUptime + 0.6
        while child.isRunning && ProcessInfo.processInfo.systemUptime < limit {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if child.isRunning { kill(child.processIdentifier, SIGKILL) }
    }

    func write(_ message: [String: Any], framed: Bool = false) throws {
        guard let handle = input?.fileHandleForWriting,
              var data = try? JSONSerialization.data(withJSONObject: message) else { throw QuotaIssue.invalidResponse }
        if framed {
            data.insert(contentsOf: "Content-Length: \(data.count)\r\n\r\n".utf8, at: data.startIndex)
        } else {
            data.append(10)
        }
        do { try handle.write(contentsOf: data) } catch { throw QuotaIssue.unavailable }
    }

    /// Copilot SDK 的标准输入输出按字节长度分帧。保留一次读取中多出的后续帧，沿用总字节和时间上限。
    func frame() throws -> [String: Any] {
        let separator = Data("\r\n\r\n".utf8)
        let prefix = "content-length:"
        while buffer.range(of: separator) == nil {
            guard buffer.count <= 4096, try receive() else { throw QuotaIssue.invalidResponse }
        }
        guard let boundary = buffer.range(of: separator), boundary.lowerBound - buffer.startIndex <= 4096,
              let header = String(data: buffer[..<boundary.lowerBound], encoding: .ascii)?.lowercased(),
              header.hasPrefix(prefix) else { throw QuotaIssue.invalidResponse }
        let digits = header.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
        guard digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let count = Int(digits), count > 0,
              count <= remainingBytes + buffer.endIndex - boundary.upperBound else { throw QuotaIssue.invalidResponse }
        let end = boundary.upperBound + count
        while buffer.endIndex < end {
            guard try receive() else { throw QuotaIssue.invalidResponse }
        }
        let payload = buffer[boundary.upperBound..<end]
        buffer.removeSubrange(..<end)
        return try QuotaCLI.json(payload)
    }

    func line() throws -> [String: Any] {
        while true {
            if let newline = buffer.firstIndex(of: 10) {
                let slice = buffer[..<newline]
                buffer.removeSubrange(...newline)
                return try QuotaCLI.json(slice)
            }
            guard try receive() else { throw QuotaIssue.unavailable }
        }
    }

    func finish() throws -> (status: Int32, data: Data) {
        while try receive() {}
        while child.isRunning {
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw QuotaIssue.timeout }
            Thread.sleep(forTimeInterval: 0.01)
        }
        guard child.terminationReason == .exit else { throw QuotaIssue.unavailable }
        return (child.terminationStatus, buffer)
    }

    private func receive() throws -> Bool {
        let fd = output.fileHandleForReading.fileDescriptor
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        while true {
            let left = deadline - ProcessInfo.processInfo.systemUptime
            guard left > 0 else { throw QuotaIssue.timeout }
            let result = poll(&descriptor, 1, Int32(ceil(left * 1000)))
            if result == 0 { throw QuotaIssue.timeout }
            if result < 0 && errno == EINTR { continue }
            guard result > 0 else { throw QuotaIssue.unavailable }
            var bytes = [UInt8](repeating: 0, count: 16_384)
            let count = Darwin.read(fd, &bytes, bytes.count)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw QuotaIssue.unavailable }
            guard count <= remainingBytes else { throw QuotaIssue.invalidResponse }
            remainingBytes -= count
            buffer.append(contentsOf: bytes.prefix(count))
            return count > 0
        }
    }
}
