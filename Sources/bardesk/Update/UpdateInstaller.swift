import AppKit
import CryptoKit
import Foundation

/// 更新流程中的失败原因。原始值写入日志；界面文案由 `UpdateFailure` 的扩展另行映射。
enum UpdateFailure: String {
    case network
    case accessDenied
    case rateLimited
    case badResponse
    case noCompatibleAsset
    case missingChecksum
    case checksumMismatch
    case badArchive
    case invalidBundle
    case versionMismatch
    case signatureInvalid
    case notWritable
    case installer
}

/// GitHub Releases 发布记录（只取用得到的字段）
struct ReleaseInfo: Decodable {
    struct Asset: Decodable, Equatable {
        let name: String
        let size: Int
        let browserDownloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name, size
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let draft: Bool
    let prerelease: Bool
    let body: String?
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case draft, prerelease, body, assets
    }
}

/// 一次可安装的更新
struct AvailableUpdate: Equatable {
    /// 版本号（不带 v 前缀），如 "0.2.0"
    let version: String
    let notes: String
    let archive: ReleaseInfo.Asset
    let checksum: ReleaseInfo.Asset
}

enum ReleasePicking {
    /// 从发布记录的附件里挑出更新包与校验和：优先 `bardesk-<版本>-macOS-arm64.zip`，
    /// 其次任一 zip；校验和必须是 `<zip 名>.sha256`。缺一不可。
    static func pick(assets: [ReleaseInfo.Asset], version: String, notes: String) -> AvailableUpdate? {
        let zips = assets.filter { $0.name.lowercased().hasSuffix(".zip") }
        guard !zips.isEmpty else { return nil }
        let preferred = "bardesk-\(version)-macOS-arm64.zip"
        let archive = zips.first { $0.name == preferred } ?? zips[0]
        guard let checksum = assets.first(where: { $0.name == archive.name + ".sha256" }) else { return nil }
        return AvailableUpdate(
            version: version,
            notes: notes,
            archive: archive,
            checksum: checksum
        )
    }

    /// `.sha256` 文件只记录裸文件名（见 RELEASING.md），取第一行的十六进制摘要
    static func parseChecksum(_ text: String) -> String? {
        guard let token = text.split(whereSeparator: { $0.isWhitespace || $0 == "\n" || $0 == "\r" }).first else { return nil }
        let hex = token.lowercased()
        guard hex.count == 64, hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        return hex
    }
}

/// 更新包的校验与安装：摘要、解压、包校验、暂存与替换脚本。不依赖界面，异常路径可以单独演练。
enum UpdateInstaller {
    /// 校验通过、已搬到目标目录旁的待安装更新
    struct Prepared: Equatable {
        let target: URL
        let stagedApp: URL
        let backup: URL
        let staging: URL
    }

