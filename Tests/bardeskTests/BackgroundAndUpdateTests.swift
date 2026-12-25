import AppKit
import Testing
@testable import bardesk

/// 背景引擎规则（档位降级、轮播序列、cover 裁切）与静默更新器（版本比较、发布过滤、
/// 附件选择、校验和解析）的单元测试。只覆盖纯规则，网络与替换脚本的端到端演练见 M2 实现记录。
@Suite("语义化版本与发布过滤")
struct SemVerTests {
    @Test("解析 v 前缀、缺省段与前导数字")
    func parse() {
        #expect(SemVer("v1.2.3") == SemVer("1.2.3"))
        #expect(SemVer("1.2") == SemVer("1.2.0"))
        #expect(SemVer("2") == SemVer("2.0.0"))
        #expect(SemVer("V0.10.0")?.description == "0.10.0")
        #expect(SemVer("v1.2.3.4") == SemVer("1.2.3"))
        #expect(SemVer("latest") == nil)
        #expect(SemVer("") == nil)
        #expect(SemVer("   ") == nil)
    }

    @Test("按三段数字逐位比较")
    func compare() {
        #expect(SemVer("0.2.0")! > SemVer("0.1.9")!)
        #expect(SemVer("1.0.0")! < SemVer("1.0.1")!)
        #expect(SemVer("0.10.0")! > SemVer("0.9.9")!)
        #expect(SemVer("0.2.0") == SemVer("v0.2.0"))
    }

    @Test("预发布版本：解析、写法与大小（alpha.1 < alpha.2 < beta < 正式版）")
    func preRelease() {
        #expect(SemVer("v0.2.0-alpha.1")?.description == "0.2.0-alpha.1")
        #expect(SemVer("0.2.0-alpha.1")?.isPreRelease == true)
        #expect(SemVer("0.2.0")?.isPreRelease == false)
        // 核心版本每一段只取前导数字，构建元数据不参与比较
        #expect(SemVer("1.2.3-beta")?.description == "1.2.3-beta")
        #expect(SemVer("0.2.0-alpha.1+build.5") == SemVer("0.2.0-alpha.1"))
        #expect(SemVer("0.2.0+build.5") == SemVer("0.2.0"))
        #expect(SemVer("0.2.0-") == nil)
        #expect(SemVer("0.2.0-a..b") == nil)
        #expect(SemVer("0.2.0-预发布") == nil)
        #expect(SemVer("0.2.0-alpha.1")! < SemVer("0.2.0-alpha.2")!)
        #expect(SemVer("0.2.0-alpha.10")! > SemVer("0.2.0-alpha.9")!)
        #expect(SemVer("0.2.0-alpha.1")! < SemVer("0.2.0-alpha.beta")!)
        #expect(SemVer("0.2.0-alpha")! < SemVer("0.2.0-alpha.1")!)
        #expect(SemVer("0.2.0-alpha.9")! < SemVer("0.2.0-beta.1")!)
        #expect(SemVer("0.2.0-beta.1")! < SemVer("0.2.0")!)
        #expect(SemVer("0.1.9")! < SemVer("0.2.0-alpha.1")!)
    }

    @Test("勾选后接收更高的 Alpha 或正式版，排除其他预发布类型")
    func policyFromPreRelease() {
        let alpha = SemVer("0.2.0-alpha.1")
        #expect(!VersionPolicy.shouldOffer(tag: "v0.2.0-alpha.2", draft: false, prerelease: true, current: alpha))
        #expect(VersionPolicy.shouldOffer(tag: "v0.2.0", draft: false, prerelease: false, current: alpha, includeAlpha: true))
        #expect(VersionPolicy.shouldOffer(tag: "v0.2.1", draft: false, prerelease: false, current: alpha, includeAlpha: true))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.1.2", draft: false, prerelease: false, current: alpha, includeAlpha: true))
        #expect(VersionPolicy.shouldOffer(tag: "v0.2.0-alpha.2", draft: false, prerelease: true, current: alpha, includeAlpha: true))
        #expect(VersionPolicy.shouldOffer(tag: "v0.3.0-alpha.1", draft: false, prerelease: true, current: alpha, includeAlpha: true))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.3.0-beta.1", draft: false, prerelease: true, current: alpha, includeAlpha: true))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.3.0-alpha.1", draft: true, prerelease: true, current: alpha, includeAlpha: true))
        // 缺少预发布标记也不接受，避免把发布配置错误当作有效更新
        #expect(!VersionPolicy.shouldOffer(tag: "v0.2.0-alpha.1", draft: false, prerelease: false, current: alpha, includeAlpha: true))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.2.0-alpha.2", draft: false, prerelease: false, current: alpha, includeAlpha: true))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.2.0-alpha.1", draft: false, prerelease: true, current: alpha, includeAlpha: true))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.1.9-alpha.9", draft: false, prerelease: true, current: alpha, includeAlpha: true))
    }

    @Test("只提示严格大于当前版本的正式版")
    func policy() {
        let current = SemVer("0.1.2")
        #expect(VersionPolicy.shouldOffer(tag: "v0.2.0", draft: false, prerelease: false, current: current))
        #expect(VersionPolicy.shouldOffer(tag: "0.2.0", draft: false, prerelease: false, current: current))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.1.2", draft: false, prerelease: false, current: current))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.1.1", draft: false, prerelease: false, current: current))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.2.0", draft: true, prerelease: false, current: current))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.2.0", draft: false, prerelease: true, current: current))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.2.0-alpha.1", draft: false, prerelease: false, current: current))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.2.0-beta.1", draft: false, prerelease: false, current: current))
        #expect(!VersionPolicy.shouldOffer(tag: "v0.2.0", draft: false, prerelease: false, current: nil))
    }
}

