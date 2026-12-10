import AppKit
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
  /// 单次只持有当前场景的一张 1920×480 纹理，避免四组材质同时占用 GPU 内存。
  private var material: MTLTexture?
  private var materialScene: DynamicWallpaper?
  private var scene: DynamicWallpaper = .aurora
  private var speed: Float = 1
  private var canRender = true
  private var wantsPause = true
  private var failed = false
  private var needsFrozenFrame = true
  private var clock: Float = 0
  private var lastFrame: CFTimeInterval = 0
  private let onUnavailable: (String) -> Void

  init(onUnavailable: @escaping (String) -> Void) {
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

  /// 内置长条材质固定上限为 1920×480；其它窗口比例在着色器中按 cover 居中取样。
  private func loadMaterial(_ scene: DynamicWallpaper) {
    guard let device,
      let image = BackdropImageStore.image(
        theme: DynamicWallpaperMaterial.themeName(for: scene),
        viewport: CGSize(width: 1920, height: 480), scale: 1, regular: false)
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
      needsFrozenFrame = true
      Log.info(
        "dynamic wallpaper material loaded scene=\(scene.rawValue) size=\(image.width)x\(image.height)"
      )
    } catch {
      fail("dynamic wallpaper material failed: \(error)")
    }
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
    let factor = min(0.5, 1280 / backing.width)
    let next = CGSize(
      width: (backing.width * factor).rounded(), height: (backing.height * factor).rounded())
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
    }
  }

  /// 极光幕帘、星云气体、太阳日冕和深海折射各有独立的局部变形场。
  /// 纹理只承载场景材质；星底与日冕暗盘尽量保持稳定，不给前景增加离散装饰。
  static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;
    struct Uniforms { float4 screen; };
    struct VertexOut { float4 position [[position]]; float2 uv; };
    constexpr sampler materialSampler(coord::normalized, address::clamp_to_edge, filter::linear);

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

    // 局部涡流与不同方向的气体流叠加，形成可辨认的翻涌；白色恒星单独保留原位。
    float3 cosmos(texture2d<float> image, float2 uv, float2 q, float materialAspect, float t) {
        float3 base = sampleMaterial(image,q);
        float2 p = float2(q.x * materialAspect,q.y);
        float2 vortex = (q - float2(0.57,0.55)) * float2(materialAspect,1.0);
        float turn = 0.22 * sin(t * 0.72) * exp(-dot(vortex,vortex) / 1.45);
        float2 rotated = float2(vortex.x * cos(turn) - vortex.y * sin(turn),
                                vortex.x * sin(turn) + vortex.y * cos(turn));
        float2 flow = float2(fbm(p * 1.45 + float2(t * 0.34,-t * 0.24)),
                             fbm(p * 1.62 + float2(-t * 0.27,t * 0.22) + 8.1)) - 0.47;
        float2 warp = (rotated - vortex) / float2(materialAspect,1.0) + flow * float2(0.045,0.12);
        float3 moving = sampleMaterial(image,deformedUV(q,warp));
        float gas = smoothstep(0.010,0.10,max(saturation(base),saturation(moving)))
                  * smoothstep(0.018,0.12,max(luminance(base),luminance(moving)));
        float3 color = mix(base,moving,gas);
        float pulse = 0.91 + 0.26 * sin(p.x * 2.4 - t * 0.85 + flow.y * 5.0 + p.y * 1.5);
        color *= 1.0 + gas * (pulse - 1.0);
        float star = smoothstep(0.28,0.72,luminance(base)) * (1.0 - smoothstep(0.07,0.22,saturation(base)));
        float twinkle = 0.96 + 0.04 * sin(t * 0.60 + q.x * 32.0 + q.y * 49.0);
        color = mix(color,base * twinkle,star);
        return finishColor(color,uv);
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
        float3 color = mix(base,moving,plasma);
        float heat = (0.88 + 0.16 * turbulence + 0.10 * sin(angle * 7.0 - t * 0.56));
        color *= 1.0 + plasma * (heat - 1.0);
        // 原图右侧耀斑局部压亮，保留丝状纹理而不把网络/存储读数洗白。
        float2 flare = (q - float2(0.804,0.448)) * float2(materialAspect,1.0);
        float localFlare = exp(-dot(flare,flare) / 0.060);
        float highlight = smoothstep(0.34,0.90,luminance(color));
        color /= 1.0 + localFlare * highlight * 0.58;
        return finishColor(color,uv);
    }

    // 折射随深度增强，顶部光束明确摆动并扫过水体；亮度集中在连续光束，不增加粒子群。
    float3 ocean(texture2d<float> image, float2 uv, float2 q, float materialAspect, float t) {
        float2 p = float2(q.x * materialAspect,q.y);
        float wave = sin(p.x * 2.15 - t * 0.84 + 0.65 * sin(p.y * 4.2 + t * 0.49));
        float counter = sin(p.x * 4.1 + p.y * 3.2 + t * 0.72);
        float sway = 0.043 * sin(t * 0.58 + q.y * 1.5);
        float2 refraction = float2(0.015 * wave + sway,0.030 * counter) * (0.24 + 0.76 * q.y);
        float2 at = deformedUV(q,refraction);
        float2 texel = 1.0 / float2(image.get_width(),image.get_height());
        float3 center = sampleMaterial(image,at);
        float3 softened = (center * 2.0 + sampleMaterial(image,at + float2(texel.x * 1.4,0))
                          + sampleMaterial(image,at - float2(texel.x * 1.4,0))
                          + sampleMaterial(image,at + float2(0,texel.y * 1.4))
                          + sampleMaterial(image,at - float2(0,texel.y * 1.4))) / 6.0;
        float microLight = smoothstep(0.12,0.45,luminance(center));
        float3 color = mix(center,softened,0.24 + 0.22 * microLight);
        float2 beam = (q - float2(0.50 + 0.045 * sin(t * 0.58),-0.08)) * float2(materialAspect,1.0);
        float angle = atan2(beam.x,max(beam.y,0.015));
        float rays = sin(angle * 28.0 - t * 0.90 + 0.65 * sin(t * 0.44 + angle * 4.0));
        float top = 1.0 - smoothstep(0.10,0.92,q.y);
        float brightness = 0.87 + 0.34 * rays * top;
        color *= brightness;
        float shaft = pow(0.5 + 0.5 * rays,4.0) * top;
        color += float3(0.008,0.060,0.075) * shaft;
        color *= 0.94 - 0.10 * microLight;
        return finishColor(color,uv);
    }

    fragment float4 wallpaper_fragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                        texture2d<float> image [[texture(0)]]) {
        float viewportAspect = u.screen.x / max(1.0,u.screen.y);
        float materialAspect = float(image.get_width()) / max(1.0,float(image.get_height()));
        float2 q = coverUV(in.uv,viewportAspect,materialAspect);
        float t = u.screen.z;
        int scene = int(u.screen.w + 0.5);
        float3 color;
        if (scene == 1) color = cosmos(image,in.uv,q,materialAspect,t);
        else if (scene == 2) {
            // 将暗盘中心放在画幅右缘附近，不与前景圆形仪表竞争。
            float coverScaleX = min(1.0,viewportAspect / materialAspect);
            q.x -= 0.47 * coverScaleX - 0.231;
            color = corona(image,in.uv,q,materialAspect,t);
        }
        else if (scene == 3) color = ocean(image,in.uv,q,materialAspect,t);
        else color = aurora(image,in.uv,q,materialAspect,t);
        return float4(color,1.0);
    }
    """
}

extension ProceduralWallpaperMetalView: MTKViewDelegate {
  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

  func draw(in view: MTKView) {
    guard canRender, let pipeline, let queue, let material, let drawable = currentDrawable,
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
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()
    command.present(drawable)
    command.commit()
    needsFrozenFrame = false
  }
}

/// 动态场景使用的材质来源。预览与运行态共用同一张纹理，避免缩略图失真。
private enum DynamicWallpaperMaterial {
  static func themeName(for scene: DynamicWallpaper) -> String {
    switch scene {
    case .aurora: return BackgroundTheme.aurora.rawValue
    case .cosmos: return BackgroundTheme.nebula.rawValue
    case .corona: return BackgroundTheme.solarCorona.rawValue
    case .ocean: return BackgroundTheme.abyss.rawValue
    }
  }
}

/// 静态海报使用运行时相同的源材质；图库卡片与无 Metal 回退保持真实构图。
struct DynamicWallpaperPoster: View {
  let scene: DynamicWallpaper

  var body: some View {
    GeometryReader { geometry in
      let aspect = geometry.size.width / max(1, geometry.size.height)
      let coverScaleX = min(1, aspect / 4)
      let shift = scene == .corona ? 0.47 - 0.231 / max(0.01, coverScaleX) : 0
      ZStack {
        Color(red: 0.008, green: 0.012, blue: 0.03)
        BackdropImage(theme: DynamicWallpaperMaterial.themeName(for: scene), regular: false)
          .offset(x: shift * geometry.size.width)
      }
      .clipped()
    }
  }
}
