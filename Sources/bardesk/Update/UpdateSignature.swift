import Foundation
import Security

/// 只在严格验签后比较签名身份。自签证书和临时签名都可能没有 Team ID。
struct UpdateSignature {
    static let bundleID = "com.stanatny.bardesk"

    enum Identity: Equatable {
        case adHoc
        case certificate(leafDER: Data, team: String?, requirement: String)
    }

    let identity: Identity
    /// 交给替换进程复核，限定到此次已经验收的具体构建。
    let installRequirement: String

    init?(identifier: String?, bundleIdentifier: String?, team: String?, adHoc: Bool,
          leafDER: Data?, hasCMS: Bool, requirement: String?, cdHash: Data) {
        guard identifier == Self.bundleID, bundleIdentifier == Self.bundleID, cdHash.count == 20 else { return nil }
        let hash = cdHash.map { String(format: "%02x", $0) }.joined()
        let exactBuild = "cdhash H\"\(hash)\""
        if adHoc {
            guard !hasCMS, leafDER == nil, team == nil else { return nil }
            identity = .adHoc
            installRequirement = exactBuild
        } else {
            // 不能信任更新包自述的要求。即使要求文字完全一样，也须匹配实际签署证书的完整内容。
            guard hasCMS, let leafDER, !leafDER.isEmpty, let requirement, !requirement.isEmpty else { return nil }
            identity = .certificate(leafDER: leafDER, team: team, requirement: requirement)
            installRequirement = "(\(requirement)) and \(exactBuild)"
        }
    }

    static func current() -> Self? {
        var running: SecCode?
        var code: SecStaticCode?
        guard SecCodeCopySelf([], &running) == errSecSuccess, let running,
              SecCodeCheckValidity(running, [], nil) == errSecSuccess,
              SecCodeCopyStaticCode(running, [], &code) == errSecSuccess, let code else { return nil }
        return read(code)
    }

    static func read(from app: URL) -> Self? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return nil }
        return read(code)
    }

    private static func read(_ code: SecStaticCode) -> Self? {
        var result: CFDictionary?
        let validation = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCheckValidity(code, validation, nil) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &result) == errSecSuccess,
              let info = result as? [String: Any],
              let flags = info[kSecCodeInfoFlags as String] as? NSNumber,
              let hash = info[kSecCodeInfoUnique as String] as? Data,
              let plist = info[kSecCodeInfoPList as String] as? [String: Any] else { return nil }
        let adHoc = SecCodeSignatureFlags(rawValue: flags.uint32Value).contains(.adhoc)
        let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate]
        let cms = info[kSecCodeInfoCMS as String] as? Data
        var requirement: CFString?
        if !adHoc {
            var dr: SecRequirement?
            guard SecCodeCopyDesignatedRequirement(code, [], &dr) == errSecSuccess, let dr,
                  SecRequirementCopyString(dr, [], &requirement) == errSecSuccess,
                  SecStaticCodeCheckValidity(code, validation, dr) == errSecSuccess else { return nil }
        }
        return Self(identifier: info[kSecCodeInfoIdentifier as String] as? String,
                    bundleIdentifier: plist["CFBundleIdentifier"] as? String,
                    team: info[kSecCodeInfoTeamIdentifier as String] as? String, adHoc: adHoc,
                    leafDER: certificates?.first.map { SecCertificateCopyData($0) as Data },
                    hasCMS: cms?.isEmpty == false, requirement: requirement as String?, cdHash: hash)
    }
}