@Suite("更新包选择与校验和")
struct ReleasePickingTests {
    private func asset(_ name: String, size: Int = 10) -> ReleaseInfo.Asset {
        ReleaseInfo.Asset(name: name, size: size, browserDownloadURL: URL(string: "https://example.invalid/\(name)")!)
    }

    @Test("优先 arm64 包，并绑定同名校验和")
    func picksArm64WithChecksum() throws {
        let picked = ReleasePicking.pick(
            assets: [asset("bardesk-0.2.0-macOS-arm64.dmg"), asset("bardesk-0.2.0-macOS-arm64.zip", size: 900),
                     asset("bardesk-0.2.0-macOS-arm64.zip.sha256"), asset("source.zip")],
            version: "0.2.0", notes: "notes"
        )
        let update = try #require(picked)
        #expect(update.archive.name == "bardesk-0.2.0-macOS-arm64.zip")
        #expect(update.checksum.name == "bardesk-0.2.0-macOS-arm64.zip.sha256")
        #expect(update.version == "0.2.0")
        #expect(update.notes == "notes")
    }

    @Test("检查失败时的状态：已有更新在提示就保持它，否则才是失败态")
    func failedCheckKeepsShownUpdate() throws {
        let update = try #require(ReleasePicking.pick(
            assets: [asset("bardesk-0.2.0-macOS-arm64.zip"), asset("bardesk-0.2.0-macOS-arm64.zip.sha256")],
            version: "0.2.0", notes: ""
        ))
        // 后台每 6 小时查一次，断网时不能把已经检出的更新提示擦掉（菜单栏提示点与首行会跟着消失）
        #expect(UpdateState.afterFailedCheck(previous: .available(update), failure: .network, message: "offline") == .available(update))
        #expect(UpdateState.afterFailedCheck(previous: .needsInstallableLocation(update), failure: .network, message: "offline") == .needsInstallableLocation(update))
        // 没有更新在提示、或之前是别的状态：照常进入失败态
        #expect(UpdateState.afterFailedCheck(previous: nil, failure: .network, message: "offline") == .failed(.network, "offline"))
        #expect(UpdateState.afterFailedCheck(previous: .upToDate(version: "v0.1.2"), failure: .network, message: "offline") == .failed(.network, "offline"))
        // 检查返回前已经开始下载或安装：结果丢弃，不改状态
        #expect(!UpdateState.acceptsCheckResult(in: .downloading(received: 10, total: 100)))
        #expect(!UpdateState.acceptsCheckResult(in: .verifying))
        #expect(!UpdateState.acceptsCheckResult(in: .installing))
        #expect(UpdateState.acceptsCheckResult(in: .checking))
        #expect(UpdateState.acceptsCheckResult(in: .available(update)))
        #expect(UpdateState.acceptsCheckResult(in: .idle))
    }

    @Test("没有 zip 或没有同名校验和都不能装")
    func refusesWithoutPair() {
        #expect(ReleasePicking.pick(assets: [asset("bardesk-0.2.0-macOS-arm64.dmg")], version: "0.2.0", notes: "") == nil)
        #expect(ReleasePicking.pick(assets: [asset("a.zip")], version: "0.2.0", notes: "") == nil)
        #expect(ReleasePicking.pick(
            assets: [asset("a.zip"), asset("b.zip.sha256")], version: "0.2.0", notes: ""
        ) == nil)
    }

    @Test("预发布版本号的更新包按全名匹配")
    func picksPreReleasePackage() throws {
        let picked = ReleasePicking.pick(
            assets: [asset("bardesk-0.2.0-alpha.1-macOS-arm64.dmg"), asset("bardesk-0.2.0-alpha.1-macOS-arm64.zip"),
                     asset("bardesk-0.2.0-alpha.1-macOS-arm64.zip.sha256")],
            version: "0.2.0-alpha.1", notes: ""
        )
        #expect(try #require(picked).archive.name == "bardesk-0.2.0-alpha.1-macOS-arm64.zip")
    }

    @Test("sha256 文件取首个十六进制串，忽略文件名与大小写")
    func parsesChecksum() {
        let digest = String(repeating: "ab", count: 32)
        #expect(ReleasePicking.parseChecksum("\(digest)  bardesk-0.2.0-macOS-arm64.zip\n") == digest)
        #expect(ReleasePicking.parseChecksum("\(digest.uppercased()) *bardesk.zip") == digest)
        #expect(ReleasePicking.parseChecksum("") == nil)
        #expect(ReleasePicking.parseChecksum("not-a-digest file.zip") == nil)
        #expect(ReleasePicking.parseChecksum(String(repeating: "ab", count: 31)) == nil)
    }

    @Test("GitHub latest 响应能解码出需要的字段")
    func decodesRelease() throws {
        let json = #"{"tag_name":"v0.2.0","draft":false,"prerelease":false,"body":"- 更新内容","assets":[{"name":"bardesk-0.2.0-macOS-arm64.zip","size":123,"browser_download_url":"https://example.invalid/a.zip"},{"name":"bardesk-0.2.0-macOS-arm64.zip.sha256","size":80,"browser_download_url":"https://example.invalid/a.sha256"}]}"#
        let release = try JSONDecoder().decode(ReleaseInfo.self, from: Data(json.utf8))
        #expect(release.tagName == "v0.2.0")
        #expect(release.assets.count == 2)
        #expect(release.assets[0].browserDownloadURL.host == "example.invalid")
    }

    @Test("不在 .app 里运行时没有可安装位置")
    func installableLocation() {
        #expect(UpdateInstaller.runningAppBundle() == nil)
        #expect(!UpdateInstaller.isInstallableLocation(nil))
    }
}

