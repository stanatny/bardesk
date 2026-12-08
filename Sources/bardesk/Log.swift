import Foundation
import AppKit

/// 文件日志：~/Library/Logs/bardesk/bardesk.log，按 1 MB 轮转保留 5 份；同时镜像到 NSLog
enum Log {
    private static let queue = DispatchQueue(label: "bardesk.log", qos: .utility)
    private static let maxBytes = 1_048_576
    private static let keep = 5

    static var logURL: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/bardesk")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("bardesk.log")
    }

    static func info(_ message: String) { write("INFO ", message) }
    static func warn(_ message: String) { write("WARN ", message) }
    static func error(_ message: String) { write("ERROR", message) }

    private static func write(_ level: String, _ message: String) {
        let line = "\(timestamp()) [\(level)] \(message)\n"
        NSLog("[bardesk] %@", message)
        queue.async {
            let url = logURL
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? Int, size > maxBytes {
                rotate()
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            } else {
                try? line.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }

    private static func rotate() {
        let fm = FileManager.default
        let base = logURL.deletingPathExtension()
        for i in stride(from: keep - 1, through: 1, by: -1) {
            let src = URL(fileURLWithPath: "\(base.path).\(i)")
            let dst = URL(fileURLWithPath: "\(base.path).\(i + 1)")
            try? fm.removeItem(at: dst)
            if fm.fileExists(atPath: src.path) { try? fm.moveItem(at: src, to: dst) }
        }
        try? fm.moveItem(at: logURL, to: URL(fileURLWithPath: "\(base.path).1"))
    }

    private static func timestamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f.string(from: Date())
    }

    /// 在 Finder 中显示日志
    static func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([logURL])
    }
}
