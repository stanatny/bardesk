import AppKit
import MetalKit
import QuartzCore
import SwiftUI

/// 着色器动态背景：Metal 以 24fps 渲染程序化光效（流动光幕、星云与星点），叠加在主题底图之上。
/// 着色器源码内嵌并在运行时编译，这样只装 Command Line Tools 也能构建出完整功能；
/// 本机没有 Metal 设备或编译失败时回调上层，由上层降到轻量动态。
struct ShaderBackdropView: NSViewRepresentable {
    let palette: MotionPalette
    let speed: Double
    /// 主题种子（0...1），决定光幕与星云的形态
    let seed: Double
    let paused: Bool
    let onUnavailable: (String) -> Void

    func makeNSView(context: Context) -> ShaderMetalView {
        let view = ShaderMetalView()
        view.onUnavailable = onUnavailable
        view.update(palette: palette, speed: speed, seed: seed)
        view.setPaused(paused)
        return view
    }

    func updateNSView(_ view: ShaderMetalView, context: Context) {
        view.update(palette: palette, speed: speed, seed: seed)
        view.setPaused(paused)
    }
}

final class ShaderMetalView: MTKView {
    /// 与着色器里的 Uniforms 逐字段对应：四段 float4，两侧布局一致
    private struct Uniforms {
        var a: SIMD4<Float>    // x, y = 渲染尺寸（像素）; z = 时间; w = 主题种子
        var b: SIMD4<Float>    // rgb = 光幕色; a = 流速
        var c: SIMD4<Float>    // rgb = 星云色
        var d: SIMD4<Float>    // rgb = 星点色
    }

    private var commandQueue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var palette = MotionPalette(band: .teal, counter: .violet, glow: .cyan)
    private var speed: Float = 1
    private var seed: Float = 0
    /// 调用方要求的暂停状态；与 MTKView 自带的 isPaused（是否真的在跑渲染循环）分开保存
    private var wantsPause = false
    private var failed = false
    /// 已播放的动画时间（随流速累积，暂停时停住）
    private var clock: Float = 0
    private var lastFrame: CFTimeInterval = 0
    var onUnavailable: ((String) -> Void)?

