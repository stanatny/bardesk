import SwiftUI

enum QuotaTurnDirection { case forward, backward }

/// 两个表面共享一条转轴。按投影宽度分配可用空间，两面不会盖住彼此的读数。
struct QuotaFold {
    let angle: Double
    let hinge: CGFloat
    let widthScale: CGFloat
    let depth: CGFloat
    let forward: Bool
    var heightScale: CGFloat { 1 - 0.09 * depth }

    init(progress: CGFloat, direction: QuotaTurnDirection) {
        let t = min(1, max(0, progress))
        let radians = t * .pi / 2
        let left = cos(radians)
        let right = sin(radians)
        forward = direction == .forward
        angle = (forward ? 90 : -90) * t
        widthScale = 1 / (left + right)
        hinge = (forward ? left : right) * widthScale
        depth = sin(t * .pi)
    }
}

/// 过渡只保留正在展示的两面。连按时合并中间请求，下一次从当前落定的页面开始转。
@MainActor
private final class QuotaTurnState: ObservableObject {
    struct Turn {
        let from: QuotaSpread
        let to: QuotaSpread
        let direction: QuotaTurnDirection
        let reversed: Bool
    }

    @Published private(set) var turn: Turn?
    @Published private(set) var phase: CGFloat = 0
    private var pending: (spread: QuotaSpread, direction: QuotaTurnDirection)?

    func change(from: QuotaSpread, to: QuotaSpread, direction: QuotaTurnDirection) {
        guard from.sources != to.sources else { return }
        if let turn {
            pending = to.sources == turn.to.sources ? nil : (to, direction)
            return
        }
        turn = Turn(from: from, to: to, direction: direction, reversed: phase == 1)
        // 交替 0→1 与 1→0，连续两次翻页间不必先重置进度。
        withAnimation(.timingCurve(0.37, 0.02, 0.20, 1, duration: 0.80), completionCriteria: .removed) {
            phase = 1 - phase
        } completion: { [weak self] in
            guard let self else { return }
            self.turn = nil
            if let next = self.pending {
                self.pending = nil
                self.change(from: to, to: next.spread, direction: next.direction)
            }
        }
    }
}

struct QuotaPrism: View {
    let spread: QuotaSpread
    let direction: QuotaTurnDirection
    let tile: (QuotaSpread) -> QuotaTile
    @StateObject private var state = QuotaTurnState()

    var body: some View {
        QuotaPrismFrame(spread: spread, turn: state.turn, phase: state.phase, tile: tile)
            .onChange(of: spread) { old, new in
                state.change(from: old, to: new, direction: direction)
            }
    }
}

private struct QuotaPrismFrame: View, Animatable {
    let spread: QuotaSpread
    let turn: QuotaTurnState.Turn?
    var phase: CGFloat
    let tile: (QuotaSpread) -> QuotaTile

    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    var body: some View {
        if let turn {
            let fold = QuotaFold(progress: turn.reversed ? 1 - phase : phase, direction: turn.direction)
            GeometryReader { geo in
                let width = geo.size.width
                let seam = width * fold.hinge
                ZStack(alignment: .topLeading) {
                    face(turn.from, left: fold.forward, angle: -fold.angle, fold: fold, size: geo.size)
                        .accessibilityHidden(true)
                    face(turn.to, left: !fold.forward, angle: (fold.forward ? 90 : -90) - fold.angle,
                         fold: fold, size: geo.size)
                    QuotaGlint(travel: 0.5 - fold.hinge)
                        .frame(width: min(120, width * 0.32), height: geo.size.height * fold.heightScale)
                        .position(x: seam, y: geo.size.height / 2)
                        .opacity(fold.depth)
                }
                .frame(width: width, height: geo.size.height)
                .clipped()
            }
            .allowsHitTesting(false)
            .transformPreference(QuotaLoginTargets.self) { $0.removeAll() }
        } else {
            tile(spread)
        }
    }

    private func face(_ spread: QuotaSpread, left: Bool, angle: Double, fold: QuotaFold, size: CGSize) -> some View {
        let anchor: UnitPoint = left ? .trailing : .leading
        // 接近侧面时只保留折面的反光，避免数字压成亮线。
        let visibility = min(1, max(0, (82 - abs(angle)) / 24))
        return tile(spread)
            .transaction { $0.animation = nil }
            .frame(width: size.width, height: size.height)
            .opacity(visibility * visibility * (3 - 2 * visibility))
            .background(Color(red: 0.012, green: 0.07, blue: 0.14).opacity(0.58 * fold.depth))
            .overlay {
                LinearGradient(colors: [.clear, .cyan.opacity(0.19)], startPoint: left ? .leading : .trailing,
                               endPoint: anchor)
                    .overlay {
                        Rectangle().strokeBorder(
                            LinearGradient(colors: [.clear, .cyan.opacity(0.20), .mint.opacity(0.75)],
                                           startPoint: left ? .leading : .trailing, endPoint: anchor),
                            lineWidth: 1)
                    }
                    .opacity(fold.depth)
            }
            .compositingGroup()
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), anchor: anchor, perspective: 0.32)
            .scaleEffect(x: fold.widthScale, y: fold.heightScale, anchor: anchor)
            .offset(x: size.width * (fold.hinge - (left ? 1 : 0)))
    }
}

/// 亮边和两侧的冷色反光只跟随转轴出现，静止时不保留光效图层。
private struct QuotaGlint: View {
    let travel: CGFloat

    var body: some View {
        ZStack {
            LinearGradient(colors: [.clear, .cyan.opacity(0.10), .mint.opacity(0.45),
                                    .cyan.opacity(0.13), .clear], startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.clear, .cyan, .white, .mint, .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(width: 2)
            GeometryReader { geo in
                RadialGradient(colors: [.white, .cyan.opacity(0.6), .clear], center: .center,
                               startRadius: 0, endRadius: 20)
                    .frame(width: 44, height: 44)
                    .scaleEffect(x: 2.4, y: 0.30)
                    .position(x: geo.size.width / 2, y: geo.size.height * (0.5 + travel * 0.80))
            }
        }
        .mask(LinearGradient(colors: [.clear, .white, .white, .white, .clear], startPoint: .top, endPoint: .bottom))
        .blendMode(.plusLighter)
        .accessibilityHidden(true)
    }
}
