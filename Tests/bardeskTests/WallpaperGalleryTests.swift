import Testing
@testable import bardesk

@Suite("壁纸图库浏览与轮播草稿")
struct WallpaperGalleryTests {
    @Test("翻页保持轮播顺序，初次打开定位当前图，筛选和搜索都回到首页")
    func paging() {
        var gallery = WallpaperGallery(kind: .still, current: "amethyst-dust")
        #expect(gallery.pages == 2)
        #expect(gallery.page == 1)
        #expect(gallery.visible.first?.id == "amethyst-dust")
        #expect(gallery.visible.last?.id == "copper-ink")
        for kind in WallpaperKind.allCases {
            var browser = WallpaperGallery(kind: kind, current: "")
            #expect(browser.pages == (kind == .still ? 2 : 1))
            var seen: [String] = []
            for page in 0..<browser.pages {
                browser.page = page
                seen += browser.visible.map(\.id)
            }
            #expect(seen == BackgroundPolicy.wallpaperIDs(kind: kind, selected: []))
        }
        gallery.filter = .sky
        #expect(gallery.page == 0 && gallery.pages == 1)
        gallery.reveal("copper-ink")
        gallery.search = "极光"
        #expect(gallery.page == 0 && gallery.pages == 1)
        #expect(gallery.visible.map(\.id) == ["aurora-soft", "aurora"])
    }

    @Test("风景、星空和光影完整划分各自图库，新增筛选分开列出八张静态图和六款动态场景")
    func filters() {
        for kind in WallpaperKind.allCases {
            var gallery = WallpaperGallery(kind: kind, current: "")
            let all = gallery.items
            var grouped: [WallpaperItem] = []
            for category in [GalleryFilter.landscape, .sky, .art] {
                gallery.filter = category
                #expect(!gallery.results.isEmpty)
                grouped += gallery.results
            }
            #expect(grouped.count == all.count)
            #expect(Set(grouped) == Set(all))
            gallery.filter = .sky
            if kind == .still {
                #expect(gallery.results.map(\.id) == ["aurora-soft", "aurora", "nebula", "solar-corona", "amethyst-dust"])
            } else {
                #expect(gallery.results.map(\.id) == ["dynamic-aurora", "dynamic-cosmos", "dynamic-corona"])
            }
            gallery.filter = .newest
            #expect(gallery.results == (kind == .still ? Array(all.suffix(8)) : Array(all.suffix(6))))
            gallery.filter = .all
            #expect(gallery.results == all)
        }
    }

    @Test("中英文名称和持久化标识均可搜索，忽略大小写与首尾空白，同时应用分类筛选")
    func localizedSearch() {
        var gallery = WallpaperGallery(kind: .still, current: "")
        gallery.filter = .landscape
        for term in ["水巷", "  CaNaL Lights\n", "quiet-lanes"] {
            gallery.search = term
            #expect(gallery.results == [.still(.quietLanes)])
        }
        gallery.filter = .art
        #expect(gallery.results.isEmpty)
        gallery.search = " \t "
        #expect(gallery.results.contains(.still(.silkDusk)))
        var scenes = WallpaperGallery(kind: .dynamic, current: "")
        for term in ["月", "mOOn"] {
            scenes.search = term
            #expect(scenes.results == [.dynamic(.dune), .dynamic(.beacon)])
        }
    }

    @Test("无匹配时没有虚假页，定位清空搜索与分类，素色和用户图片回到首页")
    func reveal() {
        var gallery = WallpaperGallery(kind: .still, current: "nebula")
        gallery.filter = .sky
        gallery.search = "不存在的壁纸"
        #expect(gallery.pages == 0 && gallery.visible.isEmpty)
        gallery.reveal("copper-ink")
        #expect(gallery.search.isEmpty && gallery.filter == .all)
        #expect(gallery.page == 1 && gallery.visible.contains(.still(.copperInk)))
        for id in ["custom-image", "solid", "unknown"] {
            gallery.reveal(id)
            #expect(gallery.page == 0 && gallery.visible.first?.id == "aurora-soft")
        }
    }

