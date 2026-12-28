import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AwayBackgroundDraft: ObservableObject {
    @Published var profile: DisplayProfile
    @Published var all: Bool
    @Published var gallery: WallpaperGallery
    @Published var importing = false
    @Published var importFailed = false
    @Published var playing = false
    @Published var previewUnavailable = false

    init(_ profile: DisplayProfile, all: Bool) {
        self.profile = profile
        self.all = all
        gallery = WallpaperGallery(kind: profile.wallpaperKind, current: profile.activeWallpaperID)
    }

    func browse(_ kind: WallpaperKind) {
        playing = false
        if kind == .still {
            profile.selectStillWallpaper(BackgroundTheme(rawValue: profile.background) ?? .blueHour)
        } else {
            profile.selectDynamicWallpaper(profile.dynamicWallpaper)
        }
        gallery = WallpaperGallery(kind: kind, current: profile.activeWallpaperID)
    }

    func choose(_ item: WallpaperItem) {
        guard gallery.items.contains(item) else { return }
        gallery.focus(item)
        gallery.applyPreview(to: &profile)
    }

    func importMedia(_ result: Result<[URL], Error>) {
        guard case .success(let files) = result, let file = files.first else { return }
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        guard let type = try? file.resourceValues(forKeys: [.contentTypeKey]).contentType,
              let reference = LocalFileReference.make(url: file) else { importFailed = true; return }
        if type.conforms(to: .movie) {
            browse(.dynamic)
            profile.backgroundMotion = .video
            profile.videoSource = reference
        } else if type.conforms(to: .image) {
            browse(.still)
            gallery.previewImage(reference)
            gallery.applyPreview(to: &profile)
        } else {
            importFailed = true
        }
    }

    /// 显示预览时只换背景，保留各屏原本的组件和时钟选项。
    func preview(_ current: AwayConfiguration, selected: Bool) -> AwayConfiguration {
        guard all || selected else { return current }
        var result = current
        AwayWallpaper(profile).apply(to: &result.profile)
        return result
    }
}

struct AwayBackgroundSheet: View {
    @StateObject private var draft: AwayBackgroundDraft
    @ObservedObject private var motion = MotionEnvironment.shared
    @Environment(\.l10n) private var table
    @Environment(\.dismiss) private var dismiss
    private let number: Int
    private let displays: [DashboardDisplay]
    private let size: CGSize
    private let save: (DisplayProfile, Bool) -> Void

    init(configuration: AwayConfiguration, number: Int, size: CGSize, displays: [DashboardDisplay],
         save: @escaping (DisplayProfile, Bool) -> Void) {
        self.number = number
        self.displays = displays
        self.size = size
        self.save = save
        _draft = StateObject(wrappedValue: AwayBackgroundDraft(configuration.profile, all: displays.allSatisfy {
            AwayWallpaper(AwayStore.shared.configuration(for: $0.identity).profile) == AwayWallpaper(configuration.profile)
        }))
    }

