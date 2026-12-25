import AppKit
import ImageIO

/// 背景位图缓存：按「主题 + 视口尺寸 + 缩放」解码主题图，只取 cover 后真正显示的区域，
/// 且不超过原图分辨率——宽屏图用在长条窗口时不再整张常驻，大图也不会在窗口里白白占内存。
enum BackdropImageStore {
    /// 单个条目：位图 + 解码时的视口（点）与缩放
    private final class Entry: NSObject {
        let image: CGImage
        let viewport: CGSize
        let scale: CGFloat

        init(image: CGImage, viewport: CGSize, scale: CGFloat) {
            self.image = image
            self.viewport = viewport
            self.scale = scale
        }
    }

    private static let cache: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>()
        cache.totalCostLimit = 48 * 1024 * 1024
        cache.countLimit = 8
        cache.name = "bardesk.backdrop"
        return cache
    }()

    /// 图库单独缓存，浏览缩略图时不淘汰仪表盘正在使用的背景。
    private static let thumbnails: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 8 * 1024 * 1024
        cache.countLimit = 32
        cache.name = "bardesk.backdrop.thumbnails"
        return cache
    }()

    private static let thumbnailLock = NSLock()

    /// 尺寸量化步长（点）：拖动缩放窗口时每变化一步才重新解码一次
    private static let sizeStep: CGFloat = 64

    static func clear() {
        cache.removeAllObjects()
        thumbnailLock.withLock { thumbnails.removeAllObjects() }
    }

    /// 内置图库使用固定的两倍分辨率。命中时直接返回，未命中时串行降采样，避免多张图同时解码。
    static func thumbnail(theme: String, regular: Bool) -> CGImage? {
        let key = "\(theme)|\(regular ? "r" : "c")" as NSString
        if let cached = thumbnails.object(forKey: key) { return cached }
        return thumbnailLock.withLock {
            if let cached = thumbnails.object(forKey: key) { return cached }
            let viewport = CGSize(width: 165, height: 82)
            guard let image = decode(theme: theme, viewport: viewport, scale: 2, regular: regular) else {
                return nil
            }
            thumbnails.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
            return image
        }
    }

    /// 大图预览只保留当前一张，切换快于解码时由调用方丢弃旧结果。
    static func preview(
        theme: BackgroundTheme, regular: Bool, fileURL: URL?, viewport: CGSize? = nil
    ) -> CGImage? {
        if theme == .customImage {
            guard let fileURL, BackdropImage.validatedURL(fileURL) != nil else { return nil }
        }
        let size = viewport ?? CGSize(width: 680, height: regular ? 382.5 : 170)
        guard size.width > 0, size.height > 0 else { return nil }
        return decode(theme: theme.id, viewport: size, scale: 2,
                      regular: WallpaperFraming.useTallSource(size), fileURL: fileURL)
    }

    /// 主题资源地址：长条 / 宽屏图各有 png 与 webp 两种编码，按主题名依次查找。
    /// 宽屏图缺失时回退同主题长条图；素色与未知主题返回 nil。
    static func resourceURL(for theme: String, regular: Bool) -> URL? {
        if theme == BackgroundTheme.solid.rawValue { return nil }
        let wanted = regular ? ["-1920x1088", "-1920x480"] : ["-1920x480"]
        for suffix in wanted {
            if let url = lookup(theme + suffix) { return url }
        }
        return nil
    }

    private static func lookup(_ name: String) -> URL? {
        for ext in ["webp", "png"] {
            if let url = Resources.url(forResource: name, withExtension: ext) { return url }
        }
        return nil
    }

    /// 取出适合视口 `viewport`（点，缩放 `scale`）的背景位图；视口尚未确定时按名义尺寸解码。
    /// `fileURL` 非空时解码用户导入的图片（自定义图片背景），否则按主题名找内置资源。
    static func image(theme: String, viewport: CGSize, scale: CGFloat, regular: Bool, fileURL: URL? = nil) -> CGImage? {
        let nominal = CGSize(width: 1920, height: regular ? 1088 : 480)
        let width = viewport.width > 1 ? viewport.width : nominal.width
        let height = viewport.height > 1 ? viewport.height : nominal.height
        let effectiveScale = scale > 0 ? scale : 1
        // 自定义图片的缓存键带上修改时间：同一路径的文件被替换后要重新解码
        let source = fileURL.map { url -> String in
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return "f:\(url.path)|\(Int(modified))"
        } ?? ""
        let key = "\(theme)|\(regular ? "r" : "c")|\(quantized(width))x\(quantized(height))|\(effectiveScale)|\(source)" as NSString
        if let cached = cache.object(forKey: key) { return cached.image }
        guard let image = decode(theme: theme, viewport: CGSize(width: width, height: height), scale: effectiveScale, regular: regular, fileURL: fileURL) else {
            return nil
        }
        let entry = Entry(image: image, viewport: CGSize(width: width, height: height), scale: effectiveScale)
        cache.setObject(entry, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }

    private static func quantized(_ value: CGFloat) -> Int {
        Int((value / sizeStep).rounded(.up) * sizeStep)
    }

    /// cover 变换下窗口实际显示的图像区域（图像坐标），以及解码缩放比：
    /// s 为显示缩放比，区域 = 视口 / s；解码比 k = min(1, s × 缩放)，即刚好够窗口像素用、不放大原图。
    static func coverRegion(imageSize: CGSize, viewport: CGSize, scale: CGFloat, anchor: CGPoint = CGPoint(x: 0.5, y: 0.5)) -> (region: CGRect, decodeScale: CGFloat) {
        guard imageSize.width > 0, imageSize.height > 0, viewport.width > 0, viewport.height > 0 else {
            return (CGRect(origin: .zero, size: imageSize), 1)
        }
        let shown = max(viewport.width / imageSize.width, viewport.height / imageSize.height)
        let region = CGRect(
            x: (imageSize.width - viewport.width / shown) * anchor.x,
            y: (imageSize.height - viewport.height / shown) * anchor.y,
            width: viewport.width / shown,
            height: viewport.height / shown
        )
        return (region, min(1, shown * max(scale, 1)))
    }

    private static func decode(theme: String, viewport: CGSize, scale: CGFloat, regular: Bool, fileURL: URL? = nil) -> CGImage? {
        guard let url = fileURL ?? resourceURL(for: theme, regular: regular),
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pixelWidth = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let pixelHeight = properties[kCGImagePropertyPixelHeight] as? CGFloat else {
            return nil
        }
        // ImageIO 在缩略图阶段应用 EXIF 旋转，裁切计划也必须用转正后的宽高。
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let imageSize = (5...8).contains(orientation)
            ? CGSize(width: pixelHeight, height: pixelWidth)
            : CGSize(width: pixelWidth, height: pixelHeight)
        let anchor = WallpaperFraming.anchor(theme: theme, tall: regular)
        let plan = coverRegion(imageSize: imageSize, viewport: viewport, scale: scale, anchor: anchor)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(ceil(max(imageSize.width, imageSize.height) * plan.decodeScale))),
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }

        // 缩略图按最大边等比生成，另一边可能有 ±1 像素取整差：按实际尺寸换算裁切区域
        let ratio = CGFloat(decoded.width) / max(imageSize.width, 1)
        let region = CGRect(
            x: (plan.region.minX * ratio).rounded(.down),
            y: (plan.region.minY * ratio).rounded(.down),
            width: min((plan.region.width * ratio).rounded(.down), CGFloat(decoded.width)),
            height: min((plan.region.height * ratio).rounded(.down), CGFloat(decoded.height))
        ).intersection(CGRect(x: 0, y: 0, width: decoded.width, height: decoded.height))
        guard region.width >= 1, region.height >= 1 else { return decoded }

        // cropping 会继续引用整张解码位图，这里重绘到独立位图，让用不到的部分可以立即释放
        guard let cropped = decoded.cropping(to: region),
              let context = CGContext(
                data: nil, width: Int(region.width), height: Int(region.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
              ) else {
            return decoded
        }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: region.width, height: region.height))
        // 「翡翠光雾」宽屏原图的拼接缝位于第 1087、1088 列（从零起算）。
        // 绘制内置图的可见范围时跳过缝线，沿用相邻采样。导入图片与长条图不受影响。
        if fileURL == nil, theme == BackgroundTheme.jadeMist.id, pixelWidth == 1920, pixelHeight == 1088 {
            let left = floor(1086 * ratio)
            let right = ceil(1090 * ratio)
            let span = CGRect(x: left, y: region.minY, width: right - left, height: region.height)
            if span.intersects(region), left >= 1,
               let edge = decoded.cropping(to: CGRect(x: left - 1, y: region.minY, width: 1, height: region.height)) {
                context.draw(edge, in: span.offsetBy(dx: -region.minX, dy: -region.minY))
            }
        }
        return context.makeImage() ?? decoded
    }
}
