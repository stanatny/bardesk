import CoreGraphics

/// 以屏幕实际比例选素材，不受组件布局、点数和缩放档位影响。
enum WallpaperFraming {
    static func useTallSource(_ size: CGSize) -> Bool {
        // 两套图（1920×480 / 1920×1088）保留面积相同的分界线。
        size.height > 0 && size.width / size.height < 1920 / sqrt(480 * 1088.0)
    }

    /// 原图上的相对锚点在裁切后仍落在视口的相同相对位置。
    /// 两套日冕图的太阳位置不同，长条图保留左侧亮弧以适配窄屏。
    static func anchor(theme: String, tall: Bool) -> CGPoint {
        switch theme {
        case "solar-corona": return tall ? CGPoint(x: 0.82, y: 0.51) : CGPoint(x: 0.654, y: 0.531)
        case "arctic-glacier": return CGPoint(x: 0.83, y: 0.57)
        case "pine-inlet": return CGPoint(x: 0.78, y: 0.48)
        case "cyber-night", "dynamic-drive": return CGPoint(x: 0.79, y: 0.65)
        case "blue-hour": return CGPoint(x: 0.69, y: 0.42)
        case "tea-terraces": return CGPoint(x: 0.715, y: 0.45)
        case "jade-mist": return CGPoint(x: 0.81, y: 0.57)
        case "amethyst-dust": return CGPoint(x: 0.72, y: 0.51)
        case "red-canyon": return CGPoint(x: 0.76, y: 0.50)
        case "aurora-soft": return CGPoint(x: 0.32, y: 0.58)
        case "chrome": return CGPoint(x: 0.64, y: 0.50)
        case "synthwave": return CGPoint(x: 0.56, y: 0.65)
        case "dynamic-mist": return CGPoint(x: 0.255, y: 0.235)
        case "dynamic-dune": return CGPoint(x: 0.64, y: 0.47)
        case "dynamic-beacon": return CGPoint(x: 0.808, y: 0.42)
        case "dynamic-koi": return CGPoint(x: 0.365, y: 0.45)
        default: return CGPoint(x: 0.5, y: 0.5)
        }
    }

    /// 竖屏也按长边限制纹理尺寸，避免横竖切换时像素预算骤增。
    static func drawableSize(backing: CGSize, preview: Bool) -> CGSize {
        let factor = min(preview ? 1 : 0.5, 1280 / max(1, backing.width, backing.height))
        return CGSize(width: max(2, (backing.width * factor).rounded()),
                      height: max(2, (backing.height * factor).rounded()))
    }
}