    @Test("跨页勾选保持草稿，过滤外来标识，保存顺序由图库决定")
    func draftAcrossPages() {
        var gallery = WallpaperGallery(kind: .still, current: "copper-ink")
        gallery.edit(selection: ["dynamic-koi", "copper-ink", "copper-ink", "unknown"])
        #expect(gallery.savedSelection == ["copper-ink"])
        gallery.toggle("pine-inlet")
        gallery.page = 0
        gallery.toggle("nebula")
        gallery.toggle("dynamic-mist")
        gallery.toggle("solid")
        gallery.search = "水巷"
        gallery.toggle("quiet-lanes")
        #expect(gallery.savedSelection == ["nebula", "pine-inlet", "quiet-lanes", "copper-ink"])
        gallery.reveal("pine-inlet")
        gallery.toggle("pine-inlet")
        #expect(gallery.savedSelection == ["nebula", "quiet-lanes", "copper-ink"])
    }

    @Test("搜索和筛选不会缩小全选与清空范围，全选仍编码为空数组")
    func globalDraftOperations() {
        var gallery = WallpaperGallery(kind: .still, current: "nebula")
        gallery.filter = .newest
        gallery.search = "松湾"
        #expect(gallery.results.count == 1)
        gallery.edit(selection: [])
        #expect(gallery.draft == Set(BackgroundTheme.imageThemes.map(\.id)))
        #expect(gallery.savedSelection == [])
        gallery.toggle("pine-inlet")
        #expect(gallery.savedSelection?.count == gallery.items.count - 1)
        gallery.draft?.removeAll()
        gallery.reveal("nebula")
        #expect(gallery.draft?.isEmpty == true)
        #expect(gallery.savedSelection == nil)
    }

    @Test("取消、清空与全无效的旧选择均不可提交")
    func draftCancellation() {
        var gallery = WallpaperGallery(kind: .dynamic, current: "dynamic-drive")
        gallery.toggle("dynamic-drive")
        #expect(gallery.draft == nil && gallery.savedSelection == nil)
        gallery.edit(selection: ["dynamic-beacon"])
        gallery.toggle("dynamic-drive")
        #expect(gallery.savedSelection == ["dynamic-drive", "dynamic-beacon"])
        gallery.draft = nil
        #expect(gallery.savedSelection == nil)
        gallery.edit(selection: ["dynamic-drive"])
        gallery.toggle("dynamic-drive")
        #expect(gallery.savedSelection == nil)
        gallery.edit(selection: ["unknown", "nebula"])
        #expect(gallery.savedSelection == nil)
    }

    @Test("轮播启用后切到选中范围内的图，暂停时编辑不替换当前图")
    func applyRotation() {
        var profile = DisplayProfile()
        profile.selectStillWallpaper(.pineInlet)
        profile.slideshow.themes = ["tidal-sand", "copper-ink"]
        profile.alignWallpaperToRotation()
        #expect(profile.background == "pine-inlet")
        profile.slideshow.interval = .minutes15
        profile.alignWallpaperToRotation()
        #expect(profile.background == "tidal-sand")
        profile.slideshow.themes = ["nebula", "tidal-sand"]
        profile.alignWallpaperToRotation()
        #expect(profile.background == "tidal-sand")
        profile.toggleAutoSwitch(.dynamic)
        profile.dynamicSlideshow.themes = ["dynamic-mist"]
        profile.alignWallpaperToRotation()
        #expect(profile.dynamicWallpaper == .mist && profile.background == "tidal-sand")
    }

    @Test("图库预览使用独立的降采样缓存，可以同时加载两种画幅")
    func thumbnailCache() throws {
        let first = try #require(BackdropImageStore.thumbnail(theme: "copper-ink", regular: false))
        let second = try #require(BackdropImageStore.thumbnail(theme: "copper-ink", regular: true))
        #expect(first.width <= 331 && first.height <= 165)
        #expect(second.width <= 331 && second.height <= 165)
        #expect(first !== second)
        #expect(BackdropImageStore.thumbnail(theme: "missing-image", regular: true) == nil)
    }
}

