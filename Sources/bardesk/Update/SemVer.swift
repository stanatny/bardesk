import Foundation

/// 版本号里的预发布标识（SemVer 2.0.0 第 9–11 条）：纯数字的按数值比较，且小于文字标识；文字的按字符逐位比较
struct PreReleaseIdentifier: Comparable, Equatable, CustomStringConvertible {
    enum Kind: Equatable {
        case number(Int)
        case text(String)
    }

    let kind: Kind

    init?(_ raw: Substring) {
        guard !raw.isEmpty else { return nil }
        if raw.allSatisfy({ $0.isASCII && $0.isNumber }) {
            guard let value = Int(raw) else { return nil }
            kind = .number(value)
        } else {
            guard raw.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return nil }
            kind = .text(String(raw))
        }
    }

    static func < (lhs: PreReleaseIdentifier, rhs: PreReleaseIdentifier) -> Bool {
        switch (lhs.kind, rhs.kind) {
        case (.number(let x), .number(let y)): return x < y
        case (.number, .text): return true
        case (.text, .number): return false
        case (.text(let x), .text(let y)): return x < y
        }
    }

    var description: String {
        switch kind {
        case .number(let value): return String(value)
        case .text(let value): return value
        }
    }
}

/// 语义化版本号：三段核心版本 `MAJOR.MINOR.PATCH`，可带预发布标识（`0.2.0-alpha.1`）。
/// 对应 docs/RELEASING.md 的版本规范；构建元数据（`+…`）只用于区分构建，不参与比较。
struct SemVer: Comparable, Equatable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int
    /// 预发布标识，按 `.` 拆开；正式版为空数组
    let preRelease: [PreReleaseIdentifier]

    var isPreRelease: Bool { !preRelease.isEmpty }

    /// 解析 `v1.2.3` / `1.2.3` / `1.2`（缺省段按 0）/ `v0.2.0-alpha.1`。
    /// 核心版本的每一段只取前导数字，`1.2.3-beta` 与 `1.2.3-beta.2+build.7` 的核心版本都是 1.2.3；
    /// 预发布标识必须是点分的不为空的字母数字段。一个数字都取不到、或预发布标识为空时返回 nil。
    init?(_ raw: String) {
        var text = Substring(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        while text.first == "v" || text.first == "V" {
            text = text.dropFirst()
        }
        // 先去掉构建元数据，避免其中合法的连字符被误认成预发布分隔符。
        if let buildStart = text.firstIndex(of: "+") {
            text = text[..<buildStart]
        }
        let preReleaseStart = text.firstIndex(of: "-")
        let core = text[..<(preReleaseStart ?? text.endIndex)]
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        var numbers: [Int] = []
        for part in parts.prefix(3) {
            let digits = part.prefix { $0.isASCII && $0.isNumber }
            if let value = Int(digits), !digits.isEmpty {
                numbers.append(value)
            } else if numbers.isEmpty {
                return nil
            } else {
                numbers.append(0)
            }
        }
        guard numbers.count > 0 else { return nil }
        while numbers.count < 3 {
            numbers.append(0)
        }
        major = numbers[0]
        minor = numbers[1]
        patch = numbers[2]

        if let preReleaseStart {
            let tail = text[text.index(after: preReleaseStart)...]
            let identifiers = tail.split(separator: ".", omittingEmptySubsequences: false).compactMap(PreReleaseIdentifier.init)
            // 有连字符却没有合法的预发布标识（如 “0.2.0-” 或 “0.2.0-..”）视为非法
            guard !identifiers.isEmpty, identifiers.count == tail.split(separator: ".", omittingEmptySubsequences: false).count else {
                return nil
            }
            preRelease = identifiers
        } else {
            preRelease = []
        }
    }

    /// 只有核心版本相同才看预发布：预发布版小于正式版；都是预发布时逐个标识比较，短的更小
    static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        let left = (lhs.major, lhs.minor, lhs.patch)
        let right = (rhs.major, rhs.minor, rhs.patch)
        if left != right { return left < right }
        switch (lhs.preRelease.isEmpty, rhs.preRelease.isEmpty) {
        case (true, false): return false
        case (false, true): return true
        case (false, false):
            // 逐个标识比较；前面都相同时，标识少的那版更小（alpha < alpha.1）
            for (left, right) in zip(lhs.preRelease, rhs.preRelease) where left != right {
                return left < right
            }
            return lhs.preRelease.count < rhs.preRelease.count
        case (true, true): return false
        }
    }

    /// 规范写法：核心版本加预发布，不含构建元数据
    var description: String {
        let core = "\(major).\(minor).\(patch)"
        return preRelease.isEmpty ? core : core + "-" + preRelease.map(String.init(describing:)).joined(separator: ".")
    }
}

/// 识别安装包或候选版本所属的通道。其他预发布类型没有隐式回退通道。
enum UpdateChannel: Equatable {
    case stable
    case alpha

    init?(version: SemVer) {
        if !version.isPreRelease {
            self = .stable
        } else if version.preRelease.first?.description == "alpha" {
            self = .alpha
        } else {
            return nil
        }
    }
}

enum VersionPolicy {
    /// 正式版始终可选。未设置偏好时，仅已安装 Alpha 的用户继续接收 Alpha。
    /// 允许 Alpha 也不放宽草稿、预发布类型或 GitHub 标记校验。
    static func shouldOffer(
        tag: String, draft: Bool, prerelease: Bool, current: SemVer?, includeAlpha: Bool? = nil
    ) -> Bool {
        guard !draft, let current, let offered = SemVer(tag),
              let currentChannel = UpdateChannel(version: current),
              let offeredChannel = UpdateChannel(version: offered),
              prerelease == (offeredChannel == .alpha),
              offeredChannel == .stable || (includeAlpha ?? (currentChannel == .alpha)) else { return false }
        return offered > current
    }
}
