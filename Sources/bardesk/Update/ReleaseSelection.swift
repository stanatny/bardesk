import Foundation

/// 列表可能按发布时间排列；从当前版本可接收的 Alpha / 正式版中挑最高语义版本。
enum ReleaseSelection: Equatable {
    case upToDate
    case available(AvailableUpdate)
    case missingAssets(version: String)

    static func select(releases: [ReleaseInfo], current: SemVer, includeAlpha: Bool? = nil) -> ReleaseSelection {
        let newer = releases.compactMap { release -> (release: ReleaseInfo, version: SemVer)? in
            guard VersionPolicy.shouldOffer(tag: release.tagName, draft: release.draft,
                                            prerelease: release.prerelease, current: current,
                                            includeAlpha: includeAlpha),
                  let version = SemVer(release.tagName) else { return nil }
            return (release, version)
        }
        guard let latest = newer.max(by: { $0.version < $1.version }) else { return .upToDate }
        let version = latest.version.description
        // 最新版附件还没上传完整时明确失败，不能把旧包或「已是最新」当作检查结果。
        guard let update = ReleasePicking.pick(assets: latest.release.assets, version: version,
                                               notes: latest.release.body ?? "") else {
            return .missingAssets(version: version)
        }
        return .available(update)
    }
}
