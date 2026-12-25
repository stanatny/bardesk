import AppKit
import ImageIO
import MetalKit
import QuartzCore
import SwiftUI

/// 动态壁纸把内置高质量纹理作为场景材质，在材质内部做流动、折射和等离子变化。
/// 24fps、半分辨率渲染；不是图片整体平移或缩放，暂停后保留当前帧。
struct ProceduralWallpaperView: NSViewRepresentable {
  let scene: DynamicWallpaper
  let speed: Double
  let paused: Bool
  var renderingAllowed: Bool = true
  let onUnavailable: (String) -> Void

  func makeNSView(context: Context) -> ProceduralWallpaperMetalView {
    let view = ProceduralWallpaperMetalView(onUnavailable: onUnavailable)
    view.update(scene: scene, speed: speed, paused: paused, renderingAllowed: renderingAllowed)
    return view
  }

  func updateNSView(_ view: ProceduralWallpaperMetalView, context: Context) {
    view.update(scene: scene, speed: speed, paused: paused, renderingAllowed: renderingAllowed)
  }
}

final class ProceduralWallpaperMetalView: MTKView {
  private struct Uniforms {
    var screen: SIMD4<Float>  // 宽、高、场景时间、场景编号
  }

  private var queue: MTLCommandQueue?
  private var pipeline: MTLRenderPipelineState?
  /// 单次只持有当前场景的一张底图纹理，纯程序化场景复用透明占位纹理。
  private var material: MTLTexture?
  /// 深海加载鲸鱼，古城加载窗灯分布，其余场景绑定透明占位纹理。
  private var sceneDetail: MTLTexture?
  private var emptyDetail: MTLTexture?
  private var tallMaterial = false
  private var materialScene: DynamicWallpaper?
  private var scene: DynamicWallpaper = .aurora
  private var speed: Float = 1
  private var canRender = true
  private var wantsPause = true
  private var failed = false
  private var needsFrozenFrame = true
  private var clock: Float = 0
  private var lastFrame: CFTimeInterval = 0
  private let debugCadence = ProcessInfo.processInfo.environment["BARDESK_MOTION_DIAGNOSTICS"] == "1"
  private var cadenceStarted: CFTimeInterval = 0
  private var cadenceFrames = 0
  private let onUnavailable: (String) -> Void

  /// 小幅预览保留原始像素，避免半分辨率下的鲸鱼和灯光细节消失。
  private let preview: Bool

  init(preview: Bool = false, onUnavailable: @escaping (String) -> Void) {
    self.preview = preview
    self.onUnavailable = onUnavailable
    let device = MTLCreateSystemDefaultDevice()
    super.init(frame: .zero, device: device)
    (layer as? CAMetalLayer)?.isOpaque = true
    clearColor = MTLClearColor(red: 0.006, green: 0.009, blue: 0.02, alpha: 1)
    framebufferOnly = true
    enableSetNeedsDisplay = false
    autoResizeDrawable = false
    preferredFramesPerSecond = 24
    delegate = self
    isPaused = true
    guard let device else {
      fail("no Metal device")
      return
    }
    queue = device.makeCommandQueue()
    emptyDetail = Self.makeEmptyDetail(device: device)
    guard emptyDetail != nil else {
      fail("dynamic wallpaper detail placeholder failed")
      return
    }
    device.makeLibrary(source: Self.shaderSource, options: nil) { [weak self] library, error in
      DispatchQueue.main.async { [weak self] in
        self?.finishSetup(device: device, library: library, error: error)
      }
    }
  }

  required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  private func fail(_ reason: String) {
    guard !failed else { return }
    failed = true
    isPaused = true
    onUnavailable(reason)
  }

  private func finishSetup(device: MTLDevice, library: MTLLibrary?, error: Error?) {
    guard !failed else { return }
    guard let library,
      let vertex = library.makeFunction(name: "wallpaper_vertex"),
      let fragment = library.makeFunction(name: "wallpaper_fragment")
    else {
      fail("procedural wallpaper compile failed: \(error.map { "\($0)" } ?? "missing entry point")")
      return
    }
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = vertex
    descriptor.fragmentFunction = fragment
    descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
    descriptor.colorAttachments[0].isBlendingEnabled = false
    do {
      pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
      applyPausedState()
      Log.info(
        "dynamic wallpaper ready scene=\(scene.rawValue) device=\(device.name) fps=24 opaque=true")
    } catch {
      fail("procedural wallpaper pipeline failed: \(error)")
    }
  }

