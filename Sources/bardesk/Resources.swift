import Foundation

/// 资源查找：SPM 把 Resources 目录打进嵌套 bundle（bardesk_bardesk.bundle），这里统一遍历 Bundle.main 与其下的 *.bundle
enum Resources {
    private static var bundles: [Bundle] {
        var result: [Bundle] = [Bundle.main]
        let fm = FileManager.default
        for dir in [Bundle.main.resourceURL, Bundle.main.executableURL?.deletingLastPathComponent()] {
            guard let dir, let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            result.append(contentsOf: children.filter { $0.pathExtension == "bundle" }.compactMap(Bundle.init(url:)))
        }
        return result
    }

    static func url(forResource name: String, withExtension ext: String, subdirectory: String? = "Resources") -> URL? {
        for bundle in bundles {
            if let url = bundle.url(forResource: name, withExtension: ext, subdirectory: subdirectory) { return url }
            if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        }
        return nil
    }
}