@Suite("动态壁纸预览与应用")
struct ScenePreviewTests {
    @Test("浏览、筛选和暂停不修改当前壁纸或轮播，应用后只暂停动态轮播")
    func previewIsLocal() {
        var profile = DisplayProfile()
        profile.wallpaperKind = .still
        profile.dynamicWallpaper = .dune
        profile.slideshow = SlideshowConfig(interval: .hourly, themes: ["pine-inlet", "copper-ink"])
        profile.dynamicSlideshow = SlideshowConfig(interval: .onWake, themes: ["dynamic-dune", "dynamic-drive"])
        let original = profile
        var gallery = WallpaperGallery(kind: .dynamic, current: profile.dynamicWallpaper.id)
        #expect(gallery.preview == .dynamic(.dune))
        gallery.focus(.dynamic(.koi))
        gallery.previewPaused = true
        gallery.step(by: 1)
        #expect(gallery.preview == .dynamic(.drive) && gallery.previewPaused)
        #expect(profile == original)
        gallery.applyPreview(to: &profile)
        #expect(profile.wallpaperKind == .dynamic && profile.dynamicWallpaper == .drive)
        #expect(profile.dynamicSlideshow.interval == .off)
        #expect(profile.dynamicSlideshow.themes == original.dynamicSlideshow.themes)
        #expect(profile.slideshow == original.slideshow)
    }

    @Test("上下一款只在筛选范围内循环，搜索无结果时释放预览，定位回到当前图")
    func stepThroughMatches() {
        var gallery = WallpaperGallery(kind: .dynamic, current: "dynamic-aurora")
        gallery.filter = .newest
        #expect(gallery.preview == .dynamic(.mist))
        gallery.step(by: -1)
        #expect(gallery.preview == .dynamic(.beacon))
        gallery.step(by: 1)
        #expect(gallery.preview == .dynamic(.mist))
        gallery.search = "月"
        #expect(gallery.preview == .dynamic(.dune))
        gallery.step(by: 1)
        #expect(gallery.preview == .dynamic(.beacon))
        gallery.search = "xyz123"
        gallery.step(by: -1)
        #expect(gallery.preview == nil)
        gallery.reveal("dynamic-aurora")
        #expect(gallery.preview == .dynamic(.aurora) && gallery.results.count == 10)
        let stills = WallpaperGallery(kind: .still, current: "nebula")
        #expect(stills.preview == .still(.nebula))
    }

    @Test("预览导航和轮播勾选独立，保存另一类子集不切换当前视频或画面")
    func rotationDraft() throws {
        var profile = DisplayProfile()
        profile.wallpaperKind = .still
        profile.background = "quiet-lanes"
        profile.dynamicSlideshow.interval = .minutes30
        var gallery = WallpaperGallery(kind: .dynamic, current: "dynamic-koi")
        gallery.edit(selection: ["dynamic-koi"])
        gallery.step(by: 1)
        #expect(gallery.savedSelection == ["dynamic-koi"])
        gallery.toggle("dynamic-drive")
        profile.saveRotation(try #require(gallery.savedSelection), for: gallery.kind)
        #expect(profile.activeWallpaperID == "quiet-lanes")
        #expect(profile.dynamicSlideshow.interval == .minutes30)
        #expect(profile.dynamicSlideshow.themes == ["dynamic-koi", "dynamic-drive"])
        profile.wallpaperKind = .dynamic
        profile.backgroundMotion = .video
        profile.saveRotation(["copper-ink"], for: .still)
        #expect(profile.usesVideoWallpaper)
        #expect(profile.slideshow.themes == ["copper-ink"])
    }
}


@Suite("静态壁纸先预览再确认")
struct StillPreviewTests {
    @Test("浏览、翻页与选图草稿不会应用壁纸，确认只暂停静态轮播")
    func applyStill() {
        var profile = DisplayProfile()
        profile.selectDynamicWallpaper(.koi)
        profile.dynamicSlideshow = SlideshowConfig(interval: .hourly, themes: ["dynamic-koi", "dynamic-drive"])
        profile.slideshow = SlideshowConfig(interval: .minutes15, themes: ["nebula", "quiet-lanes"])
        let original = profile
        var gallery = WallpaperGallery(kind: .still, current: "arctic-glacier")
        gallery.step(by: 1)
        #expect(gallery.preview == .still(.amethystDust) && gallery.page == 1)
        gallery.step(by: -1)
        #expect(gallery.preview == .still(.arcticGlacier) && gallery.page == 0)
        gallery.selectPage(1)
        gallery.focus(.still(.quietLanes))
        gallery.edit(selection: profile.slideshow.themes)
        gallery.toggle("copper-ink")
        gallery.applyPreview(to: &profile)
        #expect(profile == original)
        gallery.draft = nil
        gallery.applyPreview(to: &profile)
        #expect(profile.wallpaperKind == .still && profile.background == "quiet-lanes")
        #expect(profile.slideshow.interval == .off && profile.slideshow.resumeInterval == .minutes15)
        #expect(profile.slideshow.themes == original.slideshow.themes)
        #expect(profile.dynamicSlideshow == original.dynamicSlideshow)
    }