    /// 同步执行一个外部命令，返回退出码与合并后的输出
    @discardableResult
    static func run(_ path: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return (127, "launch failed: \(error.localizedDescription)")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// 路径上是否带有下载隔离标记（被隔离的进程下载的文件会继承它）
    static func hasQuarantineFlag(_ url: URL) -> Bool {
        run("/usr/bin/xattr", ["-p", "com.apple.quarantine", url.path]).status == 0
    }

    /// 当前运行的 .app 包；直接运行构建产物（没有包）时为 nil
    static func runningAppBundle() -> URL? {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        return Bundle.main.bundleURL
    }

    /// 目标位置能否安装：必须有 .app 包，且能在它的上级目录里创建、删除文件。
    /// 只读卷（如直接从 DMG 运行）或直接运行构建产物时都不可安装。
    static func isInstallableLocation(_ app: URL?) -> Bool {
        guard let app, app.pathExtension == "app" else { return false }
        let parent = app.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else { return false }
        // 写权限位不足以说明真的能建目录（只读挂载、ACL、沙盒）；实际建一个探测目录再删掉
        let probe = parent.appending(path: ".bardesk-probe-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: probe, withIntermediateDirectories: false)
            try FileManager.default.removeItem(at: probe)
            return true
        } catch {
            return false
        }
    }

    /// 流式计算文件的 SHA-256（小写十六进制）
    static func sha256Hex(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 包的身份信息（来自 `codesign -d --verbose=2`），用来确认更新包与本机运行的是同一套签名身份
    struct SigningIdentity: Equatable {
        let identifier: String?
        let teamIdentifier: String?
        let signature: String?

        static func read(from app: URL) -> SigningIdentity {
            let output = run("/usr/bin/codesign", ["-d", "--verbose=2", app.path]).output
            func value(_ key: String) -> String? {
                guard let range = output.range(of: key + "=") else { return nil }
                return String(output[range.upperBound...].prefix { $0 != Character("\n") })
            }
            return SigningIdentity(identifier: value("Identifier"), teamIdentifier: value("TeamIdentifier"), signature: value("Signature"))
        }
    }

    /// 读 .app 的 Info.plist 字段
    static func plistValue(_ key: String, in app: URL) -> String? {
        guard let data = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        return plist[key] as? String
    }

    enum PrepareError: Error {
        case failed(UpdateFailure, String)
    }

    /// 校验下载的更新包并搬到目标 app 旁的暂存目录。任何一步不过都清掉工作目录并抛出失败原因。
    static func prepare(archive: URL, checksum: URL, version: String, workDirectory: URL) throws -> Prepared {
        func fail(_ reason: UpdateFailure, _ detail: String) -> PrepareError {
            try? FileManager.default.removeItem(at: workDirectory)
            return .failed(reason, detail)
        }
        guard let app = runningAppBundle() else {
            throw fail(.notWritable, "not running from an app bundle")
        }
        guard let checksumText = try? String(contentsOf: checksum, encoding: .utf8),
              let expected = ReleasePicking.parseChecksum(checksumText) else {
            throw fail(.missingChecksum, "unreadable or malformed checksum file")
        }
        let actual = (try? sha256Hex(of: archive)) ?? ""
        guard actual == expected else {
            throw fail(.checksumMismatch, "expected \(expected.prefix(12))… got \(actual.prefix(12))…")
        }
        let extract = workDirectory.appending(path: "extract")
        try? FileManager.default.createDirectory(at: extract, withIntermediateDirectories: true)
        let unpack = run("/usr/bin/ditto", ["-x", "-k", archive.path, extract.path])
        guard unpack.status == 0 else {
            throw fail(.badArchive, "ditto exit \(unpack.status): \(unpack.output.suffix(200))")
        }
        // zip 顶层是 bardesk.app；兼容外面再套一层目录的情况
        let candidates = (try? FileManager.default.contentsOfDirectory(at: extract, includingPropertiesForKeys: nil)) ?? []
        var unpacked = candidates.first { $0.pathExtension == "app" }
        if unpacked == nil {
            for directory in candidates where directory.hasDirectoryPath {
                let inner = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
                if let app = inner.first(where: { $0.pathExtension == "app" }) {
                    unpacked = app
                    break
                }
            }
        }
        guard let unpacked else {
            throw fail(.invalidBundle, "no .app found in archive")
        }
        guard plistValue("CFBundleIdentifier", in: unpacked) == "com.stanatny.bardesk" else {
            throw fail(.invalidBundle, "bundle identifier mismatch")
        }
        guard let bundleVersion = plistValue("CFBundleShortVersionString", in: unpacked), SemVer(bundleVersion) == SemVer(version) else {
            throw fail(.versionMismatch, "bundle version \(plistValue("CFBundleShortVersionString", in: unpacked) ?? "nil") != \(version)")
        }
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", unpacked.path]).status == 0 else {
            throw fail(.signatureInvalid, "codesign --verify failed")
        }
        let current = SigningIdentity.read(from: app)
        let incoming = SigningIdentity.read(from: unpacked)
        guard current == incoming else {
            throw fail(.signatureInvalid, "signing identity differs: \(incoming) vs \(current)")
        }

        // 搬到目标 app 的上级目录里：最后一步 rename 在同一个卷上，是原子的
        let staging = app.deletingLastPathComponent().appending(path: ".bardesk-update-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        } catch {
            throw fail(.notWritable, "cannot create staging directory: \(error.localizedDescription)")
        }
        let stagedApp = staging.appending(path: "bardesk.app")
        let moved = run("/bin/mv", [unpacked.path, stagedApp.path])
        guard moved.status == 0 else {
            try? FileManager.default.removeItem(at: staging)
            try? FileManager.default.removeItem(at: workDirectory)
            throw PrepareError.failed(.installer, "cannot stage update: \(moved.output.suffix(200))")
        }
        try? FileManager.default.removeItem(at: workDirectory)
        Log.info("update prepared version=\(version) quarantined(running=\(hasQuarantineFlag(app)) staged=\(hasQuarantineFlag(stagedApp)))")
        return Prepared(target: app, stagedApp: stagedApp, backup: staging.appending(path: "previous.app"), staging: staging)
    }

    // MARK: - 替换脚本

    /// 写出独立于应用进程运行的替换脚本：等旧进程退出 → 移走旧版备份 → 原子移入新版 →
    /// 失败回滚备份 → 重新启动。路径全部通过参数传入，不拼进脚本文本。
    static func writeScript(to url: URL, logFile: URL) throws {
        let script = """
        #!/bin/sh
        # bardesk 更新替换脚本：由应用在校验通过后启动，独立于应用进程运行。
        # 用法: replace.sh <目标 app> <暂存的新 app> <备份路径> <暂存目录> <旧进程 PID> <日志文件> <重启方式 open|exec> <故障注入>
        set -u
        TARGET="$1"; NEW="$2"; BACKUP="$3"; STAGING="$4"; OLD_PID="$5"; LOG="$6"; REOPEN="$7"; FAULT="$8"
        log() { printf '%s %s\\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG"; }
        # 故障注入只用于演练；回滚后重新启动的旧版不应再次自动安装，所以去掉这两个演练开关
        if [ -n "${FAULT:-}" ]; then
            REOPEN_ENV="/usr/bin/env -u BARDESK_UPDATE_AUTO_INSTALL -u BARDESK_UPDATE_FAULT"
        else
            REOPEN_ENV="/usr/bin/env"
        fi
        reopen() {
            if [ "$REOPEN" = "exec" ]; then
                $REOPEN_ENV "$TARGET/Contents/MacOS/bardesk" >/dev/null 2>&1 &
                log "relaunched pid=$!"
            else
                log "relaunching via LaunchServices"
                /usr/bin/open "$TARGET"
            fi
        }
        log "start target=$TARGET oldPid=$OLD_PID reopen=$REOPEN fault=${FAULT:-none}"

        # 等旧进程退出（最多 30 秒）
        i=0
        while [ "$i" -lt 150 ] && kill -0 "$OLD_PID" 2>/dev/null; do
            sleep 0.2
            i=$((i + 1))
        done
        if kill -0 "$OLD_PID" 2>/dev/null; then
            log "abort: old process still running after 30s"
            rm -rf "$STAGING"
            exit 4
        fi

        if ! mv "$TARGET" "$BACKUP"; then
            log "abort: cannot move the running app aside"
            rm -rf "$STAGING"
            exit 2
        fi
        log "previous version moved to backup"

        if [ "$FAULT" = "swap" ]; then
            log "fault injected: swap failure -> rolling back"
            mv "$BACKUP" "$TARGET" && log "rolled back to previous version" || log "rollback failed; backup kept at $BACKUP"
            rm -rf "$STAGING"
            reopen
            exit 3
        fi

        if mv "$NEW" "$TARGET"; then
            log "new version moved into place"
            if [ "$FAULT" = "post-swap" ]; then
                log "fault injected: post-swap failure -> rolling back"
                mv "$TARGET" "$NEW"
                mv "$BACKUP" "$TARGET" && log "rolled back to previous version" || log "rollback failed; backup kept at $BACKUP"
                rm -rf "$STAGING"
                reopen
                exit 3
            fi
            # 更新包已通过 SHA-256 与代码签名校验；去掉下载隔离标记，ad-hoc 签名的新版才不会被 Gatekeeper 拦在启动之外
            /usr/bin/xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
            rm -rf "$BACKUP" "$STAGING"
            log "update installed"
            reopen
            exit 0
        fi

        log "cannot move the new app into place -> rolling back"
        mv "$BACKUP" "$TARGET" && log "rolled back to previous version" || log "rollback failed; backup kept at $BACKUP"
        rm -rf "$STAGING"
        reopen
        exit 3
        """
        try script.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        if !FileManager.default.fileExists(atPath: logFile.path) {
            FileManager.default.createFile(atPath: logFile.path, contents: nil)
        }
    }
}