@Suite("背景动效规则")
struct BackgroundMotionPolicyTests {
    @Test("常规环境下所选档位原样生效")
    func passesThrough() {
        for motion in BackgroundMotion.allCases {
            #expect(BackgroundPolicy.effectiveMotion(requested: motion, lowPower: false, reduceMotion: false) == motion)
        }
    }

    @Test("低电量：着色器与视频降到轻量动态，轻量动态降到静态")
    func lowPowerDemotion() {
        #expect(BackgroundPolicy.effectiveMotion(requested: .shader, lowPower: true, reduceMotion: false) == .subtle)
        #expect(BackgroundPolicy.effectiveMotion(requested: .video, lowPower: true, reduceMotion: false) == .subtle)
        #expect(BackgroundPolicy.effectiveMotion(requested: .subtle, lowPower: true, reduceMotion: false) == .still)
        #expect(BackgroundPolicy.effectiveMotion(requested: .still, lowPower: true, reduceMotion: false) == .still)
    }

    @Test("减弱动态效果：程序化动效降到静态，用户导入的视频保留")
    func reduceMotionDemotion() {
        #expect(BackgroundPolicy.effectiveMotion(requested: .subtle, lowPower: false, reduceMotion: true) == .still)
        #expect(BackgroundPolicy.effectiveMotion(requested: .shader, lowPower: false, reduceMotion: true) == .still)
        #expect(BackgroundPolicy.effectiveMotion(requested: .video, lowPower: false, reduceMotion: true) == .video)
    }

    @Test("低电量只看电池供电时的电量")
    func lowBattery() {
        #expect(BackgroundPolicy.isLowBattery(capacity: 15, maxCapacity: 100, onBattery: true))
        #expect(BackgroundPolicy.isLowBattery(capacity: 20, maxCapacity: 100, onBattery: true))
        #expect(!BackgroundPolicy.isLowBattery(capacity: 21, maxCapacity: 100, onBattery: true))
        #expect(!BackgroundPolicy.isLowBattery(capacity: 5, maxCapacity: 100, onBattery: false))
        #expect(!BackgroundPolicy.isLowBattery(capacity: 5, maxCapacity: 0, onBattery: true))
    }

    @Test("轮播序列：子集去素色、去重并按内置顺序；空子集取全部主题图")
    func carouselSequence() {
        let all = BackgroundPolicy.carouselThemes(selected: [])
        #expect(all == BackgroundTheme.imageThemes)
        #expect(!all.contains(.solid))
        #expect(all.count == 20)
        #expect(BackgroundTheme.addedInV02.allSatisfy { all.contains($0) })
        let picked = BackgroundPolicy.carouselThemes(selected: ["nebula", "solid", "unknown", "aurora", "nebula"])
        #expect(picked == [.aurora, .nebula])
    }

    @Test("下一张循环推进；当前主题不在序列里时从第一张开始")
    func carouselAdvance() {
        let sequence: [BackgroundTheme] = [.aurora, .nebula, .jadeMist]
        #expect(BackgroundPolicy.nextTheme(after: .aurora, in: sequence) == .nebula)
        #expect(BackgroundPolicy.nextTheme(after: .jadeMist, in: sequence) == .aurora)
        #expect(BackgroundPolicy.nextTheme(after: .solid, in: sequence) == .aurora)
        #expect(BackgroundPolicy.nextTheme(after: .aurora, in: []) == .aurora)
    }

    @Test("轮播间隔：定时间隔换算为秒，关闭与唤醒不计时")
    func slideshowIntervals() {
        #expect(SlideshowInterval.off.seconds == nil)
        #expect(SlideshowInterval.onWake.seconds == nil)
        #expect(SlideshowInterval.minutes15.seconds == 900)
        #expect(SlideshowInterval.minutes30.seconds == 1800)
        #expect(SlideshowInterval.hourly.seconds == 3600)
        #expect(LaunchOverrides.parseSlideshow("15m") == .minutes15)
        #expect(LaunchOverrides.parseSlideshow("WAKE") == .onWake)
        #expect(LaunchOverrides.parseSlideshow("7m") == nil)
    }