    private var zh: Bool { table.lang == .zhHans }
    private var profile: DisplayProfile { draft.profile }
    private var regular: Bool { profile.resolveLayout(for: size) == .regular }
    private var selected: DisplaySelectionIdentity? {
        displays.indices.contains(number - 1) ? displays[number - 1].identity : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(zh ? "离席背景" : "Away background").font(.title2.bold())
                        Spacer()
                        Picker(zh ? "应用范围" : "Apply to", selection: $draft.all) {
                            Text(zh ? "所有屏幕" : "All displays").tag(true)
                            Text(zh ? "仅显示器 \(number)" : "Only display \(number)").tag(false)
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()
                    }
                    preview
                    HStack {
                        Picker(table.t(.backgroundType), selection: Binding(get: { draft.gallery.kind }, set: draft.browse)) {
                            Text(WallpaperKind.still.title(table)).tag(WallpaperKind.still)
                            Text(WallpaperKind.dynamic.title(table)).tag(WallpaperKind.dynamic)
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()
                        Spacer()
                        Text(zh ? "与日常模式共用图库" : "Same library as Daily").font(.callout).foregroundStyle(.secondary)
                        Button(zh ? "选取图片或视频…" : "Choose Image or Video…") { draft.importing = true }
                    }
                    gallery
                    options
                }
                .padding(22)
            }
            Divider()
            HStack {
                Spacer()
                Button(table.t(.galleryCancel)) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(applyTitle) {
                    save(profile, draft.all)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected == nil)
            }
            .padding(.horizontal, 22).padding(.vertical, 14)
        }
        .frame(width: 656, height: min(726, max(360, (NSScreen.main?.visibleFrame.height ?? 840) - 112)))
        .fileImporter(isPresented: $draft.importing, allowedContentTypes: [.image, .movie],
                      allowsMultipleSelection: false, onCompletion: draft.importMedia)
        .alert(zh ? "无法读取所选图片或视频" : "Could not open the selected image or video",
               isPresented: $draft.importFailed) {}
    }

    private var applyTitle: String {
        if draft.all { return zh ? "应用到所有屏幕" : "Apply to All Displays" }
        return zh ? "仅应用到显示器 \(number)" : "Apply to Display \(number)"
    }

    private var preview: some View {
        ZStack {
            if draft.playing {
                let paused = motion.suspended || motion.reduceMotion || motion.lowPower
                Color.black
                    .aspectRatio(max(1, size.width) / max(1, size.height), contentMode: .fit)
                    .overlay {
                        if profile.usesVideoWallpaper {
                            VideoBackdropView(source: profile.videoSource, paused: paused)
                            BackdropView.dimOverlay(regular: regular, dimming: profile.backgroundDimming)
                        } else {
                            WallpaperPreviewSurface(scene: profile.dynamicWallpaper, speed: profile.motionSpeed,
                                                    regular: regular, dimming: profile.backgroundDimming,
                                                    paused: paused, unavailable: $draft.previewUnavailable)
                        }
                    }
                    .clipped()
            } else {
                AwayDisplayMap(displays: displays, selection: draft.all ? nil : selected, configuration: { id in
                    draft.preview(AwayStore.shared.configuration(for: id), selected: id == selected)
                }, select: nil)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 210)
        .padding(8)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
    }

    @ViewBuilder private var gallery: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
            ForEach(draft.gallery.visible) { item in
                let checked = !profile.usesVideoWallpaper && item.id == profile.activeWallpaperID
                Button { draft.choose(item) } label: {
                    WallpaperTile(item: item, selected: checked, editing: false,
                                  regular: WallpaperFraming.useTallSource(size), previewed: checked)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title(table))
                .accessibilityAddTraits(checked ? .isSelected : [])
            }
        }
        HStack {
            Text(title).lineLimit(1).truncationMode(.middle)
            Spacer()
            if draft.gallery.kind == .dynamic {
                if draft.previewUnavailable || motion.reduceMotion || motion.lowPower {
                    Text(table.t(.previewUnavailable)).foregroundStyle(.secondary)
                }
                Button {
                    draft.playing.toggle()
                } label: {
                    if draft.playing {
                        Label(zh ? "屏幕排列" : "Display arrangement", systemImage: "display.2")
                    } else {
                        Label(zh ? "动态预览" : "Preview Motion", systemImage: "play.fill")
                    }
                }
            }
            if draft.gallery.pages > 1 {
                Button { draft.gallery.selectPage(draft.gallery.page - 1) } label: { Image(systemName: "chevron.left") }
                    .disabled(draft.gallery.page == 0)
                    .accessibilityLabel(table.t(.galleryPrevious))
                Text("\(draft.gallery.page + 1) / \(draft.gallery.pages)").monospacedDigit()
                Button { draft.gallery.selectPage(draft.gallery.page + 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(draft.gallery.page + 1 >= draft.gallery.pages)
                    .accessibilityLabel(table.t(.galleryNext))
            }
        }
        .controlSize(.small)
    }

    private var title: String {
        if profile.usesVideoWallpaper { return profile.videoSource?.fileName ?? table.t(.customVideoTitle) }
        if profile.wallpaperKind == .dynamic { return profile.dynamicWallpaper.title(table) }
        let theme = BackgroundTheme(rawValue: profile.background) ?? .solid
        if theme == .customImage, let name = profile.customImage?.fileName { return name }
        return theme.title(table)
    }

    @ViewBuilder private var options: some View {
        HStack {
            Text(zh ? "背景暗化" : "Dimming")
            Image(systemName: "sun.max").foregroundStyle(.secondary)
            Slider(value: $draft.profile.backgroundDimming, in: 0.5...1.6, step: 0.02)
                .accessibilityLabel(table.t(.dimmingLabel))
            Image(systemName: "moon.fill").foregroundStyle(.secondary)
            let opacity = BackdropView.dimCenterOpacity(regular: regular, dimming: profile.backgroundDimming)
            Text("\(Int((opacity * 100).rounded()))%").monospacedDigit()
        }
        Text(scopeHint).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
    }

    private var scopeHint: String {
        if draft.all {
            return zh ? "统一更换离席背景，覆盖单屏背景。保留各屏的时钟、组件和日常壁纸。"
                : "Replaces individual Away backgrounds. Clocks, widgets and daily wallpapers stay the same."
        }
        return zh ? "仅更换显示器 \(number) 的离席背景，其他屏幕和日常壁纸保持不变。"
            : "Changes only the Away background on display \(number). Other displays and daily wallpapers stay the same."
    }
}