  func update(scene: DynamicWallpaper, speed: Double, paused: Bool, renderingAllowed: Bool) {
    canRender = renderingAllowed
    if materialScene != scene { loadMaterial(scene) }
    if self.scene != scene {
      self.scene = scene
      clock = 0
      lastFrame = 0
      needsFrozenFrame = true
    }
    self.speed = Float(min(3, max(0.25, speed.isFinite ? speed : 1)))
    wantsPause = paused
    applyPausedState()
  }

  /// 根据画幅选择材质。日冕与鲸鱼等需要精确定位的细节沿用各自的坐标系。
  private func loadMaterial(_ scene: DynamicWallpaper) {
    sceneDetail = nil
    if scene == .dune {
      guard let device,
        let city = loadOasisTexture("oasis-city", device: device),
        let lights = loadOasisTexture("oasis-lights", device: device)
      else {
        fail("oasis wallpaper textures unavailable")
        return
      }
      material = city
      sceneDetail = lights
      materialScene = scene
      needsFrozenFrame = true
      return
    }
    // 纯程序场景无需底图，静态海报仅供图库、回退和载入时使用。
    guard let theme = DynamicWallpaperMaterial.texture(for: scene) else {
      material = emptyDetail
      materialScene = scene
      needsFrozenFrame = true
      return
    }
    let regular = DynamicWallpaperMaterial.useTallSource(scene, viewport: bounds.size)
    tallMaterial = regular
    guard let device,
      let image = BackdropImageStore.image(
        theme: theme, viewport: CGSize(width: 1920, height: regular ? 1088 : 480),
        scale: 1, regular: regular)
    else {
      fail("dynamic wallpaper material missing: \(scene.rawValue)")
      return
    }
    do {
      material = try MTKTextureLoader(device: device).newTexture(
        cgImage: image,
        options: [
          .SRGB: false,
          .origin: MTKTextureLoader.Origin.topLeft.rawValue,
          .generateMipmaps: false,
        ])
      materialScene = scene
      sceneDetail = scene == .ocean ? loadOceanWhale(device: device) : nil
      needsFrozenFrame = true
      Log.info(
        "dynamic wallpaper material loaded scene=\(scene.rawValue) size=\(image.width)x\(image.height)"
      )
    } catch {
      fail("dynamic wallpaper material failed: \(error)")
    }
  }

  // 城市和窗灯共用同一套原始图像坐标，长条屏与竖屏由着色器各自取景。
  private func loadOasisTexture(_ name: String, device: MTLDevice) -> MTLTexture? {
    guard let url = Resources.url(forResource: name, withExtension: "webp"),
      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    return try? MTKTextureLoader(device: device).newTexture(
      cgImage: image, options: [.SRGB: false, .origin: MTKTextureLoader.Origin.topLeft.rawValue])
  }

  private static func makeEmptyDetail(device: MTLDevice) -> MTLTexture? {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
    descriptor.usage = .shaderRead
    descriptor.storageMode = .shared
    guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
    let transparent: [UInt8] = [0, 0, 0, 0]
    transparent.withUnsafeBytes { bytes in
      texture.replace(
        region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0,
        withBytes: bytes.baseAddress!, bytesPerRow: 4)
    }
    texture.label = "empty wallpaper detail"
    return texture
  }

