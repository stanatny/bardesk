import Foundation

extension QuotaSource {
    var command: String? {
        switch self {
        case .codex: return "codex"
        case .traeX: return "traex"
        case .kimi: return "kimi"
        case .copilot: return "copilot"
        case .tencent, .tencentHY: return "tccli"
        case .arkCoding, .arkAgent: return "arkcli"
        case .antigravity, .antigravityClaude: return "agy"
        default: return nil
        }
    }
}

/// 路径属于本机的 CLI，不写进屏幕适配档。手选位置失效时不自动执行另一份程序。
struct QuotaCLILocator {
    var home = FileManager.default.homeDirectoryForCurrentUser
    var systemBins = ["/opt/homebrew/bin", "/usr/local/bin"]
    var applications: URL? = URL(fileURLWithPath: "/Applications")
    var defaults = BardeskDefaults.standard

    func saved(_ source: QuotaSource) -> URL? {
        guard let command = source.command, let path = defaults.string(forKey: "quota.cli.\(command)"),
              path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path)
    }

    func save(_ custom: URL?, for source: QuotaSource) {
        guard let command = source.command else { return }
        defaults.set(custom?.path, forKey: "quota.cli.\(command)")
    }

    func selection(_ url: URL, for source: QuotaSource) -> URL? {
        guard url.isFileURL, let command = source.command else { return nil }
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) else { return nil }
        if !directory.boolValue { return Self.validated(url, for: source) }
        let bin = source == .codex && url.lastPathComponent == "Codex.app"
            ? url.appendingPathComponent("Contents/Resources") : url
        return Self.validated(bin.appendingPathComponent(command), for: source)
    }

    /// 保留入口路径以便 npm 找到同目录的 node，权限检查则针对链接的最终目标。
    static func validated(_ url: URL, for source: QuotaSource) -> URL? {
        guard url.isFileURL, url.lastPathComponent == source.command,
              !url.path.contains(":"), url.path.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: url.path),
              let attrs = try? fm.attributesOfItem(atPath: url.resolvingSymlinksInPath().path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let uid = (attrs[.ownerAccountID] as? NSNumber)?.uint32Value, uid == getuid() || uid == 0,
              let mode = attrs[.posixPermissions] as? Int, mode & 0o002 == 0 else { return nil }
        return url
    }

    func locate(_ source: QuotaSource, custom: URL?) -> URL? {
        guard let command = source.command else { return nil }
        if let custom { return Self.validated(custom, for: source) }

        // Finder 不读取终端的启动脚本。只探测已知安装位置，不执行 shell 或搜索工作目录。
        func find(in bin: URL) -> URL? {
            Self.validated(bin.appendingPathComponent(command), for: source)
        }
        if let url = find(in: home.appendingPathComponent(".local/bin")) { return url }
        for bin in systemBins {
            if let url = find(in: URL(fileURLWithPath: bin)) { return url }
        }
        // 与已发布版保持相同优先级，不能因新增路径改变现有用户使用的 CLI。
        var bins = [".npm-global/bin", ".bun/bin"]
        switch source {
        case .codex:
            bins.append(".codex/packages/standalone/current/bin")
        case .traeX: bins.append(".trae/bin")
        case .copilot, .tencent, .tencentHY: break
        case .arkCoding, .arkAgent: bins += [".local/share/arkcli/bin", ".local/share/arkcli-npm/volc/bin"]
        case .kimi: bins.append(".kimi-code/bin")
        case .antigravity, .antigravityClaude: bins.append(".antigravity/bin")
        default: return nil
        }
        for bin in bins {
            if let url = find(in: home.appendingPathComponent(bin)) { return url }
        }
        if source == .codex {
            if let applications, let cli = find(in: applications.appendingPathComponent("Codex.app/Contents/Resources")) {
                return cli
            }
            for bin in [".codex/bin", "Applications/Codex.app/Contents/Resources"] {
                if let url = find(in: home.appendingPathComponent(bin)) { return url }
            }
        }
        for bin in [".npm-packages/bin", ".volta/bin", "Library/pnpm", ".local/share/pnpm", "bin"] {
            if let url = find(in: home.appendingPathComponent(bin)) { return url }
        }

        var roots = [
            (".nvm/versions/node", "bin"), (".config/nvm/versions/node", "bin"),
            ("Library/Application Support/fnm/node-versions", "installation/bin"),
            (".local/share/fnm/node-versions", "installation/bin"),
            (".local/share/mise/installs/node", "bin"), (".asdf/installs/nodejs", "bin")
        ]
        if source.isTencent { roots.append(("Library/Python", "bin")) }
        for (root, bin) in roots {
            let base = home.appendingPathComponent(root)
            guard let versions = try? FileManager.default.contentsOfDirectory(atPath: base.path) else { continue }
            let ordered = versions.filter { $0.wholeMatch(of: #/^v?[0-9]+(\.[0-9]+)*$/#) != nil }
                .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            for version in ordered {
                if let url = find(in: base.appendingPathComponent(version).appendingPathComponent(bin)) { return url }
            }
        }
        // 自装 Node 的 npm 全局入口。放在最后，保留既有安装的查找顺序。
        if source == .codex { return find(in: home.appendingPathComponent("local/node/bin")) }
        return nil
    }
}
