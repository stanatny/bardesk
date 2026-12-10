import AppKit
import MetalKit
import QuartzCore
import SwiftUI

/// 独立的动态壁纸：每个像素均由场景着色器生成，下面不垫主题照片。
/// 24fps、半分辨率渲染；暂停后保留当前帧，冷启动暂停时也会绘制一帧。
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
    case .orbs: return 1
    case .cosmos: return 2
    }
  }

  /// 三套独立场景：域扭曲丝带、带折射高光的浮动球体、流动星云与多层星点。
  /// 所有形态随时间变化，既不采样主题图片，也不使用图片平移或缩放。
  static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;
    struct Uniforms { float4 screen; };
    struct VertexOut { float4 position [[position]]; float2 uv; };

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
    float3 finishColor(float3 color, float2 uv) {
        float vignette = 1.0 - 0.32 * dot(uv - 0.5, uv - 0.5);
        return (1.0 - exp(-max(color, 0.0) * 1.12)) * vignette;
    }

    float3 aurora(float2 uv, float aspect, float t) {
        float2 p = float2(uv.x * aspect, uv.y);
        float n = fbm(p * 0.95 + float2(t * 0.105, -t * 0.08));
        float warp = 0.14 * sin(uv.x * 6.0 + t * 0.43)
                   + 0.065 * sin(uv.x * 13.0 - t * 0.34) + 0.29 * (n - 0.46);
        float y = uv.y + warp;
        float3 color = float3(0.006, 0.014, 0.031);
        float3 tones[3] = { float3(0.02, 0.95, 0.62), float3(0.04, 0.43, 1.0), float3(0.65, 0.15, 0.92) };
        for (int k = 0; k < 3; k++) {
            float f = float(k);
            float center = 0.25 + 0.23 * f + 0.055 * sin(uv.x * 5.0 + f * 2.1 + t * 0.31);
            float width = 0.060 + 0.024 * sin(uv.x * 8.0 - t * 0.5 + f);
            float d = (y - center) / width;
            float silk = exp(-d * d * 0.72);
            float edge = exp(-pow((abs(y - center) - width * 0.58) / 0.012, 2.0));
            float light = 0.66 + 0.34 * sin(uv.x * 9.0 - t * 0.72 + f * 1.9);
            float3 hue = mix(tones[k], tones[(k + 1) % 3], 0.34 + 0.28 * sin(uv.x * 3.0 + t * 0.2));
            color += hue * (silk * 1.18 + edge * 0.16) * light;
            color += tones[k] * exp(-d * d * 0.10) * 0.09;
        }
        color *= 0.78 + 0.22 * smoothstep(0.0, 1.0, uv.x);
        return finishColor(color, uv);
    }

    float3 orbs(float2 uv, float aspect, float t) {
        float2 p = float2(uv.x * aspect, uv.y);
        float3 color = float3(0.006, 0.009, 0.025);
        float3 tones[6] = { float3(0.03,0.8,0.82), float3(0.22,0.35,1.0), float3(0.9,0.22,0.56),
                            float3(0.14,0.86,0.63), float3(0.74,0.34,1.0), float3(0.08,0.52,1.0) };
        for (int k = 0; k < 6; k++) {
            float f = float(k), phase = f * 2.39996;
            float2 c = float2((0.11 + 0.158 * f + 0.055 * sin(t * 0.29 + phase)) * aspect,
                             0.49 + 0.26 * sin(t * 0.22 + phase));
            float radius = 0.21 + 0.10 * (0.5 + 0.5 * sin(phase * 2.7));
            float2 q = (p - c) / radius;
            float d = length(q);
            float3 tint = mix(tones[k], tones[(k + 1) % 6], 0.24 + 0.20 * sin(t * 0.17 + phase));
            color += tint * exp(-d * d * 1.65) * 0.085;
            if (d < 1.08) {
                float surface = 1.0 - smoothstep(0.975, 1.025, d);
                float z = sqrt(max(0.0, 1.0 - min(d * d, 1.0)));
                float3 normal = normalize(float3(q, z));
                float fresnel = pow(1.0 - z, 2.5);
                float refraction = 0.5 + 0.5 * sin(q.x * 3.8 + q.y * 2.4 + z * 6.0 + t * 0.45 + phase);
                float highlight = pow(max(0.0, dot(normal, normalize(float3(-0.45,0.65,1.0)))), 35.0);
                float rim = exp(-pow((d - 0.935) / 0.034, 2.0));
                float3 glass = tint * (0.08 + 0.28 * refraction + 0.60 * fresnel);
                glass += mix(tint, float3(0.9,0.98,1.0), 0.64) * rim * 0.65;
                glass += float3(0.75,0.92,1.0) * highlight * 1.4;
                color += glass * surface;
            }
        }
        return finishColor(color, uv);
    }

    float starLayer(float2 p, float t, float density, float threshold, float drift) {
        float2 grid = (p + float2(t * drift, t * drift * 0.38)) * density;
        float2 cell = floor(grid), local = fract(grid);
        float rnd = hash21(cell);
        float2 offset = float2(hash21(cell + 8.3), hash21(cell + 41.1)) * 0.60 + 0.20;
        float radius = length(local - offset);
        float star = exp(-radius * radius * 165.0) * step(threshold, rnd);
        float twinkle = 0.58 + 0.42 * sin(t * (0.7 + rnd) + rnd * 71.0);
        return star * twinkle;
    }
    float3 cosmos(float2 uv, float aspect, float t) {
        float2 p = float2(uv.x * aspect, uv.y);
        float2 drift = float2(t * 0.045, -t * 0.028);
        float2 bend = float2(fbm(p * 1.15 + drift), fbm(p * 1.15 - drift + 6.73));
        float cloud = fbm(p * 2.1 + bend * 1.9 + drift);
        float filaments = fbm(p * 4.2 - bend * 1.4 - drift * 1.2);
        float axis = uv.y - (0.44 + 0.17 * sin(uv.x * 4.0 + t * 0.13));
        float band = exp(-axis * axis * 7.0);
        float gas = smoothstep(0.30, 0.83, cloud) * band;
        float knots = pow(max(0.0, filaments), 3.5) * gas;
        float3 deepBlue = float3(0.07,0.20,0.70);
        float3 violet = float3(0.54,0.14,0.73);
        float3 rose = float3(0.96,0.29,0.52);
        float3 color = float3(0.006,0.008,0.025);
        color += mix(deepBlue, violet, smoothstep(0.22,0.83, bend.x)) * gas * 1.65;
        color += mix(violet, rose, bend.y) * knots * 2.3;
        float stars = starLayer(p, t, 48.0, 0.986, 0.009)
                    + starLayer(p, t, 25.0, 0.991, -0.014) * 1.3;
        color += float3(0.64,0.79,1.0) * stars;
        return finishColor(color, uv);
    }

    fragment float4 wallpaper_fragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv;
        float aspect = u.screen.x / max(1.0, u.screen.y);
        float t = u.screen.z;
        int scene = int(u.screen.w + 0.5);
        float3 color;
        if (scene == 1) color = orbs(uv, aspect, t);
        else if (scene == 2) color = cosmos(uv, aspect, t);
        else color = aurora(uv, aspect, t);
        return float4(color, 1.0);
    }
    """
}

extension ProceduralWallpaperMetalView: MTKViewDelegate {
  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

  func draw(in view: MTKView) {
    guard canRender, let pipeline, let queue, let drawable = currentDrawable,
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
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()
    command.present(drawable)
    command.commit()
    needsFrozenFrame = false
  }
}

/// 动态场景的静态海报：用于图库缩略图、离屏渲染和无 Metal 设备的同场景回退。
/// 它只描绘对应动态壁纸的构图；不会读取静态照片图库。
struct DynamicWallpaperPoster: View {
  let scene: DynamicWallpaper

  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width
      let h = geo.size.height
      ZStack {
        Color(red: 0.008, green: 0.012, blue: 0.03)
        switch scene {
        case .aurora:
          ForEach(0..<3, id: \.self) { i in
            Capsule()
              .fill(
                LinearGradient(colors: ribbonColors(i), startPoint: .leading, endPoint: .trailing)
              )
              .frame(width: w * 1.35, height: h * 0.25)
              .rotationEffect(.degrees(-11 + Double(i) * 5))
              .blur(radius: max(2, h * 0.035))
              .offset(x: w * 0.08, y: h * (-0.26 + Double(i) * 0.25))
          }
        case .orbs:
          ForEach(0..<6, id: \.self) { i in
            let diameter = h * (0.42 + Double(i % 3) * 0.09)
            Circle()
              .fill(
                RadialGradient(
                  colors: [
                    .white.opacity(0.55), orbColor(i).opacity(0.12), orbColor(i).opacity(0.65),
                  ],
                  center: .topLeading, startRadius: 0, endRadius: diameter * 0.60)
              )
              .overlay(Circle().stroke(orbColor(i).opacity(0.85), lineWidth: max(0.6, h * 0.003)))
              .frame(width: diameter, height: diameter)
              .position(
                x: w * (0.11 + Double(i) * 0.158), y: h * (0.49 + 0.26 * sin(Double(i) * 2.39996)))
          }
        case .cosmos:
          Ellipse()
            .fill(
              LinearGradient(
                colors: [.blue, .purple, .pink], startPoint: .leading, endPoint: .trailing)
            )
            .frame(width: w * 1.15, height: h * 0.65)
            .rotationEffect(.degrees(-14))
            .blur(radius: max(5, h * 0.13))
            .opacity(0.65)
          ForEach(0..<34, id: \.self) { i in
            Circle().fill(Color.white.opacity(0.25 + Double(i % 4) * 0.18))
              .frame(width: max(1, h * 0.004), height: max(1, h * 0.004))
              .position(
                x: w * fract(Double(i) * 0.618034 + 0.12), y: h * fract(Double(i) * 0.414214 + 0.26)
              )
          }
        }
      }
      .frame(width: w, height: h)
      .clipped()
    }
  }

  private func fract(_ value: Double) -> Double { value - floor(value) }
  private func ribbonColors(_ i: Int) -> [Color] {
    switch i {
    case 0: return [Color(red: 0.01, green: 0.18, blue: 0.17), .mint, .cyan, .blue]
    case 1: return [.blue, .cyan, .indigo, .purple]
    default: return [.indigo, .purple, .pink.opacity(0.6)]
    }
  }
  private func orbColor(_ i: Int) -> Color {
    [.cyan, .blue, .pink, .mint, .purple, .blue][i % 6]
  }
}
