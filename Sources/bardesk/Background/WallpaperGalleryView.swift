import SwiftUI

/// 固定壁纸与轮播共用一套缩略图。每页两行，避免图库增长把画布设置推远。
struct WallpaperGalleryView: View {
    @Binding var gallery: WallpaperGallery
    let profile: DisplayProfile
    let regular: Bool
    let canvasSize: CGSize
    let showCurrent: () -> Void
    let startRotation: () -> Void
    let apply: () -> Void
    let saveRotation: ([String]) -> Void
    let importMedia: () -> Void
    let useVideo: () -> Void

    @Environment(\.l10n) private var table
    private var editing: Bool { gallery.draft != nil }
    private var current: WallpaperItem? {
        guard !profile.usesVideoWallpaper else { return nil }
        if profile.wallpaperKind == .dynamic { return .dynamic(profile.dynamicWallpaper) }
        return BackgroundTheme(rawValue: profile.background).map(WallpaperItem.still)
    }

    var body: some View {
        VStack(spacing: 12) {
            filters
            if let item = gallery.preview {
                ScenePreviewBar(
                    gallery: $gallery, item: item, profile: profile, regular: regular, canvasSize: canvasSize, apply: apply
                )
            }
            if gallery.results.isEmpty {
                VStack(spacing: 10) {
                    Label(table.t(.galleryNoResults), systemImage: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    Button(table.t(.galleryReset)) {
                        gallery.reveal(gallery.kind == .still ? profile.background : profile.dynamicWallpaper.id)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 124)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 5), spacing: 10) {
                    ForEach(gallery.visible) { item in
                        let checked = gallery.draft?.contains(item.id) ?? (current == item)
                        Button {
                            gallery.focus(item)
                            if editing { gallery.toggle(item.id) }
                        } label: {
                            WallpaperTile(
                                item: item, selected: checked, editing: editing, regular: regular,
                                previewed: gallery.preview?.id == item.id
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.title(table))
                        .accessibilityAddTraits(checked ? .isSelected : [])
                        .help(item.title(table))
                    }
                }
            }
            HStack(spacing: 10) {
                if let draft = gallery.draft {
                    Text(table.f(.galleryCount, draft.count, gallery.items.count))
                        .monospacedDigit()
                    Button(table.t(.gallerySelectAll)) { gallery.edit(selection: []) }
                    Button(table.t(.galleryClear)) { gallery.draft = [] }
                } else {
                    currentButton
                }
                Spacer(minLength: 0)
                if gallery.pages > 1 { pagination }
            }
            .controlSize(.small)
            Divider()
            if editing { editingActions } else { fixedActions }
        }
        .padding(.vertical, 4)
    }

    private var filters: some View {
        HStack(spacing: 4) {
            ForEach(GalleryFilter.allCases, id: \.self) { filter in
                let active = gallery.filter == filter
                Button {
                    gallery.filter = filter
                } label: {
                    Text(table.t(filter.label))
                        .font(.system(size: 12, weight: active ? .semibold : .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(active ? Color.accentColor.opacity(0.18) : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            Spacer(minLength: 8)
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("", text: $gallery.search, prompt: Text(table.t(.gallerySearch)))
                    .textFieldStyle(.plain)
                    .labelsHidden()
                    .accessibilityLabel(table.t(.gallerySearch))
                if !gallery.search.isEmpty {
                    Button { gallery.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(table.t(.galleryClearSearch))
                }
            }
            .padding(.horizontal, 8)
            .frame(width: 174, height: 25)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
        }
        .lineLimit(1)
    }

    private var pagination: some View {
        HStack(spacing: 8) {
            Button { gallery.selectPage(gallery.page - 1) } label: { Image(systemName: "chevron.left") }
                .disabled(gallery.page == 0)
                .accessibilityLabel(table.t(.galleryPrevious))
            Text("\(gallery.page + 1) / \(gallery.pages)")
                .monospacedDigit()
            Button { gallery.selectPage(gallery.page + 1) } label: { Image(systemName: "chevron.right") }
                .disabled(gallery.page + 1 >= gallery.pages)
                .accessibilityLabel(table.t(.galleryNext))
        }
    }

    @ViewBuilder
    private var currentButton: some View {
        if let current {
            Button(action: showCurrent) {
                Label(table.f(.galleryCurrent, current.title(table)), systemImage: "scope")
            }
            .buttonStyle(.link)
            .help(table.t(.galleryReveal))
        } else {
            let title = profile.usesVideoWallpaper ? table.t(.customVideoTitle) :
                (BackgroundTheme(rawValue: profile.background) ?? .solid).title(table)
            Text(table.f(.galleryCurrent, title)).foregroundStyle(.secondary)
        }
    }

    private var editingActions: some View {
        HStack {
            Label(table.t(.slideshowThemes), systemImage: "checkmark.circle")
            Spacer()
            Button(table.t(.galleryCancel)) { gallery.draft = nil }
            Button(table.t(.reorderDone)) {
                guard let ids = gallery.savedSelection else { return }
                saveRotation(ids)
                gallery.draft = nil
            }
            .buttonStyle(.borderedProminent)
            .disabled(gallery.savedSelection == nil)
        }
    }

    private var fixedActions: some View {
        HStack(spacing: 9) {
            if gallery.kind == .still {
                Button { gallery.reveal(BackgroundTheme.solid.id) } label: {
                    Label(table.t(.themeSolid), systemImage: "square.fill")
                }
                Button {
                    if profile.customImage != nil { gallery.reveal(BackgroundTheme.customImage.id) } else { importMedia() }
                } label: {
                    Label(table.t(.themeCustomImage), systemImage: "photo")
                }
            } else {
                Button {
                    if profile.videoSource != nil { useVideo() } else { importMedia() }
                } label: {
                    Label(table.t(.customVideoTitle), systemImage: "film")
                }
            }
            Spacer()
            if gallery.kind != profile.wallpaperKind || !profile.usesVideoWallpaper {
                let ids = gallery.kind == .still ? profile.slideshow.themes : profile.dynamicSlideshow.themes
                let count = BackgroundPolicy.wallpaperIDs(kind: gallery.kind, selected: ids).count
                if gallery.kind != profile.wallpaperKind {
                    Button(table.t(.previewStartRotation), action: startRotation)
                }
                Text(table.f(ids.isEmpty ? .galleryRotationAll : .galleryRotationCount, count))
                    .foregroundStyle(.secondary)
                    .font(.callout)
                Button { gallery.edit(selection: ids) } label: {
                    Label(table.t(.galleryRotation), systemImage: "rectangle.stack")
                }
            }
        }
    }
}

@MainActor
private final class GalleryThumbnail: ObservableObject {
    @Published var image: CGImage?

    func load(theme: String, regular: Bool) async {
        let result = await Task.detached(priority: .userInitiated) {
            BackdropImageStore.thumbnail(theme: theme, regular: regular)
        }.value
        if !Task.isCancelled { image = result }
    }
}

private struct WallpaperTile: View {
    let item: WallpaperItem
    let selected: Bool
    let editing: Bool
    let regular: Bool
    let previewed: Bool
    private var isDynamic: Bool {
        if case .dynamic = item { return true }
        return false
    }
    @StateObject private var thumbnail = GalleryThumbnail()
    @Environment(\.l10n) private var table

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let title = item.title(table)
        VStack(spacing: 5) {
            Color.black.opacity(0.2)
                .frame(height: 68)
                .overlay {
                    if let image = thumbnail.image {
                        Image(decorative: image, scale: 2).resizable().scaledToFill()
                    }
                }
                .clipShape(shape)
                .overlay {
                    let highlighted = editing ? selected : previewed
                    shape.strokeBorder(highlighted ? Color.accentColor : Color.primary.opacity(0.1),
                                       lineWidth: highlighted ? 2.5 : 1)
                }
                .overlay(alignment: .topLeading) {
                    if previewed {
                        Image(systemName: isDynamic ? "play.fill" : "eye.fill")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 17, height: 17)
                            .background(.black.opacity(0.6), in: Circle())
                            .padding(6)
                            .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if editing || selected {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 16, weight: .semibold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.accentColor)
                            .background(Color.black.opacity(0.45), in: Circle())
                            .padding(6)
                    }
                }
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.86)
        }
        .contentShape(Rectangle())
        .task(id: regular) {
            switch item {
            case .still(let theme):
                await thumbnail.load(theme: theme.rawValue, regular: regular)
            case .dynamic(let scene):
                await thumbnail.load(theme: DynamicWallpaperMaterial.themeName(for: scene), regular: false)
            }
        }
    }
}
