import Foundation
import Testing
@testable import bardesk

@Suite("更新包签名身份")
struct UpdateSignatureTests {
    private func signature(_ hash: UInt8 = 1, identifier: String? = UpdateSignature.bundleID,
                           bundle: String? = UpdateSignature.bundleID, team: String? = nil,
                           adHoc: Bool = false, leaf: Data? = Data([1]), cms: Bool = true,
                           dr: String? = "fixed requirement") -> UpdateSignature? {
        UpdateSignature(identifier: identifier, bundleIdentifier: bundle, team: team, adHoc: adHoc,
                        leafDER: leaf, hasCMS: cms, requirement: dr, cdHash: Data(repeating: hash, count: 20))
    }

    @Test("固定签名允许同证书的新构建，替换时只接受已验收的具体构建")
    func sameSigner() throws {
        let current = try #require(signature(1))
        let update = try #require(signature(2))
        #expect(current.identity == update.identity)
        #expect(current.installRequirement != update.installRequirement)
        #expect(update.installRequirement.contains("fixed requirement"))
    }

    @Test("拒绝同名、同要求但实际证书不同的包，也拒绝要求或团队变化")
    func differentSigner() throws {
        let current = try #require(signature())
        let different = try #require(signature(leaf: Data([2])))
        #expect(current.identity != different.identity)
        #expect(current.identity != signature(dr: "another requirement")?.identity)
        #expect(current.identity != signature(team: "another team")?.identity)
    }

    @Test("临时签名只可互升，固定签名不能降级到临时签名")
    func adHocUpdates() throws {
        let first = try #require(signature(1, adHoc: true, leaf: nil, cms: false, dr: nil))
        let second = try #require(signature(2, adHoc: true, leaf: nil, cms: false, dr: nil))
        #expect(first.identity == second.identity)
        #expect(first.installRequirement != second.installRequirement)
        #expect(first.identity != signature()?.identity)
    }

    @Test("校验对象缺失、签名标识或包标识错误、签名不完整或矛盾均拒绝")
    func unknownSigner() {
        #expect(UpdateSignature.read(from: URL(fileURLWithPath: "/nonexistent/\(UUID()).app")) == nil)
        #expect(signature(identifier: nil) == nil)
        #expect(signature(identifier: "other") == nil)
        #expect(signature(bundle: "other") == nil)
        #expect(signature(leaf: nil) == nil)
        #expect(signature(leaf: Data()) == nil)
        #expect(signature(dr: nil) == nil)
        #expect(signature(cms: false) == nil)
        #expect(signature(adHoc: true) == nil)
        #expect(signature(team: "team", adHoc: true, leaf: nil, cms: false) == nil)
    }
}