    @Test("翻页和筛选始终指向可见的预览项，搜索框空值回写不重置初始页")
    func navigate() {
        var gallery = WallpaperGallery(kind: .still, current: "copper-ink")
        gallery.search = ""
        gallery.filter = .all
        #expect(gallery.page == 1 && gallery.preview == .still(.copperInk))
        gallery.step(by: 1)
        #expect(gallery.page == 0 && gallery.preview == .still(.auroraSoft))
        gallery.step(by: -1)
        #expect(gallery.page == 1 && gallery.preview == .still(.copperInk))
        gallery.filter = .newest
        gallery.step(by: 1)
        #expect(gallery.page == 0 && gallery.preview == .still(.pineInlet))
        gallery.search = "水巷"
        gallery.step(by: 1)
        #expect(gallery.preview == .still(.quietLanes))
        gallery.search = "does not exist"
        gallery.step(by: 1)
        #expect(gallery.preview == nil)
        gallery.reveal("red-canyon")
        #expect(gallery.page == 1 && gallery.preview == .still(.redCanyon))
    }

    @Test("新文件仅在确认后覆盖原自定义图，素色不参与轮播")
    func importedImage() {
        var profile = DisplayProfile()
        profile.selectStillWallpaper(.customImage)
        let old = CustomImageSource(bookmark: .init([1]), fileName: "old.png")
        let replacement = CustomImageSource(bookmark: .init([2]), fileName: "new.png")
        profile.customImage = old
        var gallery = WallpaperGallery(kind: .still, current: profile.activeWallpaperID)
        gallery.previewImage(replacement)
        #expect(gallery.preview == .still(.customImage) && profile.customImage == old)
        gallery.focus(.still(.aurora))
        #expect(gallery.pendingImage == nil && profile.customImage == old)
        gallery.previewImage(replacement)
        gallery.applyPreview(to: &profile)
        #expect(profile.customImage == replacement && profile.background == "custom-image")
        gallery.reveal("solid")
        #expect(profile.background == "custom-image")
        gallery.applyPreview(to: &profile)
        #expect(profile.background == "solid" && profile.customImage == replacement)
        gallery.edit(selection: [])
        #expect(gallery.draft?.contains("solid") == false && gallery.preview != .still(.solid))
    }

    @Test("静态大图宽于缩略图，长条和常规取景都可解码，空文件不替换")
    func stillResolution() throws {
        for regular in [false, true] {
            let image = try #require(BackdropImageStore.preview(theme: .quietLanes, regular: regular, fileURL: nil))
            #expect(image.width > 1000 && image.width <= 1361)
            #expect(abs(image.height - (regular ? 765 : 340)) <= 1)
        }
        #expect(BackdropImageStore.preview(theme: .customImage, regular: false, fileURL: nil) == nil)
    }
}
