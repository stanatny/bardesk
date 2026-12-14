import Foundation

extension DisplayProfile {
    /// 菜单中只勾选当前正在轮播的分类，另一类保留配置但不表示正在播放。
    func isAutoSwitching(_ kind: WallpaperKind) -> Bool {
        wallpaperKind == kind && !usesVideoWallpaper && activeSlideshow.interval != .off
    }

    /// 自动切换与固定壁纸是两种选择；进入另一类时恢复该类保存的轮播。
    mutating func toggleAutoSwitch(_ kind: WallpaperKind) {
        let wasActive = isAutoSwitching(kind)
        wallpaperKind = kind
        if kind == .dynamic { backgroundMotion = .subtle }
        if wasActive { activeSlideshow.interval = .off }
        else {
            activeSlideshow.resume()
            alignWallpaperToRotation()
        }
    }

    /// 仅在轮播已开启时应用新范围。编辑已暂停的列表不改变当前固定壁纸。
    mutating func alignWallpaperToRotation() {
        guard isAutoSwitching(wallpaperKind) else { return }
        let sequence = BackgroundPolicy.wallpaperIDs(kind: wallpaperKind, selected: activeSlideshow.themes)
        if !sequence.contains(activeWallpaperID), let first = sequence.first { activeWallpaperID = first }
    }

    /// 浏览另一类时可先保存该类的轮播范围，不触发桌面切换。
    mutating func saveRotation(_ ids: [String], for kind: WallpaperKind) {
        if kind == .dynamic { dynamicSlideshow.themes = ids } else { slideshow.themes = ids }
        if kind == wallpaperKind { alignWallpaperToRotation() }
    }

    /// 手动选择固定壁纸只暂停本类轮播，保留顺序、间隔、子集和过渡时长。
    mutating func selectStillWallpaper(_ theme: BackgroundTheme) {
        wallpaperKind = .still
        background = theme.rawValue
        slideshow.interval = .off
    }

    mutating func selectDynamicWallpaper(_ scene: DynamicWallpaper) {
        wallpaperKind = .dynamic
        dynamicWallpaper = scene
        backgroundMotion = .subtle
        dynamicSlideshow.interval = .off
    }
}