    init() {
        let device = MTLCreateSystemDefaultDevice()
        super.init(frame: .zero, device: device)
        // MTKView 的 isOpaque 只读；透明度要设到它自带的 CAMetalLayer 上，光效才能叠在主题图上
        (layer as? CAMetalLayer)?.isOpaque = false
        framebufferOnly = true
        enableSetNeedsDisplay = false
        // 清屏色的 alpha 必须是 0：MTKView 默认清成不透明，叠加层会整块盖住主题图
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        autoResizeDrawable = false
        preferredFramesPerSecond = 24
        delegate = self
        wantsPause = false
        isPaused = true
        guard let device else {
            fail("no Metal device")
            return
        }
        commandQueue = device.makeCommandQueue()
        // 运行时编译着色器：耗时操作放到后台，完成后回主线程装配管线
        device.makeLibrary(source: Self.shaderSource, options: nil) { [weak self] library, error in
            DispatchQueue.main.async { [weak self] in
                self?.finishSetup(device: device, library: library, error: error)
            }
        }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// 背景层不参与鼠标命中，点击照常落到下方内容
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func fail(_ reason: String) {
        guard !failed else { return }
        failed = true
        isPaused = true
        onUnavailable?(reason)
    }

    private func finishSetup(device: MTLDevice, library: MTLLibrary?, error: Error?) {
        guard !failed else { return }
        guard let library else {
            fail("shader compile failed: \(error.map { "\($0)" } ?? "unknown")")
            return
        }
        guard let vertex = library.makeFunction(name: "bardesk_vertex"),
              let fragment = library.makeFunction(name: "bardesk_fragment") else {
            fail("shader entry points missing")
            return
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        // 输出预乘 alpha 的光色，与下方主题图做 source-over 混合；
        // alpha 通道直接取片元输出，不与清屏值累加（否则恒为 1）
        descriptor.colorAttachments[0].isBlendingEnabled = true
        descriptor.colorAttachments[0].sourceRGBBlendFactor = .one
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
        descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = .zero
        do {
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
            applyPausedState()
            Log.info("shader backdrop ready device=\(device.name) fps=24")
        } catch {
            fail("pipeline creation failed: \(error)")
        }
    }

    func update(palette: MotionPalette, speed: Double, seed: Double) {
        let clamped = Float(min(3.0, max(0.25, speed.isFinite ? speed : 1)))
        let nextSeed = Float(min(1, max(0, seed.isFinite ? seed : 0)))
        guard palette != self.palette || clamped != self.speed || nextSeed != self.seed else { return }
        self.palette = palette
        self.speed = clamped
        self.seed = nextSeed
    }

    func setPaused(_ value: Bool) {
        guard value != wantsPause else { return }
        wantsPause = value
        applyPausedState()
    }

    /// 管线就绪后才按暂停状态开合渲染循环
    private func applyPausedState() {
        let shouldPause = wantsPause || pipeline == nil || failed
        if isPaused != shouldPause {
            isPaused = shouldPause
            lastFrame = 0
        }
    }

    /// 被移出视图树后不再有人调用 setPaused：这里停掉渲染循环，避免后台每秒 24 次空提交
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            isPaused = true
        } else {
            applyPausedState()
        }
    }

    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? 2
        let backing = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        guard backing.width > 1, backing.height > 1 else { return }
        // 半分辨率渲染：光效本身是低频内容，放大后看不出差别，像素着色量降到 1/4
        let factor = min(0.5, 1280 / backing.width)
        drawableSize = CGSize(width: (backing.width * factor).rounded(), height: (backing.height * factor).rounded())
    }

    // MARK: - 渲染

    private func uniforms(size: CGSize) -> Uniforms {
        func pack(_ rgb: MotionPalette.RGB, _ extra: Float) -> SIMD4<Float> {
            SIMD4<Float>(Float(rgb.r), Float(rgb.g), Float(rgb.b), extra)
        }
        return Uniforms(
            a: SIMD4<Float>(Float(size.width), Float(size.height), clock, seed),
            b: pack(palette.band, speed),
            c: pack(palette.glow, 0),
            d: pack(palette.counter, 0)
        )
    }

    // MARK: - 着色器源码

    /// 程序化光效：三列缓慢漂移的光幕、大尺度星云与稀疏闪烁的星点；亮部集中在画面右侧，与主题图构图一致
    static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4 a;   // x, y = 渲染尺寸（像素）; z = 时间; w = 主题种子
        float4 b;   // rgb = 光幕色; a = 流速
        float4 c;   // rgb = 星云色
        float4 d;   // rgb = 星点色
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    // 覆盖全屏的单个三角形
    vertex VertexOut bardesk_vertex(uint vid [[vertex_id]]) {
        float2 p = float2((vid << 1) & 2, vid & 2);
        VertexOut out;
        out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
        out.uv = p;
        return out;
    }

    float bardesk_hash21(float2 p) {
        float3 p3 = fract(float3(p.xyx) * 0.1031);
        p3 += dot(p3, p3.yzx + 33.33);
        return fract((p3.x + p3.y) * p3.z);
    }

    float bardesk_noise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        return mix(mix(bardesk_hash21(i), bardesk_hash21(i + float2(1.0, 0.0)), u.x),
                   mix(bardesk_hash21(i + float2(0.0, 1.0)), bardesk_hash21(i + float2(1.0, 1.0)), u.x), u.y);
    }

    float bardesk_fbm(float2 p) {
        float value = 0.0;
        float amplitude = 0.5;
        for (int i = 0; i < 4; i++) {
            value += amplitude * bardesk_noise(p);
            p = p * 2.03 + 17.17;
            amplitude *= 0.5;
        }
        return value;
    }

    fragment float4 bardesk_fragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv;
        float aspect = u.a.x / max(u.a.y, 1.0);
        float t = u.a.z * 0.05 + u.a.w * 37.0;
        float2 p = float2(uv.x * aspect, uv.y);

        // 流动光幕：三列噪声决定光柱的位置与亮度，向右缓慢漂移
        float curtain = 0.0;
        for (int k = 0; k < 3; k++) {
            float fk = float(k);
            float n = bardesk_fbm(float2(p.x * 0.85 + fk * 7.3 + t * (0.55 + 0.2 * fk), fk * 3.1 - t * 0.3));
            curtain += smoothstep(0.58, 0.92, n) * (0.5 - 0.1 * fk);
        }
        // 光幕自下而上渐隐
        curtain *= 1.0 - smoothstep(0.1, 1.0, uv.y) * 0.85;

        // 大尺度星云
        float cloud = bardesk_fbm(p * 1.3 + float2(t * 0.35, -t * 0.12) + 5.0);
        float nebula = pow(cloud, 2.4);

        // 稀疏星点：每格一颗，各自以不同相位闪烁
        float2 grid = p * 70.0;
        float2 cell = floor(grid);
        float sparkle = step(0.985, bardesk_hash21(cell)) * smoothstep(0.30, 0.05, length(fract(grid) - 0.5));
        float twinkle = 0.5 + 0.5 * sin(u.a.z * 1.7 + bardesk_hash21(cell + 19.0) * 6.2831);

        // 与主题图构图一致：左侧安静，亮部集中在右侧
        float bias = 0.22 + 0.78 * smoothstep(0.05, 1.0, uv.x);

        float3 rgb = (u.b.rgb * curtain * 0.40 + u.c.rgb * nebula * 0.11 + u.d.rgb * sparkle * twinkle * 0.32) * bias;
        float alpha = clamp(max(max(rgb.r, rgb.g), rgb.b), 0.0, 1.0);
        return float4(rgb, alpha);
    }
    """
}

extension ShaderMetalView: MTKViewDelegate {
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pipeline, let drawable = currentDrawable, let pass = currentRenderPassDescriptor,
              let commandQueue, let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            return
        }
        let now = CACurrentMediaTime()
        // 取到 drawable 之后再读时钟；帧间隔钳到 0.25 秒，避免从睡眠恢复时画面猛跳
        let delta = lastFrame > 0 ? min(0.25, now - lastFrame) : 0
        lastFrame = now
        clock += Float(delta) * speed

        var uniforms = uniforms(size: drawableSize)
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}