    @Test("自定义轮播秒数夹到 10 秒至一天，关闭时不启动计时")
    func customSlideshowIntervals() throws {
        #expect(SlideshowInterval.custom.seconds == nil)
        #expect(SlideshowConfig(interval: .custom, customSeconds: 75).seconds == 75)
        #expect(SlideshowConfig(interval: .custom, customSeconds: -1).seconds == 10)
        #expect(SlideshowConfig(interval: .custom, customSeconds: 999999).seconds == 86400)
        #expect(SlideshowConfig(interval: .custom, customSeconds: .nan).seconds == 300)
        #expect(SlideshowConfig(interval: .off, customSeconds: 10).seconds == nil)
        let old = try JSONDecoder().decode(SlideshowConfig.self, from: Data(#"{"interval":"minutes30","themes":["aurora"]}"#.utf8))
        #expect(old.seconds == 1800 && old.order == .sequential && old.customSeconds == 300)
        let custom = SlideshowConfig(interval: .custom, themes: ["nebula"], order: .shuffle, customSeconds: 45)
        #expect(try JSONDecoder().decode(SlideshowConfig.self, from: JSONEncoder().encode(custom)) == custom)
        let corrupt = try JSONDecoder().decode(SlideshowConfig.self, from: Data(#"{"interval":"custom","order":"unknown","customSeconds":-10}"#.utf8))
        #expect(corrupt.order == .sequential && corrupt.seconds == 10)
    }

    @Test("静态淡化时长兼容旧档，非法字段不会丢掉其它轮播设置")
    func slideshowTransitionMigration() throws {
        let old = try JSONDecoder().decode(SlideshowConfig.self,
            from: Data(#"{"interval":"minutes30","themes":["aurora"],"order":"shuffle"}"#.utf8))
        #expect(old.transitionSeconds == 1.2)
        #expect(old.seconds == 1800 && old.order == .shuffle && old.themes == ["aurora"])
        let invalid = try JSONDecoder().decode(SlideshowConfig.self,
            from: Data(#"{"interval":"custom","customSeconds":45,"transitionSeconds":"slow"}"#.utf8))
        #expect(invalid.transitionSeconds == 1.2 && invalid.seconds == 45)
        let configured = SlideshowConfig(interval: .custom, themes: ["nebula", "aurora"],
                                        order: .shuffle, customSeconds: 20, transitionSeconds: 3.7)
        let decoded = try JSONDecoder().decode(SlideshowConfig.self, from: JSONEncoder().encode(configured))
        #expect(decoded == configured)
    }

    @Test("静态淡化时长为 0 至 10 秒，初始化与后续修改均挡掉非有限值")
    func slideshowTransitionBounds() throws {
        #expect(SlideshowConfig(transitionSeconds: -3).transitionSeconds == 0)
        #expect(SlideshowConfig(transitionSeconds: 50).transitionSeconds == 10)
        #expect(SlideshowConfig(transitionSeconds: .nan).transitionSeconds == 1.2)
        #expect(SlideshowConfig(transitionSeconds: .infinity).transitionSeconds == 1.2)
        var config = SlideshowConfig(transitionSeconds: 2)
        config.transitionSeconds = -.infinity
        #expect(config.transitionSeconds == 1.2)
        config.transitionSeconds = 99
        #expect(config.transitionSeconds == 10)
        config.transitionSeconds = 0
        #expect(config.transitionSeconds == 0)
        let decoded = try JSONDecoder().decode(SlideshowConfig.self,
            from: Data(#"{"transitionSeconds":-1}"#.utf8))
        #expect(decoded.transitionSeconds == 0)
        #expect(try JSONDecoder().decode(SlideshowConfig.self, from: JSONEncoder().encode(config)) == config)
    }

    @Test("过渡时长按屏保存且静态动态设置互不覆盖，调试覆盖只作用于静态")
    func slideshowTransitionIsolation() throws {
        var first = DisplayProfile()
        first.slideshow.transitionSeconds = 4.2
        first.wallpaperKind = .dynamic
        first.activeSlideshow.transitionSeconds = 7
        #expect(first.slideshow.transitionSeconds == 4.2)
        first.wallpaperKind = .still
        #expect(first.activeSlideshow.transitionSeconds == 4.2)
        var second = DisplayProfile()
        second.slideshow.transitionSeconds = 0
        let profiles: [String: DisplayProfile] = ["first": first, "second": second]
        let decoded = try JSONDecoder().decode([String: DisplayProfile].self,
                                               from: JSONEncoder().encode(profiles))
        #expect(decoded["first"]?.slideshow.transitionSeconds == 4.2)
        #expect(decoded["first"]?.dynamicSlideshow.transitionSeconds == 7)
        #expect(decoded["second"]?.slideshow.transitionSeconds == 0)
        let override = first.applying(LaunchOverrides(environment: ["BARDESK_TRANSITION_SECONDS": "2.5"]))
        #expect(override.slideshow.transitionSeconds == 2.5)
        #expect(override.dynamicSlideshow == first.dynamicSlideshow)
        #expect(LaunchOverrides(environment: ["BARDESK_TRANSITION_SECONDS": "99"]).transitionSeconds == 10)
        #expect(LaunchOverrides(environment: ["BARDESK_TRANSITION_SECONDS": "bad"]).transitionSeconds == nil)
    }

    @Test("随机轮播：一轮不重复、相邻不重复、切换子集后不出现旧主题")
    func shuffledSlideshow() {
        var shuffle = BackgroundShuffle()
        let sequence: [BackgroundTheme] = [.aurora, .nebula, .jadeMist, .abyss]
        var current = sequence[0]
        var initial = Set([current])
        for _ in 1..<sequence.count {
            let next = shuffle.next(after: current, in: sequence)
            #expect(next != current)
            initial.insert(next)
            current = next
        }
        #expect(initial == Set(sequence))
        // 第一轮的起始主题已显示；后面的完整抽签袋每轮覆盖全部主题。
        for _ in 0..<4 {
            var seen = Set<BackgroundTheme>()
            for _ in sequence {
                let next = shuffle.next(after: current, in: sequence)
                #expect(next != current)
                seen.insert(next)
                current = next
            }
            #expect(seen == Set(sequence))
        }
        let subset: [BackgroundTheme] = [.arcticGlacier, .solarCorona]
        #expect(subset.contains(shuffle.next(after: current, in: subset)))
        #expect(shuffle.next(after: .aurora, in: []) == .aurora)
        #expect(shuffle.next(after: .aurora, in: [.aurora]) == .aurora)
    }

    @Test("静态与动态轮播目录独立，另一类型标识不会混进当前目录")
    func separateWallpaperCatalogs() {
        let still = BackgroundPolicy.wallpaperIDs(kind: .still, selected: [])
        let dynamic = BackgroundPolicy.wallpaperIDs(kind: .dynamic, selected: [])
        #expect(still == BackgroundTheme.imageThemes.map(\.rawValue))
        #expect(dynamic == [
            "dynamic-aurora", "dynamic-cosmos", "dynamic-corona", "dynamic-ocean",
            "dynamic-mist", "dynamic-koi", "dynamic-drive", "dynamic-prism", "dynamic-dune", "dynamic-beacon",
        ])
        #expect(Set(dynamic).count == 10)
        #expect(Set(still).isDisjoint(with: Set(dynamic)))
        let mixed = ["aurora", "nebula", "dynamic-aurora", "dynamic-orbs", "unknown", "solid"]
        #expect(BackgroundPolicy.wallpaperIDs(kind: .still, selected: mixed) == ["aurora", "nebula"])
        #expect(BackgroundPolicy.wallpaperIDs(kind: .dynamic, selected: mixed) == ["dynamic-aurora", "dynamic-corona"])
        #expect(BackgroundPolicy.wallpaperIDs(kind: .dynamic, selected: ["nebula"]).isEmpty)
        #expect(BackgroundPolicy.wallpaperIDs(kind: .still, selected: ["dynamic-orbs"]).isEmpty)
        #expect(BackgroundPolicy.nextDynamicWallpaper(after: .aurora, in: DynamicWallpaper.allCases) == .cosmos)
        #expect(BackgroundPolicy.nextDynamicWallpaper(after: .cosmos, in: DynamicWallpaper.allCases) == .corona)
        #expect(BackgroundPolicy.nextDynamicWallpaper(after: .ocean, in: DynamicWallpaper.allCases) == .mist)
        #expect(BackgroundPolicy.nextDynamicWallpaper(after: .beacon, in: DynamicWallpaper.allCases) == .aurora)
        let oldSubset = BackgroundPolicy.dynamicWallpapers(selected: Array(dynamic.prefix(4)))
        #expect(BackgroundPolicy.nextDynamicWallpaper(after: .ocean, in: oldSubset) == .aurora)
    }

    @Test("六款新动态壁纸可保存、恢复并使用独立海报，双语名称各不相同")
    func generatedPostersAndSelection() throws {
        let scenes = DynamicWallpaper.allCases
        for table in [L10nTable(lang: .zhHans), L10nTable(lang: .en)] {
            #expect(Set(scenes.map { $0.title(table) }).count == scenes.count)
        }
        for scene in scenes.dropFirst(4) {
            var profile = DisplayProfile()
            profile.selectDynamicWallpaper(scene)
            let stored = try JSONEncoder().encode(profile)
            let restored = try JSONDecoder().decode(DisplayProfile.self, from: stored)
            #expect(restored.activeWallpaperID == scene.id)
            let url = try #require(BackdropImageStore.resourceURL(for: scene.id, regular: false))
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(image.width == 1920 && image.height == 480)
        }
    }

    @Test("月泉古城沿用旧轮播标识，城景与窗灯按原始像素坐标对齐")
    func oasisMaterials() throws {
        let scene = try #require(DynamicWallpaper.resolve("dynamic-dune"))
        #expect(scene.title(L10nTable(lang: .zhHans)) == "月泉古城")
        for layer in ["oasis-city", "oasis-lights"] {
            let url = try #require(Resources.url(forResource: layer, withExtension: "webp"))
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(image.width == 2172 && image.height == 724)
        }
    }

    @Test("旧光球及地平线选择与动态轮播子集迁移到日冕，保留静态一侧和时间")
    func retiredWallpapersMigrateToCorona() throws {
        let json = #"{"wallpaperKind":"dynamic","dynamicWallpaper":"dynamic-orbs","background":"nebula","slideshow":{"interval":"hourly","themes":["nebula"]},"dynamicSlideshow":{"interval":"custom","themes":["dynamic-orbs","dynamic-cosmos","dynamic-horizon","dynamic-corona","nebula"],"order":"shuffle","customSeconds":45}}"#
        let profile = try JSONDecoder().decode(DisplayProfile.self, from: Data(json.utf8))
        #expect(profile.dynamicWallpaper == .corona)
        #expect(profile.activeWallpaperID == "dynamic-corona")
        #expect(profile.dynamicSlideshow.themes == ["dynamic-corona", "dynamic-cosmos", "nebula"])
        #expect(profile.dynamicSlideshow.seconds == 45 && profile.dynamicSlideshow.order == .shuffle)
        #expect(profile.background == "nebula" && profile.slideshow.interval == .hourly)
        #expect(BackgroundPolicy.wallpaperIDs(kind: .dynamic, selected: profile.dynamicSlideshow.themes) == ["dynamic-cosmos", "dynamic-corona"])
        #expect(BackgroundPolicy.wallpaperIDs(kind: .still, selected: ["dynamic-orbs"]).isEmpty)
        #expect(try JSONDecoder().decode(DisplayProfile.self, from: JSONEncoder().encode(profile)) == profile)
    }

    @Test("动态壁纸旧标识可解析，新编码只写新标识；未知项不误触发全选")
    func dynamicWallpaperIdentifierCompatibility() throws {
        let old = try JSONDecoder().decode(DynamicWallpaper.self, from: Data(#""dynamic-orbs""#.utf8))
        #expect(old == .corona)
        #expect(String(decoding: try JSONEncoder().encode(old), as: UTF8.self) == #""dynamic-corona""#)
        #expect(DynamicWallpaper.resolve("dynamic-orbs") == .corona)
        #expect(DynamicWallpaper.resolve("dynamic-horizon") == .corona)
        let oldHorizon = try JSONDecoder().decode(DynamicWallpaper.self, from: Data(#""dynamic-horizon""#.utf8))
        #expect(oldHorizon == .corona)
        #expect(DynamicWallpaper.resolve("dynamic-ocean") == .ocean)
        #expect(DynamicWallpaper.resolve("unknown") == nil)
        #expect(BackgroundPolicy.wallpaperIDs(kind: .dynamic, selected: ["dynamic-orbs", "dynamic-orbs"]) == ["dynamic-corona"])
        #expect(BackgroundPolicy.wallpaperIDs(kind: .dynamic, selected: ["unknown", "nebula"]).isEmpty)
    }

    @Test("动态随机轮播一轮覆盖场景，切换分类后只从新目录抽取")
    func dynamicWallpaperShuffle() {
        var shuffle = BackgroundShuffle()
        let dynamic = BackgroundPolicy.wallpaperIDs(kind: .dynamic, selected: [])
        var current = dynamic[0]
        var seen = Set([current])
        for _ in 1..<dynamic.count {
            let next = shuffle.next(after: current, in: dynamic)
            #expect(next != current)
            seen.insert(next)
            current = next
        }
        #expect(seen == Set(dynamic))
        for _ in 0..<4 {
            seen = []
            for _ in dynamic {
                let next = shuffle.next(after: current, in: dynamic)
                #expect(next != current)
                #expect(dynamic.contains(next))
                seen.insert(next)
                current = next
            }
            #expect(seen == Set(dynamic))
        }
        let still = BackgroundPolicy.wallpaperIDs(kind: .still, selected: ["aurora", "nebula"])
        current = shuffle.next(after: current, in: still)
        #expect(still.contains(current))
        current = shuffle.next(after: current, in: dynamic)
        #expect(dynamic.contains(current))
    }

    @Test("壁纸分类迁移保留旧图片和轮播，动态与静态配置切换互不覆盖")
    func wallpaperProfileMigrationAndIsolation() throws {
        let oldStill = #"{"background":"jade-mist","backgroundMotion":"still","slideshow":{"interval":"minutes30","themes":["jade-mist","nebula"]}}"#
        let still = try JSONDecoder().decode(DisplayProfile.self, from: Data(oldStill.utf8))
        #expect(still.wallpaperKind == .still)
        #expect(still.background == "jade-mist")
        #expect(still.activeWallpaperID == "jade-mist")
        #expect(still.slideshow.interval == .minutes30)
        #expect(still.dynamicSlideshow.interval == .off)
        let oldMotion = #"{"background":"nebula","backgroundMotion":"subtle","slideshow":{"interval":"minutes15","themes":["nebula"]}}"#
        var profile = try JSONDecoder().decode(DisplayProfile.self, from: Data(oldMotion.utf8))
        #expect(profile.wallpaperKind == .dynamic && profile.dynamicWallpaper == .aurora)
        #expect(profile.background == "nebula" && profile.slideshow.themes == ["nebula"])
        #expect(profile.activeSlideshow.interval == .off)
        profile.activeWallpaperID = "dynamic-cosmos"
        profile.activeSlideshow = SlideshowConfig(interval: .custom, themes: ["dynamic-cosmos", "dynamic-corona"], order: .shuffle, customSeconds: 25)
        let savedDynamic = profile.activeSlideshow
        profile.wallpaperKind = .still
        #expect(profile.activeWallpaperID == "nebula")
        #expect(profile.activeSlideshow.interval == .minutes15)
        profile.activeSlideshow.interval = .hourly
        profile.activeWallpaperID = "aurora"
        profile.wallpaperKind = .dynamic
        #expect(profile.activeSlideshow == savedDynamic)
        #expect(profile.dynamicWallpaper == .cosmos && profile.background == "aurora")
        profile.backgroundMotion = .video
        #expect(profile.usesVideoWallpaper)
        profile.wallpaperKind = .still
        #expect(!profile.usesVideoWallpaper)
        let decoded = try JSONDecoder().decode(DisplayProfile.self, from: JSONEncoder().encode(profile))
        #expect(decoded == profile)
    }

    @Test("主题枚举：素色、20 套内置主题图和自定义图片，中英文名称各自唯一")
    func themeCatalog() {
        #expect(BackgroundTheme.allCases.count == 22)
        #expect(BackgroundTheme.addedInV02.count == 5)
        // 菜单与画廊：没有自定义图片时不列「自定义图片」，选过之后才列出；自定义图片不参与轮播
        #expect(!BackgroundTheme.pickerThemes(hasCustomImage: false).contains(.customImage))
        #expect(BackgroundTheme.pickerThemes(hasCustomImage: true).last == .customImage)
        #expect(!BackgroundTheme.imageThemes.contains(.customImage))
        #expect(BackdropImageStore.resourceURL(for: BackgroundTheme.customImage.rawValue, regular: false) == nil)
        let zh = L10nTable(lang: .zhHans)
        let en = L10nTable(lang: .en)
        let themes = BackgroundTheme.imageThemes
        for table in [zh, en] {
            let titles = themes.map { $0.title(table) }
            #expect(Set(titles).count == themes.count)
            #expect(!titles.contains(""))
        }
        #expect(themes.allSatisfy { $0.title(zh) != $0.title(en) })
        #expect(BackdropImageStore.resourceURL(for: BackgroundTheme.solid.rawValue, regular: false) == nil)
    }

    @Test("静态图库扩充保留原顺序和显式子集，新图支持单选和按目录轮播")
    func expandedStillSelections() throws {
        let original = [
            "aurora-soft", "aurora", "synthwave", "chrome", "nebula", "abyss", "datastream",
            "solar-corona", "cyber-night", "arctic-glacier", "amethyst-dust", "jade-mist",
        ]
        let added = [
            "pine-inlet", "red-canyon", "quiet-lanes", "blue-hour",
            "tea-terraces", "silk-dusk", "tidal-sand", "copper-ink",
        ]
        #expect(BackgroundPolicy.wallpaperIDs(kind: .still, selected: []) == original + added)
        #expect(BackgroundPolicy.wallpaperIDs(kind: .still, selected: original) == original)
        let mixed = ["copper-ink", "jade-mist", "pine-inlet", "dynamic-ocean"]
        #expect(BackgroundPolicy.wallpaperIDs(kind: .still, selected: mixed) == ["jade-mist", "pine-inlet", "copper-ink"])
        for id in added {
            let theme = try #require(BackgroundTheme(rawValue: id))
            var profile = DisplayProfile()
            profile.slideshow = SlideshowConfig(interval: .hourly, themes: original)
            profile.selectStillWallpaper(theme)
            let restored = try JSONDecoder().decode(DisplayProfile.self, from: JSONEncoder().encode(profile))
            #expect(restored.activeWallpaperID == id)
            #expect(restored.slideshow.interval == .off)
            #expect(restored.slideshow.themes == original)
        }
    }

    @Test("每张静态壁纸的长条与常规资源都能解码，宽屏不得回退到长条")
    func stillWallpaperAssets() throws {
        for theme in BackgroundTheme.imageThemes {
            for regular in [false, true] {
                let url = try #require(BackdropImageStore.resourceURL(for: theme.id, regular: regular))
                let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
                let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
                #expect(image.width == 1920 && image.height == (regular ? 1088 : 480), "\(url.lastPathComponent)")
            }
        }
    }

    @Test("cover 裁切：只取窗口显示到的居中区域，解码不放大原图")
    func coverRegion() {
        // 长条图铺满长条窗口：整张图，1:1 解码
        let exact = BackdropImageStore.coverRegion(imageSize: CGSize(width: 1920, height: 480), viewport: CGSize(width: 1920, height: 480), scale: 2)
        #expect(abs(exact.region.width - 1920) < 0.001 && abs(exact.region.height - 480) < 0.001)
        #expect(exact.decodeScale == 1)
        // 宽屏图用在长条窗口：按宽度适配，只取中间 480 高的一条
        let wide = BackdropImageStore.coverRegion(imageSize: CGSize(width: 1920, height: 1088), viewport: CGSize(width: 1920, height: 480), scale: 1)
        #expect(abs(wide.region.height - 480) < 0.001)
        #expect(abs(wide.region.minY - 304) < 0.001)
        #expect(wide.decodeScale == 1)
        // 小窗口：降到刚好够窗口像素用
        let small = BackdropImageStore.coverRegion(imageSize: CGSize(width: 1920, height: 480), viewport: CGSize(width: 960, height: 240), scale: 1)
        #expect(abs(small.decodeScale - 0.5) < 0.0001)
        // 2 倍屏上的小窗口：窗口像素正好等于原图，不降不升
        let retina = BackdropImageStore.coverRegion(imageSize: CGSize(width: 1920, height: 480), viewport: CGSize(width: 960, height: 240), scale: 2)
        #expect(retina.decodeScale == 1)
    }

    @Test("径向光晕位图：中心有光、四角透明")
    func radialGlowBitmap() throws {
        let image = try #require(MotionHostView.radialGlowImage(color: MotionPalette.RGB.teal))
        let data = try #require(image.dataProvider?.data)
        let bytes = CFDataGetBytePtr(data)!
        let row = image.bytesPerRow
        func alpha(_ x: Int, _ y: Int) -> Int { Int(bytes[y * row + x * 4 + 3]) }
        let side = image.width
        #expect(alpha(side / 2, side / 2) > 40)
        #expect(alpha(1, 1) == 0)
        #expect(alpha(side - 2, side - 2) == 0)
    }
}

@Suite("背景引擎的适配档与调试覆盖")
struct BackgroundProfileTests {
    @Test("自定义图片与视频都是本地文件引用：编码往返、按类型共用，书签损坏时视为没有")
    func localFileReferences() throws {
        var profile = DisplayProfile()
        profile.customImage = CustomImageSource(bookmark: Data([9, 9]), fileName: "photo.jpg")
        profile.background = BackgroundTheme.customImage.rawValue
        let decoded = try JSONDecoder().decode(DisplayProfile.self, from: JSONEncoder().encode(profile))
        #expect(decoded.customImage?.fileName == "photo.jpg")
        #expect(decoded.background == "custom-image")
        // 背景是自定义图片但图片已丢失：没有可解码的文件地址，画面落到素色
        #expect(BackdropImage.customImageURL(theme: "custom-image", source: decoded.customImage) == nil)
        #expect(BackdropImage.customImageURL(theme: "nebula", source: decoded.customImage) == nil)
        let broken = #"{"background":"custom-image","customImage":{"bookmark":"!!!","fileName":5}}"#
        #expect(try JSONDecoder().decode(DisplayProfile.self, from: Data(broken.utf8)).customImage == nil)
    }

    @Test("存储容量写法：总量满 1000 GB 换成 TB，已用与总量各自换算")
    func diskCapacityText() {
        #expect(DiskCapacityText.usedTotal(usedGB: 780, totalGB: 1000) == "780 GB / 1 TB")
        #expect(DiskCapacityText.usedTotal(usedGB: 404, totalGB: 994) == "404 GB / 994 GB")
        #expect(DiskCapacityText.usedTotal(usedGB: 1200, totalGB: 1500) == "1.2 TB / 1.5 TB")
        #expect(DiskCapacityText.usedTotal(usedGB: 0, totalGB: 2000) == "0 GB / 2 TB")
    }

    @Test("旧档缺少背景引擎字段：默认轻量动态、标准流速与默认暗化")
    func legacyDefaults() throws {
        let legacy = #"{"layout":"compact","scale":1,"background":"nebula","skin":"dial"}"#
        let profile = try JSONDecoder().decode(DisplayProfile.self, from: Data(legacy.utf8))
        #expect(profile.backgroundMotion == .subtle)
        #expect(profile.motionSpeed == 1.0)
        #expect(profile.backgroundDimming == 1.0)
        #expect(profile.slideshow == SlideshowConfig())
        #expect(profile.slideshow.interval == .off)
        #expect(profile.videoSource == nil)
    }

    @Test("背景引擎字段编码后再解码保持等价")
    func roundTrip() throws {
        var profile = DisplayProfile()
        profile.backgroundMotion = .shader
        profile.motionSpeed = 2.5
        profile.backgroundDimming = 0.7
        profile.slideshow = SlideshowConfig(interval: .minutes30, themes: ["aurora", "jade-mist"])
        profile.videoSource = VideoBackdropSource(bookmark: Data([1, 2, 3]), fileName: "clip.mp4")
        let decoded = try JSONDecoder().decode(DisplayProfile.self, from: JSONEncoder().encode(profile))
        #expect(decoded == profile)
    }

    @Test("未知档位、越界数值与损坏的视频记录逐字段回退")
    func tolerantDecoding() throws {
        let json = #"{"backgroundMotion":"hologram","motionSpeed":99,"backgroundDimming":-3,"slideshow":{"interval":"sometimes","themes":["x"]},"videoSource":{"bookmark":"!!!","fileName":5}}"#
        let profile = try JSONDecoder().decode(DisplayProfile.self, from: Data(json.utf8))
        #expect(profile.backgroundMotion == .subtle)
        #expect(profile.motionSpeed == 3.0)
        #expect(profile.backgroundDimming == 0.5)
        // 未知的间隔只关闭轮播，保留原先选择的主题，避免新版字段让整组设置丢失。
        #expect(profile.slideshow.interval == .off)
        #expect(profile.slideshow.themes == ["x"])
        #expect(profile.slideshow.order == .sequential)
        #expect(profile.videoSource == nil)
    }

    @Test("调试覆盖：档位、流速、暗化、轮播间隔与视频源只作用于本次运行")
    func launchOverrides() {
        let overrides = LaunchOverrides(environment: [
            "BARDESK_MOTION": "shader", "BARDESK_MOTION_SPEED": "99", "BARDESK_DIMMING": "0", "BARDESK_SLIDESHOW": "wake",
        ])
        let profile = DisplayProfile().applying(overrides)
        #expect(profile.backgroundMotion == .shader)
        #expect(profile.motionSpeed == 3.0)
        #expect(profile.backgroundDimming == 0.5)
        #expect(profile.slideshow.interval == .onWake)
        let custom = DisplayProfile().applying(LaunchOverrides(environment: [
            "BARDESK_SLIDESHOW": "custom", "BARDESK_SLIDESHOW_SECONDS": "10", "BARDESK_SLIDESHOW_ORDER": "shuffle",
        ]))
        #expect(custom.slideshow.seconds == 10 && custom.slideshow.order == .shuffle)
        #expect(LaunchOverrides(environment: ["BARDESK_THEME_SWITCH_AT": "4, 2, x, -1"]).themeSwitchAt == [2, 4])
        #expect(DisplayProfile() != profile)
    }

    @Test("暗化遮罩的中心透明度：默认强度下长条屏 30%、宽屏 34%，跟着强度系数走且封顶 85%")
    func dimCenterOpacity() {
        #expect(abs(BackdropView.dimCenterOpacity(regular: false, dimming: 1) - 0.30) < 1e-9)
        #expect(abs(BackdropView.dimCenterOpacity(regular: true, dimming: 1) - 0.34) < 1e-9)
        #expect(abs(BackdropView.dimCenterOpacity(regular: false, dimming: 0.5) - 0.15) < 1e-9)
        #expect(abs(BackdropView.dimCenterOpacity(regular: true, dimming: 1.6) - 0.544) < 1e-9)
        // 越界与非法值按 0.5–1.6 夹回
        #expect(abs(BackdropView.dimCenterOpacity(regular: false, dimming: 9) - 0.48) < 1e-9)
        #expect(abs(BackdropView.dimCenterOpacity(regular: false, dimming: .nan) - 0.30) < 1e-9)
    }
}

@Suite("皮肤 A 电池能量格")
struct BatteryLevelCellsTests {
    @Test("每格 10%，末格按余数部分填充；越界电量夹到 0...100")
    func split() {
        #expect(BatteryLevelCells.split(percent: 0) == (0, 0))
        #expect(BatteryLevelCells.split(percent: 7) == (0, 0.7))
        #expect(BatteryLevelCells.split(percent: 10) == (1, 0))
        #expect(BatteryLevelCells.split(percent: 58) == (5, 0.8))
        // M1 的回归值：84% 曾被算成 1 格 + 0.4
        #expect(BatteryLevelCells.split(percent: 84).full == 8)
        #expect(abs(BatteryLevelCells.split(percent: 84).partial - 0.4) < 1e-9)
        #expect(BatteryLevelCells.split(percent: 99) == (9, 0.9))
        #expect(BatteryLevelCells.split(percent: 100) == (10, 0))
        #expect(BatteryLevelCells.split(percent: 120) == (10, 0))
        #expect(BatteryLevelCells.split(percent: -5) == (0, 0))
    }
}
