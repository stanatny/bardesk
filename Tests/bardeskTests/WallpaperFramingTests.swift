import AppKit
import Metal
import Testing
@testable import bardesk

@Suite("壁纸横竖屏构图")
struct WallpaperFramingTests {
    @Test("实际纵横比选择底图，缩放和组件布局不干涉取景")
    func sourceAspect() {
        for (width, height, tall) in [
            (480, 1920, true), (2160, 3840, true), (3840, 2160, true),
            (3440, 1440, true), (5120, 1440, false), (1920, 480, false), (3840, 480, false),
        ] {
            let size = CGSize(width: width, height: height)
            #expect(WallpaperFraming.useTallSource(size) == tall)
            for scene in [DynamicWallpaper.aurora, .cosmos, .ocean] {
                #expect(DynamicWallpaperMaterial.useTallSource(scene, viewport: size) == tall)
            }
            #expect(DynamicWallpaperMaterial.useTallSource(.drive, viewport: size))
            #expect(!DynamicWallpaperMaterial.useTallSource(.corona, viewport: size))
        }
    }

    @Test("全部内置静图按锚点等比裁切，保留主体且不越出原图")
    func anchorCrop() {
        for theme in BackgroundTheme.imageThemes {
            for aspect: CGFloat in [0.25, 9.0 / 16, 1, 16.0 / 9, 21.0 / 9, 32.0 / 9, 4, 8] {
                let size = CGSize(width: 1080 * aspect, height: 1080)
                let tall = WallpaperFraming.useTallSource(size)
                let image = CGSize(width: 1920, height: tall ? 1088 : 480)
                let anchor = WallpaperFraming.anchor(theme: theme.id, tall: tall)
                let plan = BackdropImageStore.coverRegion(
                    imageSize: image, viewport: size, scale: 2, anchor: anchor
                )
                let rect = plan.region
                #expect(abs(rect.width / rect.height - aspect) < 0.00001)
                #expect(rect.minX >= -0.001 && rect.minY >= -0.001)
                #expect(rect.maxX <= image.width + 0.001 && rect.maxY <= image.height + 0.001)
                #expect(abs(rect.minX + rect.width * anchor.x - image.width * anchor.x) < 0.001)
                #expect(abs(rect.minY + rect.height * anchor.y - image.height * anchor.y) < 0.001)
            }
        }
    }

    @Test("竖屏日冕和灯塔的亮点留在画面内，预览按同一比例解码")
    func preview() throws {
        let viewport = CGSize(width: 80, height: 320)
        for (theme, subjectX, height) in [
            ("solar-corona", 0.773, 1088), ("solar-corona", 0.66, 480), ("dynamic-beacon", 0.808, 480),
        ] {
            let anchor = WallpaperFraming.anchor(theme: theme, tall: height == 1088)
            let plan = BackdropImageStore.coverRegion(
                imageSize: CGSize(width: 1920, height: height), viewport: viewport, scale: 2, anchor: anchor
            )
            #expect(plan.region.contains(CGPoint(x: 1920 * subjectX, y: 200)))
        }
        let image = try #require(BackdropImageStore.preview(
            theme: .solarCorona, regular: false, fileURL: nil, viewport: viewport
        ))
        #expect(abs(image.width - 160) <= 1)
        #expect(abs(image.height - 640) <= 1)
    }

    @Test("Metal 横竖同像素预算，预览保留原始尺寸")
    func drawableBudget() {
        for size in [CGSize(width: 3840, height: 2160), CGSize(width: 7680, height: 960)] {
            let landscape = WallpaperFraming.drawableSize(backing: size, preview: false)
            let portrait = WallpaperFraming.drawableSize(
                backing: CGSize(width: size.height, height: size.width), preview: false
            )
            #expect(landscape.width == 1280 && portrait.height == 1280)
            #expect(landscape.height == portrait.width)
            #expect(landscape.width * size.height == landscape.height * size.width)
        }
        let small = CGSize(width: 128, height: 512)
        #expect(WallpaperFraming.drawableSize(backing: small, preview: true) == small)
    }

    @Test("动态壁纸的十个场景在 Metal 上可编译")
    @MainActor
    func shaders() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let library = try device.makeLibrary(source: ProceduralWallpaperMetalView.shaderSource, options: nil)
        #expect(library.makeFunction(name: "wallpaper_fragment") != nil)
        #expect(library.makeFunction(name: "wallpaper_vertex") != nil)
    }
}
