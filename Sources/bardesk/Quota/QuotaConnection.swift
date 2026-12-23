import Foundation

extension Notification.Name {
    static let quotaRefreshRequested = Notification.Name("bardesk.quota.refresh")
    static let quotaTurnPage = Notification.Name("bardesk.quota.page")
}

/// 两个只读入口均只输出白名单字段。默认只读本地文件，适配档不能指定命令、密钥或远端 URL。
enum QuotaConnection {
    enum Failure: Error { case unavailable, excessiveSize, invalidResponse }
    private static let limit = 1_048_576
    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static var script: URL {
        home.appendingPathComponent(".agents/skills/ai-account-usage/scripts/quota_snapshot.py")
            .resolvingSymlinksInPath()
    }
    private static var snapshot: URL {
        home.appendingPathComponent("Library/Application Support/bardesk/usage.json")
    }

    static var helperInstalled: Bool { trusted(script) && FileManager.default.isExecutableFile(atPath: "/usr/bin/python3") }

    private static func trusted(_ url: URL) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              let mode = attrs[.posixPermissions] as? Int, mode & 0o022 == 0 else { return false }
        return true
    }

    static func readFile(_ url: URL) throws -> Data {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw Failure.unavailable }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
              info.st_mode & 0o022 == 0 else { throw Failure.unavailable }
        guard info.st_size <= limit else { throw Failure.excessiveSize }
        return try boundedRead(file)
    }

    private static func boundedRead(_ file: FileHandle) throws -> Data {
        var bytes = Data()
        while let part = try file.read(upToCount: 16384), !part.isEmpty {
            guard bytes.count + part.count <= limit else { throw Failure.excessiveSize }
            bytes.append(part)
        }
        return bytes
    }

    static func read(sources: [QuotaSource], useLocalHelper: Bool) throws -> [QuotaSource: QuotaReading] {
        guard !sources.isEmpty else { return [:] }
        let bytes = try useLocalHelper ? collect(sources) : readFile(snapshot)
        return try QuotaSnapshot.decode(bytes).filter { sources.contains($0.key) }
    }

    static func providers(_ sources: [QuotaSource]) -> [String] {
        var seen = Set<String>()
        return sources.map(\.provider).filter { seen.insert($0).inserted }
    }

    private static func collect(_ sources: [QuotaSource]) throws -> Data {
        let path = script
        guard trusted(path) else { throw Failure.unavailable }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-I", "-B", path.path, "--json"] + providers(sources).flatMap { ["--provider", $0] }
        process.currentDirectoryURL = home
        process.environment = [
            "HOME": home.path, "USER": NSUserName(), "LANG": "en_US.UTF-8",
            "PATH": home.path + "/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 200, execute: timeout)
        defer {
            timeout.cancel()
            try? pipe.fileHandleForReading.close()
            if process.isRunning { process.terminate() }
        }
        let bytes = try boundedRead(pipe.fileHandleForReading)
        process.waitUntilExit()
        // 某一项查询失败时，采集器返回 1，其余项目仍可独立使用。
        guard process.terminationReason == .exit, [0, 1].contains(process.terminationStatus) else {
            throw Failure.invalidResponse
        }
        return bytes
    }
}
