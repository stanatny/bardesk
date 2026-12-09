import Foundation

/// 资源查找：SPM 把 Resources 目录打进嵌套 bundle（bardesk_bardesk.bundle），这里统一遍历 Bundle.main 与其下的 *.bundle
enum Resources {
    private static let bundles: [Bundle] = {
        var directories: [URL] = []
        // 打包后的 .app：资源位于 Contents/Resources；直接运行构建产物：资源 bundle 与可执行文件同目录
        if let resource = Bundle.main.resourceURL?.resolvingSymlinksInPath() {
            directories.append(resource)
        }
        if let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() {
            directories.append(executable.deletingLastPathComponent())
        }
        var seen = Set<String>()
        var result: [Bundle] = [Bundle.main]
        for directory in directories {
            // SwiftPM 的新构建布局里 .build/release 是指向 out/Products/Release 的符号链接：
            // 必须解析真实路径并按「目录 URL」处理，否则 Foundation 会把它当作普通文件、列不出内容，
            // 背景图会静默回退成素色
            let url = URL(fileURLWithPath: directory.path, isDirectory: true)
            guard seen.insert(url.path).inserted,
                  let children = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else { continue }
            result.append(contentsOf: children.filter { $0.pathExtension == "bundle" }.compactMap(Bundle.init(url:)))
        }
        return result
    }()

    static func url(forResource name: String, withExtension ext: String, subdirectory: String? = "Resources") -> URL? {
        for bundle in bundles {
            if let url = bundle.url(forResource: name, withExtension: ext, subdirectory: subdirectory) { return url }
            if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        }
        // 单元测试进程的 Bundle.main 是工具链里的测试运行器，上面两条路径都找不到；
        // 这时改用 SwiftPM 为本模块生成的资源包访问器（它在找不到时会直接中止，所以只在测试运行器里用）
        if Bundle.main.executableURL?.lastPathComponent == "swiftpm-testing-helper" {
            let module = Bundle.module
            if let url = module.url(forResource: name, withExtension: ext, subdirectory: subdirectory) { return url }
            return module.url(forResource: name, withExtension: ext)
        }
        return nil
    }
}
