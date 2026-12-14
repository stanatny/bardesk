import SwiftUI

@MainActor
private final class PreviewStatus: ObservableObject {
    @Published var unavailable = false
}

/// 始终只有一个预览渲染器。切换场景沿用同一实例，播放控制和故障仅限本窗口。
struct ScenePreviewBar: View {
    @Binding var gallery: WallpaperGallery
    let scene: DynamicWallpaper
    let profile: DisplayProfile
    let regular: Bool
    let apply: () -> Void

    @StateObject private var status = PreviewStatus()
    @ObservedObject private var environment = MotionEnvironment.shared
    @Environment(\.l10n) private var table

    private var frozen: Bool {
        environment.lowPower || environment.reduceMotion || status.unavailable
    }

    private var applied: Bool {
        profile.wallpaperKind == .dynamic && !profile.usesVideoWallpaper && profile.dynamicWallpaper == scene
    }

    var body: some View {
        Color.black
            .aspectRatio(4, contentMode: .fit)
            .overlay {
                WallpaperPreviewSurface(
                    scene: scene, speed: profile.motionSpeed, regular: regular,
                    dimming: profile.backgroundDimming, paused: gallery.previewPaused || frozen,
                    unavailable: $status.unavailable
                )
                .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 65)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) { controls }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var controls: some View {
        let scenes = gallery.previewScenes
        return HStack(spacing: 9) {
            if scenes.count > 1 {
                transport("backward.end.fill", .previewPrevious) { gallery.step(by: -1) }
            }
            if !frozen {
                transport(gallery.previewPaused ? "play.fill" : "pause.fill",
                          gallery.previewPaused ? .previewPlay : .previewPause) {
                    gallery.previewPaused.toggle()
                }
            }
            if scenes.count > 1 {
                transport("forward.end.fill", .previewNext) { gallery.step(by: 1) }
            }
            Text(scene.title(table))
                .font(.system(size: 14, weight: .semibold))
                .padding(.leading, 3)
                .accessibilityLabel(table.t(.previewLabel) + " " + scene.title(table))
            if let index = scenes.firstIndex(of: scene) {
                Text("\(index + 1) / \(scenes.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white.opacity(0.85))
            }
            Spacer(minLength: 0)
            if frozen {
                Text(table.t(.previewUnavailable)).font(.caption)
            }
            if gallery.draft == nil {
                if applied && !profile.isAutoSwitching(.dynamic) {
                    Label(table.t(.previewInUse), systemImage: "checkmark").font(.callout)
                } else {
                    Button(action: apply) {
                        Text(table.t(applied ? .previewPin : .previewApply))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 13)
                            .frame(height: 27)
                            .background(.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                let checked = gallery.draft?.contains(scene.id) == true
                Button { gallery.toggle(scene.id) } label: {
                    Label(table.t(checked ? .previewRemove : .previewAdd), systemImage: checked ? "minus.circle" : "plus.circle")
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(checked ? .isSelected : [])
            }
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(12)
    }

    private func transport(_ icon: String, _ label: L10nKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 27, height: 27)
                .background(.white.opacity(0.19), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(table.t(label))
        .help(table.t(label))
    }
}
