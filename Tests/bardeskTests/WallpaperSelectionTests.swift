import Foundation
import Testing
@testable import bardesk

@Suite("壁纸菜单选择与轮播恢复")
struct WallpaperSelectionTests {
    @Test("暂停与重启保留自定义间隔、顺序、子集和过渡；重启后仍能恢复")
    func resumeAfterFixedSelection() throws {
        var profile = DisplayProfile()
        profile.wallpaperKind = .still
        profile.slideshow = SlideshowConfig(interval: .custom, themes: ["aurora", "nebula"],
                                             order: .shuffle, customSeconds: 45, transitionSeconds: 3)
        profile.selectStillWallpaper(.nebula)
        #expect(!profile.isAutoSwitching(.still))
        #expect(profile.slideshow.interval == .off && profile.slideshow.resumeInterval == .custom)
        var restored = try JSONDecoder().decode(DisplayProfile.self, from: JSONEncoder().encode(profile))
        restored.toggleAutoSwitch(.still)
        #expect(restored.isAutoSwitching(.still))
        #expect(restored.slideshow.seconds == 45 && restored.slideshow.order == .shuffle)
        #expect(restored.slideshow.themes == ["aurora", "nebula"] && restored.slideshow.transitionSeconds == 3)
        restored.toggleAutoSwitch(.still)
        #expect(restored.slideshow.interval == .off)
        restored.toggleAutoSwitch(.still)
        #expect(restored.slideshow.seconds == 45)
    }

    @Test("切换到另一类恢复已保存设置，勾选状态只属于当前类，本地视频可退出")
    func categoryIsolation() {
        var profile = DisplayProfile()
        profile.wallpaperKind = .still
        profile.slideshow = SlideshowConfig(interval: .minutes30, themes: ["nebula"], transitionSeconds: 4)
        profile.dynamicSlideshow = SlideshowConfig(interval: .onWake, themes: ["dynamic-ocean"], order: .shuffle)
        let savedStill = profile.slideshow
        profile.toggleAutoSwitch(.dynamic)
        #expect(profile.isAutoSwitching(.dynamic) && !profile.isAutoSwitching(.still))
        #expect(profile.dynamicSlideshow.interval == .onWake && profile.slideshow == savedStill)
        profile.selectDynamicWallpaper(.corona)
        #expect(!profile.isAutoSwitching(.dynamic) && profile.slideshow == savedStill)
        profile.backgroundMotion = .video
        #expect(profile.usesVideoWallpaper)
        profile.toggleAutoSwitch(.still)
        #expect(profile.backgroundMotion == .video && !profile.usesVideoWallpaper)
        profile.wallpaperKind = .dynamic
        #expect(profile.usesVideoWallpaper)
        profile.toggleAutoSwitch(.dynamic)
        #expect(!profile.usesVideoWallpaper && profile.isAutoSwitching(.dynamic))
        #expect(profile.dynamicSlideshow.interval == .onWake && profile.dynamicSlideshow.order == .shuffle)
        profile.toggleAutoSwitch(.still)
        #expect(profile.isAutoSwitching(.still) && profile.slideshow == savedStill)
    }

    @Test("旧配置和损坏的恢复字段使用合理间隔，首次开启为 15 分钟")
    func migrationDefaults() throws {
        for json in [#"{}"#, #"{"interval":"off","resumeInterval":"off"}"#,
                     #"{"interval":"off","resumeInterval":5}"#] {
            var config = try JSONDecoder().decode(SlideshowConfig.self, from: Data(json.utf8))
            config.resume()
            #expect(config.interval == .minutes15)
        }
        var oldActive = try JSONDecoder().decode(SlideshowConfig.self,
            from: Data(#"{"interval":"hourly"}"#.utf8))
        oldActive.interval = .off
        oldActive.resume()
        #expect(oldActive.interval == .hourly)
        var profile = DisplayProfile()
        profile.toggleAutoSwitch(.still)
        #expect(profile.slideshow.interval == .minutes15)
        #expect(profile.dynamicSlideshow.interval == .off)
    }

    @Test("从素色或轮播范围外开启时立即进入本类目录")
    func enterRotationCatalog() {
        var profile = DisplayProfile()
        profile.selectStillWallpaper(.solid)
        profile.slideshow.themes = ["nebula", "aurora"]
        profile.toggleAutoSwitch(.still)
        #expect(["nebula", "aurora"].contains(profile.background))
        profile.dynamicSlideshow.themes = ["dynamic-ocean"]
        profile.toggleAutoSwitch(.dynamic)
        #expect(profile.dynamicWallpaper == .ocean)
        #expect(profile.background != "dynamic-ocean")
    }
}
