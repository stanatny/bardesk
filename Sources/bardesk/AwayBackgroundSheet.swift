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
    @Published var secondsText: String

    var rotating: Bool { profile.isAutoSwitching(gallery.kind) }
    var editing: Bool { gallery.draft != nil }
    var canFinishSelection: Bool { (gallery.draft?.count ?? 0) >= 2 }

    init(_ profile: DisplayProfile, all: Bool) {
        self.profile = profile
        self.all = all
        gallery = WallpaperGallery(kind: profile.wallpaperKind, current: profile.activeWallpaperID)
        secondsText = String(Int(profile.activeSlideshow.customSeconds))
    }

    /// 切换类型只恢复对应图库的选择，不能调用「固定单张」清掉它原有的轮播间隔。
    func browse(_ kind: WallpaperKind) {
        guard !editing else { return }
        commitSeconds()
        playing = false
        profile.wallpaperKind = kind
        profile.alignWallpaperToRotation()
        gallery = WallpaperGallery(kind: kind, current: profile.activeWallpaperID)
        secondsText = String(Int(profile.activeSlideshow.customSeconds))
    }

    func choose(_ item: WallpaperItem) {
        guard gallery.items.contains(item) else { return }
        gallery.focus(item)
        if editing {
            gallery.toggle(item.id)
        } else {
            commitSeconds()
            gallery.applyPreview(to: &profile)
        }
    }

    func setRotation(_ enabled: Bool) {
        guard !editing, enabled != rotating else { return }
        commitSeconds()
        profile.toggleAutoSwitch(gallery.kind)
        gallery.reveal(profile.activeWallpaperID)
    }

    func setInterval(_ interval: SlideshowInterval) {
        commitSeconds()
        profile.activeSlideshow.interval = interval
    }

    /// 在切换分类、关闭轮播或确认前提交，防止未失焦的输入框写到另一个分类。
    func commitSeconds() {
        guard profile.activeSlideshow.interval == .custom else { return }
        let seconds = Double(secondsText.trimmingCharacters(in: .whitespacesAndNewlines))
        let value = DisplayProfile.clamp(seconds, fallback: profile.activeSlideshow.customSeconds,
                                         to: SlideshowConfig.customSecondsRange).rounded()
        profile.activeSlideshow.customSeconds = value
        secondsText = String(Int(value))
    }

    func beginSelection() {
        guard rotating, !editing else { return }
        commitSeconds()
        gallery.edit(selection: profile.activeSlideshow.themes)
    }

    func finishSelection(save: Bool) {
        if save {
            guard canFinishSelection, let ids = gallery.savedSelection else { return }
            profile.saveRotation(ids, for: gallery.kind)
        }
        gallery.draft = nil
        gallery.reveal(profile.activeWallpaperID)
    }

    /// 导入本地媒体属于固定选择，仅暂停对应类别的轮播。
    func useLocalFile(_ reference: LocalFileReference, video: Bool) {
        guard !editing else { return }
        browse(video ? .dynamic : .still)
        if video {
            profile.backgroundMotion = .video
            profile.videoSource = reference
            profile.dynamicSlideshow.interval = .off
        } else {
            gallery.previewImage(reference)
            gallery.applyPreview(to: &profile)
        }
    }

    func importMedia(_ result: Result<[URL], Error>) {
        guard case .success(let files) = result, let file = files.first else { return }
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        guard let type = try? file.resourceValues(forKeys: [.contentTypeKey]).contentType,
              let reference = LocalFileReference.make(url: file) else { importFailed = true; return }
        if type.conforms(to: .movie) {
            useLocalFile(reference, video: true)
        } else if type.conforms(to: .image) {
            useLocalFile(reference, video: false)
        } else {
            importFailed = true
        }
    }

    var previewProfile: DisplayProfile {
        var result = profile
        if editing, let preview = gallery.preview { result.activeWallpaperID = preview.id }
        return result
    }

    /// 显示预览时只换背景，保留各屏原本的组件和时钟选项。
    func preview(_ current: AwayConfiguration, selected: Bool) -> AwayConfiguration {
        guard all || selected else { return current }
        var result = current
        AwayWallpaper(previewProfile).apply(to: &result.profile)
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
        _draft = StateObject(wrappedValue: {
            let value = AwayBackgroundDraft(configuration.profile, all: !AwayStore.shared.hasWallpaperOverrides)
            if AwayFixture.displays != nil, ProcessInfo.processInfo.environment["BARDESK_AWAY_EDIT_ROTATION"] == "1" {
                value.beginSelection()
            }
            return value
        }())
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
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(zh ? "离席背景" : "Away background").font(.title2.bold())
                        Spacer()
                        Picker(zh ? "应用范围" : "Apply to", selection: $draft.all) {
                            Text(zh ? "所有屏幕" : "All displays").tag(true)
                            Text(zh ? "仅显示器 \(number)" : "Only display \(number)").tag(false)
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()
                            .disabled(draft.editing)
                    }
                    preview
                    HStack {
                        Picker(table.t(.backgroundType), selection: Binding(get: { draft.gallery.kind }, set: draft.browse)) {
                            Text(WallpaperKind.still.title(table)).tag(WallpaperKind.still)
                            Text(WallpaperKind.dynamic.title(table)).tag(WallpaperKind.dynamic)
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()
                        Toggle(table.t(.menuAutoSwitch), isOn: Binding(get: { draft.rotating }, set: draft.setRotation))
                            .toggleStyle(.switch).controlSize(.small).padding(.leading, 6)
                        Spacer()
                        Button(zh ? "选取图片或视频…" : "Choose Image or Video…") { draft.importing = true }
                    }
                    .disabled(draft.editing)
                    if draft.rotating { rotationControls.disabled(draft.editing) }
                    gallery
                    options.disabled(draft.editing)
                }
                .padding(22)
            }
            Divider()
            HStack {
                if draft.editing {
                    if draft.canFinishSelection {
                        Label(table.t(.slideshowThemes), systemImage: "checkmark.circle")
                    } else {
                        Label(zh ? "请至少选择两张壁纸" : "Choose at least two wallpapers", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Button(table.t(.galleryCancel)) { draft.finishSelection(save: false) }.keyboardShortcut(.cancelAction)
                    Button(table.t(.reorderDone)) { draft.finishSelection(save: true) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!draft.canFinishSelection)
                } else {
                    Spacer()
                    Button(table.t(.galleryCancel)) { dismiss() }.keyboardShortcut(.cancelAction)
                    Button(applyTitle) {
                        draft.commitSeconds()
                        save(draft.profile, draft.all)
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selected == nil)
                }
            }
            .padding(.horizontal, 22).padding(.vertical, 14)
        }
        .frame(width: 656, height: min(748, max(360, (NSScreen.main?.visibleFrame.height ?? 840) - 112)))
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
                            WallpaperPreviewSurface(scene: draft.previewProfile.dynamicWallpaper, speed: profile.motionSpeed,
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
        .frame(height: draft.rotating ? 166 : 210)
        .padding(8)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
    }

    private var rotationControls: some View {
        HStack(spacing: 8) {
            Picker(table.t(.slideshowSection), selection: Binding(
                get: { profile.activeSlideshow.interval }, set: draft.setInterval
            )) {
                ForEach(SlideshowInterval.allCases.filter { $0 != .off }) { Text($0.title(table)).tag($0) }
            }
            .labelsHidden()
            .frame(width: zh ? 128 : 156)
            if profile.activeSlideshow.interval == .custom {
                TextField("10–86400", text: $draft.secondsText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 84)
                    .accessibilityLabel(table.t(.slideshowCustomSeconds))
                    .onSubmit(draft.commitSeconds)
                    .help("10–86400 s")
                Text(zh ? "秒" : "s")
            }
            Spacer(minLength: 0)
            Picker(table.t(.slideshowOrder), selection: $draft.profile.activeSlideshow.order) {
                ForEach(SlideshowOrder.allCases) { order in
                    Text(table.t(order == .sequential ? .slideshowSequential : .slideshowShuffle)).tag(order)
                }
            }
            .pickerStyle(.segmented).fixedSize()
        }
    }

    @ViewBuilder private var gallery: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
            ForEach(draft.gallery.visible) { item in
                let previewed = !profile.usesVideoWallpaper && item.id == draft.previewProfile.activeWallpaperID
                let checked = draft.gallery.draft?.contains(item.id) ?? previewed
                Button { draft.choose(item) } label: {
                    WallpaperTile(item: item, selected: checked, editing: draft.editing,
                                  regular: WallpaperFraming.useTallSource(size), previewed: previewed)
                }
                .buttonStyle(.plain)
                .help(draft.editing ? table.t(checked ? .previewRemove : .previewAdd)
                      : draft.rotating ? table.t(.previewPin) : item.title(table))
                .accessibilityLabel(item.title(table))
                .accessibilityAddTraits(checked ? .isSelected : [])
            }
        }
        HStack {
            if let selection = draft.gallery.draft {
                Text(table.f(.galleryCount, selection.count, draft.gallery.items.count)).monospacedDigit()
                Button(table.t(.gallerySelectAll)) { draft.gallery.edit(selection: []) }
                Button(table.t(.galleryClear)) { draft.gallery.draft = [] }
            } else if draft.rotating {
                let config = profile.activeSlideshow
                let count = BackgroundPolicy.wallpaperIDs(kind: draft.gallery.kind, selected: config.themes).count
                Button(action: draft.beginSelection) {
                    Label(table.t(.galleryRotation), systemImage: "rectangle.stack")
                }
                Text(table.f(config.themes.isEmpty ? .galleryRotationAll : .galleryRotationCount, count))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text(title).lineLimit(1).truncationMode(.middle)
                Text(zh ? "· 与日常模式共用图库" : "· Same library as Daily").font(.callout).foregroundStyle(.secondary)
            }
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
        if draft.rotating && draft.gallery.kind == .still {
            HStack {
                Text(table.t(.slideshowTransitionDuration))
                Slider(value: $draft.profile.slideshow.transitionSeconds, in: SlideshowConfig.transitionSecondsRange, step: 0.1)
                    .accessibilityLabel(table.t(.slideshowTransitionDuration))
                    .help(table.t(.slideshowTransitionHint))
                Text(table.f(.slideshowTransitionSecondsFormat, profile.slideshow.transitionSeconds)).monospacedDigit()
                    .frame(width: 56, alignment: .trailing)
            }
        }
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
        if draft.rotating {
            if draft.all {
                return zh ? "所有屏幕同步切换同一张壁纸，覆盖单屏离席背景。日常壁纸不变。"
                    : "All displays rotate in sync, replacing individual Away backgrounds. Daily wallpapers stay the same."
            }
            return zh ? "仅显示器 \(number) 的离席背景自动切换。静态和动态壁纸分别记住轮播设置。"
                : "Only display \(number) rotates in Away Mode. Still and dynamic rotations are saved separately."
        }
        if draft.all {
            return zh ? "统一更换离席背景，覆盖单屏背景。保留各屏的时钟、组件和日常壁纸。"
                : "Replaces individual Away backgrounds. Clocks, widgets and daily wallpapers stay the same."
        }
        return zh ? "仅更换显示器 \(number) 的离席背景，其他屏幕和日常壁纸保持不变。"
            : "Changes only the Away background on display \(number). Other displays and daily wallpapers stay the same."
    }
}
