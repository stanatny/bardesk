import SwiftUI

/// 静态大图按预览尺寸单独解码，不占用桌面位图或小缩略图缓存。
private struct StillRequest: Equatable, Sendable {
    let theme: BackgroundTheme
    let regular: Bool
    let source: CustomImageSource?
}

@MainActor
private final class PreviewStatus: ObservableObject {
    @Published var unavailable = false
    @Published var still: (request: StillRequest, image: CGImage?)?

    func load(_ request: StillRequest?) async {
        guard let request, request.theme != .solid else {
            still = nil
            return
        }
        let image = await Task.detached(priority: .userInitiated) {
            let url = request.source?.resolveURL()
            let accessing = url?.startAccessingSecurityScopedResource() == true
            defer { if accessing { url?.stopAccessingSecurityScopedResource() } }
            return BackdropImageStore.preview(theme: request.theme, regular: request.regular, fileURL: url)
        }.value
        if !Task.isCancelled { still = (request, image) }
    }
}

/// 始终只有一个预览渲染器。切换场景沿用同一实例，播放控制和故障仅限本窗口。
struct ScenePreviewBar: View {
    @Binding var gallery: WallpaperGallery
    let item: WallpaperItem
    let profile: DisplayProfile
    let regular: Bool
    let apply: () -> Void

    @StateObject private var status = PreviewStatus()
    @ObservedObject private var environment = MotionEnvironment.shared
    @Environment(\.l10n) private var table

    private var frozen: Bool {
        gallery.kind == .dynamic && (environment.lowPower || environment.reduceMotion || status.unavailable)
    }

    private var applied: Bool {
        profile.wallpaperKind == gallery.kind && !profile.usesVideoWallpaper
            && profile.activeWallpaperID == item.id && gallery.pendingImage == nil
    }

    private var request: StillRequest? {
        guard case .still(let theme) = item else { return nil }
        return StillRequest(theme: theme, regular: regular,
                            source: theme == .customImage ? (gallery.pendingImage ?? profile.customImage) : nil)
    }

    private var canApply: Bool {
        guard let request, request.theme != .solid else { return true }
        return status.still?.request == request && status.still?.image != nil
    }

    var body: some View {
        Color.black
            .aspectRatio(gallery.kind == .still && regular ? 16.0 / 9.0 : 4, contentMode: .fit)
            .overlay {
                switch item {
                case .dynamic(let scene):
                    WallpaperPreviewSurface(
                        scene: scene, speed: profile.motionSpeed, regular: regular,
                        dimming: profile.backgroundDimming, paused: gallery.previewPaused || frozen,
                        unavailable: $status.unavailable
                    )
                    .allowsHitTesting(false)
                case .still(let theme):
                    ZStack {
                        BackdropView.solidBackground
                        if theme != .solid {
                            if let loaded = status.still, loaded.request == request {
                                if let image = loaded.image {
                                    Image(decorative: image, scale: 2).resizable().scaledToFill()
                                } else {
                                    Label(table.t(.previewImageFailed), systemImage: "photo.badge.exclamationmark")
                                        .foregroundStyle(.white)
                                }
                            } else {
                                ProgressView().controlSize(.small)
                            }
                        }
                        if canApply {
                            BackdropView.dimOverlay(regular: regular, dimming: profile.backgroundDimming)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .task(id: request) { await status.load(request) }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 65)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) { controls }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var controls: some View {
        let matches = gallery.results
        return HStack(spacing: 9) {
            if matches.count > 1 {
                transport("backward.end.fill", .previewPrevious) { gallery.step(by: -1) }
            }
            if gallery.kind == .dynamic && !frozen {
                transport(gallery.previewPaused ? "play.fill" : "pause.fill",
                          gallery.previewPaused ? .previewPlay : .previewPause) {
                    gallery.previewPaused.toggle()
                }
            }
            if matches.count > 1 {
                transport("forward.end.fill", .previewNext) { gallery.step(by: 1) }
            }
            Text(request?.source?.fileName ?? item.title(table))
                .truncationMode(.middle)
                .font(.system(size: 14, weight: .semibold))
                .padding(.leading, 3)
                .accessibilityLabel(table.t(.previewLabel) + " " + item.title(table))
            if let index = matches.firstIndex(of: item) {
                Text("\(index + 1) / \(matches.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white.opacity(0.85))
            }
            Spacer(minLength: 0)
            if frozen {
                Text(table.t(.previewUnavailable)).font(.caption)
            }
            if gallery.draft == nil {
                if applied && !profile.isAutoSwitching(gallery.kind) {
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
                    .disabled(!canApply)
                    .opacity(canApply ? 1 : 0.5)
                }
            } else {
                let checked = gallery.draft?.contains(item.id) == true
                Button { gallery.toggle(item.id) } label: {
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