  /// 统一上传预乘 alpha 的 RGBA8，着色器也按预乘 alpha 混合，避免透明边缘变黑。
  /// 与主材质相同使用非 sRGB 纹理格式；最长边含透明护边不超过 1024 像素。
  private func loadOceanWhale(device: MTLDevice) -> MTLTexture? {
    guard let url = Resources.url(forResource: "ocean-whale", withExtension: "png"),
      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 1020,
        ] as CFDictionary)
    else {
      Log.warn("ocean whale texture unavailable; using transparent detail")
      return nil
    }
    let width = image.width + 4
    let height = image.height + 4
    let bytesPerRow = width * 4
    var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
    let decoded = pixels.withUnsafeMutableBytes { bytes -> Bool in
      guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
          data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: bytesPerRow, space: colorSpace,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
      else { return false }
      context.interpolationQuality = .high
      context.draw(
        image, in: CGRect(x: 2, y: 2, width: CGFloat(image.width), height: CGFloat(image.height)))
      return true
    }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
    descriptor.usage = .shaderRead
    descriptor.storageMode = .shared
    guard decoded, let texture = device.makeTexture(descriptor: descriptor) else {
      Log.warn("ocean whale texture upload failed; using transparent detail")
      return nil
    }
    pixels.withUnsafeBytes { bytes in
      texture.replace(
        region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
        withBytes: bytes.baseAddress!, bytesPerRow: bytesPerRow)
    }
    texture.label = "ocean whale premultiplied RGBA"
    Log.info("ocean whale texture loaded size=\(width)x\(height) premultiplied=true")
    return texture
  }

  private func applyPausedState() {
    let pause = wantsPause || !canRender || window == nil || pipeline == nil || failed
    if isPaused != pause {
      isPaused = pause
      lastFrame = 0
    }
    if pause, canRender, needsFrozenFrame, pipeline != nil, window != nil, drawableSize.width > 1,
      drawableSize.height > 1
    {
      draw()
    }
  }

  override func viewWillMove(toWindow newWindow: NSWindow?) {
    super.viewWillMove(toWindow: newWindow)
    if newWindow == nil {
      isPaused = true
      lastFrame = 0
    }
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    applyPausedState()
  }

  override func layout() {
    super.layout()
    let scale = window?.backingScaleFactor ?? 1
    let backing = CGSize(width: bounds.width * scale, height: bounds.height * scale)
    guard backing.width > 1, backing.height > 1 else { return }
    if DynamicWallpaperMaterial.texture(for: scene) != nil,
       tallMaterial != DynamicWallpaperMaterial.useTallSource(scene, viewport: bounds.size) {
      loadMaterial(scene)
    }
    let next = WallpaperFraming.drawableSize(backing: backing, preview: preview)
    if drawableSize != next {
      drawableSize = next
      needsFrozenFrame = true
    }
    applyPausedState()
  }

  private var sceneIndex: Float {
    switch scene {
    case .aurora: return 0
    case .cosmos: return 1
    case .corona: return 2
    case .ocean: return 3
    case .mist: return 4
    case .koi: return 5
    case .drive: return 6
    case .prism: return 7
    case .dune: return 8
    case .beacon: return 9
    }
  }

  /// 极光幕帘、银河平移、太阳日冕和深海折射使用独立的场景运动。
  /// 新增天体与水下生物放在前景空隙，保持仪表和读数清楚。
  static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;
    struct Uniforms { float4 screen; };
    struct VertexOut { float4 position [[position]]; float2 uv; };
    constexpr sampler materialSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    constexpr sampler detailSampler(coord::normalized, address::clamp_to_zero, filter::linear);

    vertex VertexOut wallpaper_vertex(uint vid [[vertex_id]]) {
        float2 p = float2((vid << 1) & 2, vid & 2);
        VertexOut out;
        out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
        out.uv = p;
        return out;
    }

    float hash21(float2 p) {
        float3 q = fract(float3(p.xyx) * 0.1031);
        q += dot(q, q.yzx + 33.33);
        return fract((q.x + q.y) * q.z);
    }
    float noise2(float2 p) {
        float2 i = floor(p), f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash21(i), hash21(i + float2(1,0)), u.x),
                   mix(hash21(i + float2(0,1)), hash21(i + float2(1,1)), u.x), u.y);
    }
    float fbm(float2 p) {
        float a = 0.5, n = 0;
        for (int i = 0; i < 4; i++) {
            n += a * noise2(p);
            p = float2(p.x * 1.73 - p.y * 0.91, p.x * 0.91 + p.y * 1.73) + 5.31;
            a *= 0.5;
        }
        return n;
    }
    float luminance(float3 color) { return dot(color, float3(0.2126,0.7152,0.0722)); }
    float saturation(float3 color) { return max(max(color.r,color.g),color.b) - min(min(color.r,color.g),color.b); }
    float2 coverUV(float2 uv, float viewportAspect, float materialAspect) {
        float2 topDown = float2(uv.x, 1.0 - uv.y);
        float2 scale = viewportAspect < materialAspect
                     ? float2(viewportAspect / materialAspect, 1.0)
                     : float2(1.0, materialAspect / viewportAspect);
        return (topDown - 0.5) * scale + 0.5;
    }
    float3 sampleMaterial(texture2d<float> image, float2 uv) {
        return image.sample(materialSampler, clamp(uv,float2(0.001),float2(0.999))).rgb;
    }
    // 大幅局部形变在材质边缘归零，避免越界取样把边缘星点拉成线。
    float2 deformedUV(float2 q, float2 displacement) {
        float2 edge = smoothstep(float2(0.0),float2(0.12,0.24),q)
                    * smoothstep(float2(0.0),float2(0.12,0.24),1.0 - q);
        return q + displacement * edge.x * edge.y;
    }
    float3 finishColor(float3 color, float2 uv) {
        float vignette = 1.0 - 0.16 * dot(uv - 0.5, uv - 0.5);
        return clamp(color * vignette, 0.0, 1.0);
    }

    // 幕帘在数秒内完成可辨认的起伏；原位与变形后的有色区域共同决定边界，避免双重遮罩把运动削弱。
    float3 aurora(texture2d<float> image, float2 uv, float2 q, float materialAspect, float t) {
        float3 base = sampleMaterial(image,q);
        float2 p = float2(q.x * materialAspect,q.y);
        float wave = sin(p.x * 2.25 + t * 0.86 + 0.65 * sin(p.y * 3.2 - t * 0.43));
        float fiber = sin(p.x * 8.5 - t * 1.18 + p.y * 2.0);
        float2 deformation = float2(0.016 * sin(p.y * 4.0 + t * 0.68) + 0.004 * fiber,
                                    0.092 * wave + 0.022 * fiber);
        float3 flowing = sampleMaterial(image,deformedUV(q,deformation));
        float curtain = smoothstep(0.012,0.12,max(saturation(base),saturation(flowing)))
                      * smoothstep(0.018,0.12,max(luminance(base),luminance(flowing)));
        float radiance = 0.91 + 0.31 * sin(p.x * 3.3 - t * 1.02 + p.y * 1.1);
        float3 color = mix(base,flowing,curtain);
        color *= 1.0 + curtain * (radiance - 1.0);
        color += float3(0.004,0.018,0.021) * curtain * (0.5 + 0.5 * fiber);
        return finishColor(color,uv);
    }

    // 银河保持星点与云带的相对位置，使用有余量的整体取景平移，不再扭曲气体。
    float3 cosmos(texture2d<float> image, float2 uv, float2 q, float materialAspect, float t) {
        float2 drift = float2(0.074 * sin(t * 0.042),-0.014 * sin(t * 0.032));
        float2 at = (q - 0.5) * 0.84 + 0.5 + drift;
        return finishColor(sampleMaterial(image,at),uv);
    }

    // 太阳暗盘保持原图几何；极坐标变形仅作用于盘外等离子与日冕光丝。
    float3 corona(texture2d<float> image, float2 uv, float2 q, float materialAspect, float t) {
        float3 base = sampleMaterial(image,q);
        float2 center = float2(0.731,0.531);
        float2 p = (q - center) * float2(materialAspect,1.0);
        float radius = length(p);
        float angle = atan2(p.y,p.x);
        float plasma = smoothstep(0.302,0.333,radius) * (1.0 - smoothstep(0.86,1.42,radius));
        float turbulence = fbm(float2(angle * 3.2 + t * 0.16,radius * 9.0 - t * 0.19));
        float rotate = 0.027 * t + 0.033 * sin(angle * 4.0 - t * 0.41 + radius * 6.0);
        float targetAngle = angle + plasma * rotate;
        float targetRadius = radius + plasma * (0.016 * sin(angle * 10.0 - t * 0.81)
                                                + 0.020 * (turbulence - 0.45));
        float2 materialUV = center + float2(cos(targetAngle),sin(targetAngle)) * targetRadius / float2(materialAspect,1.0);
        float3 moving = sampleMaterial(image,materialUV);
        // 扭转后的采样接近边缘时退回原画，避免把边缘像素拖成射线。
        float2 border = min(materialUV, 1.0 - materialUV);
        float3 color = mix(base,moving,plasma * smoothstep(0.0,0.06,min(border.x,border.y)));
        float heat = (0.88 + 0.16 * turbulence + 0.10 * sin(angle * 7.0 - t * 0.56));
        color *= 1.0 + plasma * (heat - 1.0);
        // 原图右侧耀斑局部压亮，保留丝状纹理而不把网络/存储读数洗白。
        float2 flare = (q - float2(0.804,0.448)) * float2(materialAspect,1.0);
        float localFlare = exp(-dot(flare,flare) / 0.060);
        float highlight = smoothstep(0.34,0.90,luminance(color));
        color /= 1.0 + localFlare * highlight * 0.58;
        return finishColor(color,uv);
    }

    // 小型行星的亮面朝向右侧太阳；彗星独立穿过标题下方的空隙，避免复制仪表盘圆形。
    float3 spaceDetails(float3 color, float2 uv, float aspect, float t) {
        float2 screen = float2(uv.x,1.0 - uv.y);
        float2 planetCenter = float2(0.315 + 0.004 * sin(t * 0.045),0.190 + 0.006 * sin(t * 0.07));
        float2 planet = (screen - planetCenter) * float2(aspect,1.0) / min(0.077,0.15*aspect);
        float radius = length(planet);
        if (radius < 1.04) {
            float edge = 1.0 - smoothstep(0.98,1.02,radius);
            float3 normal = float3(planet,sqrt(max(0.0,1.0 - dot(planet,planet))));
            float diffuse = max(0.0,dot(normal,normalize(float3(0.89,-0.28,0.35))));
            float longitude = atan2(normal.x,max(0.01,normal.z));
            float clouds = fbm(float2(longitude * 2.2 + t * 0.035,normal.y * 4.5));
            float bands = 0.5 + 0.5 * sin(normal.y * 12.0 + clouds * 3.5);
            float3 surface = mix(float3(0.055,0.085,0.12),float3(0.17,0.23,0.29),bands * 0.55 + clouds * 0.35);
            float3 sphere = surface * (0.13 + 1.35 * diffuse);
            float atmosphere = pow(max(0.0,1.0 - normal.z),3.0) * pow(diffuse,0.6);
            sphere += float3(0.10,0.20,0.31) * atmosphere * 0.90;
            color = mix(color,sphere,edge);
        }
        float phase = fract(t / 38.0 + 0.28);
        float2 head = float2(-0.18 + phase * 0.90,0.17 + phase * 0.12);
        float2 direction = normalize(float2(0.90 * aspect,0.12));
        float2 delta = (screen - head) * float2(aspect,1.0);
        float behind = -dot(delta,direction);
        float across = abs(dot(delta,float2(-direction.y,direction.x)));
        float gate = smoothstep(0.0,0.08,phase) * (1.0 - smoothstep(0.90,1.0,phase));
        float width = 0.0028 + 0.011 * clamp(behind / 0.27,0.0,1.0);
        float tail = exp(-across * across / (width * width)) * exp(-max(0.0,behind) * 11.0)
                   * smoothstep(-0.004,0.010,behind) * (1.0 - smoothstep(0.22,0.29,behind));
        float core = exp(-dot(delta,delta) / 0.000027);
        color += (float3(0.144,0.252,0.336) * tail + float3(0.56,0.714,0.812) * core) * gate;
        return clamp(color,0.0,1.0);
    }

    float cross2(float2 a, float2 b) { return a.x * b.y - a.y * b.x; }
    float triangleMask(float2 p, float2 a, float2 b, float2 c, float feather) {
        float winding = sign(cross2(b - a,c - a));
        float ab = cross2(b - a,p - a) * winding / max(0.0001,length(b - a));
        float bc = cross2(c - b,p - b) * winding / max(0.0001,length(c - b));
        float ca = cross2(a - c,p - c) * winding / max(0.0001,length(a - c));
        return smoothstep(-feather,feather,min(ab,min(bc,ca)));
    }
    float ellipseMask(float2 p, float2 center, float2 radii, float feather) {
        float distance = (length((p - center) / radii) - 1.0) * min(radii.x,radii.y);
        return 1.0 - smoothstep(-feather,feather,distance);
    }

    float fishMask(float2 p, float feather) {
        float body = ellipseMask(p,float2(0.0),float2(0.024,0.008),feather);
        float tail = triangleMask(p,float2(-0.018,0.0),float2(-0.037,-0.012),float2(-0.037,0.012),feather);
        return max(body,tail);
    }

    // 在材质的等比例空间做逆向骨骼旋转，一次采样保留原图透明轮廓，避免旧鳍与新鳍重叠。
    float2 inverseWhaleJoint(float2 at, float2 hinge, float angle, float assetAspect) {
        float2 p = (at - hinge) * float2(assetAspect,1.0);
        float c = cos(angle), s = sin(angle);
        return hinge + float2(c * p.x + s * p.y,-s * p.x + c * p.y) / float2(assetAspect,1.0);
    }

    float2 swimmingWhaleUV(float2 at, float assetAspect, float stroke) {
        // 以头部附近为支点轻微俯仰，眼睛与吻部基本稳定，躯干起伏向尾柄传递。
        at = inverseWhaleJoint(at,float2(0.86,0.30),0.024 * sin(stroke - 0.55),assetAspect);
        float tailWeight = 1.0 - smoothstep(0.13,0.72,at.x);
        float lag = (0.72 - at.x) * 2.1;
        float tailStroke = 0.082 * sin(stroke - lag) + 0.018 * sin(stroke * 2.0 - lag - 0.35);
        at.y += tailStroke * tailWeight * tailWeight;
        // 尾鳍绕尾柄上下拍水；权重在尾柄前平滑归零，不牵动头部和胸鳍。
        float flukeWeight = 1.0 - smoothstep(0.10,0.30,at.x);
        at = inverseWhaleJoint(at,float2(0.21,0.43),0.14 * sin(stroke - 1.35) * flukeWeight,assetAspect);

        // 胸鳍采用平滑极坐标扇区，根部固定、鳍尖错相划水，避免矩形遮罩的梯度造成皮肤折叠。
        float2 hinge = float2(0.72,0.46);
        float2 p = (at - hinge) * float2(assetAspect,1.0);
        float2 axis = normalize(float2(-0.34 * assetAspect,0.45));
        float radius = length(p);
        float angle = atan2(cross2(axis,p),dot(axis,p));
        float radial = smoothstep(0.10,0.32,radius) * (1.0 - smoothstep(1.02,1.30,radius));
        float sector = smoothstep(-0.95,-0.15,angle) * (1.0 - smoothstep(0.03,0.58,angle));
        float finWeight = radial * sector;
        float finStroke = 0.22 * sin(stroke + 0.65) + 0.035 * sin(stroke * 2.0 + 0.30);
        return inverseWhaleJoint(at,hinge,finStroke * finWeight,assetAspect);
    }

    float3 marineLife(float3 color, texture2d<float> whale, float2 uv, float aspect, float t) {
        float2 screen = float2(uv.x,1.0 - uv.y);
        float schoolPhase = fract(t / 185.0 + 0.36);
        // 用归一化后的短边控制鱼群宽度，整群出画再回绕。
        float schoolScale = min(1.0,aspect*1.35);
        float margin = max(0.20,0.28*schoolScale/aspect);
        float2 school = float2(mix(-margin,1.0+margin,schoolPhase),0.735);
        if (abs(screen.y - school.y) < 0.075 && abs(screen.x - school.x)*aspect < 0.28*schoolScale) {
            for (int i = 0; i < 7; i++) {
                float f = float(i);
                float2 center = float2(school.x * aspect + (f - 3.0) * 0.075 * schoolScale,
                                       school.y + 0.018 * sin(f * 1.9) + 0.008 * sin(t * 1.1 + f));
                float size = schoolScale * (0.72 + 0.28 * hash21(float2(f,4.1)));
                float2 local = (screen * float2(aspect,1.0) - center) / size;
                local.y += 0.0025 * sin(t * 4.2 + f * 1.7 + local.x * 42.0);
                float mask = fishMask(local,0.0020 / size);
                color = mix(color,float3(0.014,0.069,0.082),mask * 0.72);
            }
        }
        // 约四秒一次尾部推进，胸鳍错相划水；降低前进速度，让游泳姿态成为主要动作。
        float stroke = t * 1.50;
        float whalePhase = fract(t / 320.0 + 0.46);
        float whaleWidth = min(0.84,aspect*0.76);
        float padding = max(0.22,0.56*whaleWidth/aspect);
        float2 center = float2(mix(-padding,1.0+padding,whalePhase),0.305 + 0.004 * sin(stroke - 0.30));
        float assetAspect = float(whale.get_width()) / max(1.0,float(whale.get_height()));
        float2 spriteSize = float2(whaleWidth,whaleWidth / assetAspect);
        float2 at = (screen - center) * float2(aspect,1.0) / spriteSize + 0.5;
        at = swimmingWhaleUV(at,assetAspect,stroke);
        if (all(at >= 0.0) && all(at <= 1.0)) {
            float4 animal = whale.sample(detailSampler,at);
            float opacity = 0.86;
            float3 underwater = animal.rgb * float3(0.48,0.72,0.82)
                              + float3(0.015,0.065,0.078) * animal.a * 0.17;
            color = color * (1.0 - animal.a * opacity) + underwater * opacity;
        }
        return color;
    }

    // 光束改为三条宽柔体积光，原材质顶部的细条纹横向柔化；水下生物使用独立深度层。
    float3 ocean(texture2d<float> image, texture2d<float> whale, float2 uv, float2 q, float materialAspect, float viewportAspect, float t) {
        float2 p = float2(q.x * materialAspect,q.y);
        float wave = sin(p.x * 2.15 - t * 0.84 + 0.65 * sin(p.y * 4.2 + t * 0.49));
        float counter = sin(p.x * 4.1 + p.y * 3.2 + t * 0.72);
        float sway = 0.029 * sin(t * 0.58 + q.y * 1.5);
        float2 refraction = float2(0.011 * wave + sway,0.022 * counter) * (0.24 + 0.76 * q.y);
        float2 at = deformedUV(q,refraction);
        float3 center = sampleMaterial(image,at);
        float3 diffuse = (center * 2.0 + sampleMaterial(image,at + float2(0.018,0.004))
                          + sampleMaterial(image,at - float2(0.018,0.004))
                          + sampleMaterial(image,at + float2(0.040,-0.004))
                          + sampleMaterial(image,at - float2(0.040,-0.004))) / 6.0;
        float top = 1.0 - smoothstep(0.04,0.42,q.y);
        float3 color = mix(center,diffuse,top * 0.82);
        float depth = q.y + 0.12;
        float centerA = materialAspect*0.5 - 1.10 * depth + 0.030 * sin(t * 0.43);
        float centerB = materialAspect*0.5 + 0.10 * depth + 0.045 * sin(t * 0.34 + 1.1);
        float centerC = materialAspect*0.5 + 1.40 * depth + 0.035 * sin(t * 0.48 + 3.0);
        float shaftA = exp(-pow((p.x - centerA) / (0.085 + 0.16 * q.y),2.0));
        float shaftB = exp(-pow((p.x - centerB) / (0.10 + 0.19 * q.y),2.0));
        float shaftC = exp(-pow((p.x - centerC) / (0.075 + 0.17 * q.y),2.0));
        float shafts = (0.48 * shaftA + 0.66 * shaftB + 0.40 * shaftC) * exp(-q.y * 1.65);
        color *= 0.86 + 0.10 * sin(p.x * 1.8 - t * 0.55 + q.y * 1.1);
        color += float3(0.009,0.061,0.077) * shafts;
        color = marineLife(color,whale,uv,viewportAspect,t);
        return finishColor(color,uv);
    }

    \(MistWallpaper.source)
    \(KoiWallpaper.source)
    \(DriveWallpaper.source)
    \(PrismWallpaper.source)
    \(DuneWallpaper.source)
    \(BeaconWallpaper.source)

    fragment float4 wallpaper_fragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                        texture2d<float> image [[texture(0)]],
                                        texture2d<float> detail [[texture(1)]]) {
        float viewportAspect = u.screen.x / max(1.0,u.screen.y);
        float materialAspect = float(image.get_width()) / max(1.0,float(image.get_height()));
        float2 q = coverUV(in.uv,viewportAspect,materialAspect);
        float t = u.screen.z;
        int scene = int(u.screen.w + 0.5);
        float3 color;
        if (scene == 1) color = cosmos(image,in.uv,q,materialAspect,t);
        else if (scene == 2) {
            // 与静态海报相同的裁切锚点。只移动可裁掉的部分，不让采样超出原画。
            float2 visible = min(float2(1.0),float2(viewportAspect/materialAspect,materialAspect/viewportAspect));
            q += (1.0-visible)*float2(0.154,0.031);
            color = spaceDetails(corona(image,in.uv,q,materialAspect,t),in.uv,viewportAspect,t);
        }
        else if (scene == 3) color = ocean(image,detail,in.uv,q,materialAspect,viewportAspect,t);
        else if (scene >= 4) {
            float2 topDown = float2(in.uv.x, 1.0 - in.uv.y);
            if (scene == 4) color = mistScene(topDown,viewportAspect,t);
            else if (scene == 5) color = koiScene(topDown,viewportAspect,t);
            else if (scene == 6) color = driveScene(image,topDown,viewportAspect,t);
            else if (scene == 7) color = prismScene(topDown,viewportAspect,t);
            else if (scene == 8) color = duneScene(image,detail,topDown,viewportAspect,t);
            else color = beaconScene(topDown,viewportAspect,t);
            color = finishColor(color,in.uv);
        }
        else color = aurora(image,in.uv,q,materialAspect,t);
        return float4(color,1.0);
    }
    """
}

extension ProceduralWallpaperMetalView: MTKViewDelegate {
  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

  func draw(in view: MTKView) {
    guard canRender, let pipeline, let queue, let material, let emptyDetail, let drawable = currentDrawable,
      let pass = currentRenderPassDescriptor, let command = queue.makeCommandBuffer(),
      let encoder = command.makeRenderCommandEncoder(descriptor: pass)
    else { return }
    let now = CACurrentMediaTime()
    if !wantsPause {
      clock += Float(lastFrame > 0 ? min(0.25, now - lastFrame) : 0) * speed
    }
    lastFrame = now
    var uniforms = Uniforms(
      screen: SIMD4(Float(drawableSize.width), Float(drawableSize.height), clock, sceneIndex))
    encoder.setRenderPipelineState(pipeline)
    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
    encoder.setFragmentTexture(material, index: 0)
    encoder.setFragmentTexture(sceneDetail ?? emptyDetail, index: 1)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()
    command.present(drawable)
    command.commit()
    needsFrozenFrame = false
    if debugCadence {
      cadenceFrames += 1
      if cadenceStarted == 0 { cadenceStarted = now }
      if now - cadenceStarted >= 1 {
        Log.info("dynamic draw cadence frames=\(cadenceFrames) elapsed=\(String(format: "%.3f", now - cadenceStarted)) clock=\(String(format: "%.3f", clock)) visible=\(window?.occlusionState.contains(.visible) == true) paused=\(isPaused)")
        cadenceStarted = now
        cadenceFrames = 0
      }
    }
  }
}

/// 原有四款的封面沿用底图，其余场景使用着色器生成的海报。
enum DynamicWallpaperMaterial {
  static func useTallSource(_ scene: DynamicWallpaper, viewport: CGSize) -> Bool {
    switch scene {
    case .aurora, .cosmos, .ocean: return WallpaperFraming.useTallSource(viewport)
    case .drive: return true
    default: return false
    }
  }

  static func themeName(for scene: DynamicWallpaper) -> String {
    scene == .drive ? scene.rawValue : texture(for: scene) ?? scene.rawValue
  }

  static func texture(for scene: DynamicWallpaper) -> String? {
    switch scene {
    case .aurora: return BackgroundTheme.aurora.rawValue
    case .cosmos: return BackgroundTheme.nebula.rawValue
    case .corona: return BackgroundTheme.solarCorona.rawValue
    case .ocean: return BackgroundTheme.abyss.rawValue
    case .drive: return BackgroundTheme.cyberNight.rawValue
    case .mist, .koi, .prism, .dune, .beacon: return nil
    }
  }
}

/// 图库与无 Metal 回退复用源材质或对应着色器渲染的海报。
struct DynamicWallpaperPoster: View {
  let scene: DynamicWallpaper

  var body: some View {
    GeometryReader { geometry in
      let tall = DynamicWallpaperMaterial.useTallSource(scene, viewport: geometry.size)
      ZStack {
        Color(red: 0.008, green: 0.012, blue: 0.03)
        BackdropImage(theme: DynamicWallpaperMaterial.themeName(for: scene), regular: tall)
          .scaleEffect(scene == .cosmos ? 1 / 0.84 : 1)
      }
      .clipped()
    }
  }
}
