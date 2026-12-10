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
            // 素色、自定义图或子集外的当前图立即进入轮播目录，避免开启后长时间没有反馈。
            let sequence = BackgroundPolicy.wallpaperIDs(kind: kind, selected: activeSlideshow.themes)
            if !sequence.contains(activeWallpaperID), let first = sequence.first { activeWallpaperID = first }
        }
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
