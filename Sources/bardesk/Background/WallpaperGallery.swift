import Foundation

/// 图库只展示能参与轮播的内置图。素色、用户图片与视频保留各自的独立入口。
enum WallpaperItem: Hashable, Identifiable {
    case still(BackgroundTheme)
    case dynamic(DynamicWallpaper)

    var id: String {
        switch self {
        case .still(let theme): return theme.id
        case .dynamic(let scene): return scene.id
        }
    }

    func title(_ table: L10nTable) -> String {
        switch self {
        case .still(let theme): return theme.title(table)
        case .dynamic(let scene): return scene.title(table)
        }
    }

    static func catalog(_ kind: WallpaperKind) -> [Self] {
        switch kind {
        case .still: return BackgroundTheme.imageThemes.map(Self.still)
        case .dynamic: return DynamicWallpaper.allCases.map(Self.dynamic)
        }
    }

    var isNew: Bool {
        switch self {
        case .dynamic(.mist), .dynamic(.koi), .dynamic(.drive), .dynamic(.prism), .dynamic(.dune), .dynamic(.beacon),
             .still(.pineInlet), .still(.redCanyon), .still(.quietLanes), .still(.blueHour),
             .still(.teaTerraces), .still(.silkDusk), .still(.tidalSand), .still(.copperInk):
            return true
        default: return false
        }
    }

    var category: GalleryFilter {
        switch self {
        case .still(.auroraSoft), .still(.aurora), .still(.nebula), .still(.solarCorona),
             .still(.amethystDust), .dynamic(.aurora), .dynamic(.cosmos), .dynamic(.corona):
            return .sky
        case .still(.synthwave), .still(.chrome), .still(.datastream), .still(.cyberNight),
             .still(.jadeMist), .still(.silkDusk), .still(.copperInk), .dynamic(.drive), .dynamic(.prism):
            return .art
        default: return .landscape
        }
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || title(L10nTable(lang: .zhHans)).localizedStandardContains(query)
            || title(L10nTable(lang: .en)).localizedStandardContains(query)
            || id.localizedStandardContains(query)
    }
}

enum GalleryFilter: CaseIterable {
    case all, newest, landscape, sky, art

    var label: L10nKey {
        switch self {
        case .all: return .galleryAll
        case .newest: return .galleryNew
        case .landscape: return .galleryLandscape
        case .sky: return .gallerySky
        case .art: return .galleryArt
        }
    }

    func includes(_ item: WallpaperItem) -> Bool {
        self == .all || (self == .newest ? item.isNew : item.category == self)
    }
}

/// 过滤与翻页不改变用户正在使用的壁纸。跨页勾选先留在草稿中，按完成后才落盘。
struct WallpaperGallery {
    static let pageSize = 10
    let kind: WallpaperKind
    let items: [WallpaperItem]
    private var previewChoice: WallpaperItem?
    private(set) var pendingImage: CustomImageSource?
    var previewPaused = false
    var filter = GalleryFilter.all { didSet { if oldValue != filter { resetResults() } } }
    var search = "" { didSet { if oldValue != search { resetResults() } } }
    var page = 0
    var draft: Set<String>?

    init(kind: WallpaperKind, current: String) {
        self.kind = kind
        items = WallpaperItem.catalog(kind)
        reveal(current)
    }

    var results: [WallpaperItem] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { filter.includes($0) && $0.matches(term) }
    }

    var visible: ArraySlice<WallpaperItem> {
        results.dropFirst(page * Self.pageSize).prefix(Self.pageSize)
    }

    var pages: Int { (results.count + Self.pageSize - 1) / Self.pageSize }

    /// 浏览只改图库状态，真实屏幕继续使用原选择和轮播计时器。
    var preview: WallpaperItem? {
        if let choice = previewChoice {
            if draft == nil, (choice == .still(.solid) || choice == .still(.customImage)) { return choice }
            if visible.contains(choice) { return choice }
        }
        return visible.first
    }

    private mutating func resetResults() {
        page = 0
        pendingImage = nil
        if let choice = previewChoice, !visible.contains(choice) { previewChoice = nil }
    }

    mutating func focus(_ item: WallpaperItem) {
        guard let index = results.firstIndex(of: item) else { return }
        pendingImage = nil
        previewChoice = item
        page = index / Self.pageSize
    }

    mutating func selectPage(_ index: Int) {
        guard index >= 0, index < pages else { return }
        page = index
        pendingImage = nil
        previewChoice = visible.first
    }

    mutating func step(by offset: Int) {
        let matches = results
        guard let preview, !matches.isEmpty else { return }
        guard let index = matches.firstIndex(of: preview) else {
            focus(offset < 0 ? matches[matches.count - 1] : matches[0])
            return
        }
        focus(matches[(index + matches.count + offset % matches.count) % matches.count])
    }

    mutating func reveal(_ id: String) {
        search = ""
        filter = .all
        pendingImage = nil
        page = (items.firstIndex { $0.id == id } ?? 0) / Self.pageSize
        switch kind {
        case .dynamic: previewChoice = DynamicWallpaper.resolve(id).map(WallpaperItem.dynamic)
        case .still: previewChoice = BackgroundTheme(rawValue: id).map(WallpaperItem.still)
        }
    }

    mutating func previewImage(_ image: CustomImageSource) {
        guard kind == .still, draft == nil else { return }
        reveal(BackgroundTheme.customImage.rawValue)
        pendingImage = image
    }

    /// 只有按下确认按钮才提交。导入新图也等到此时才替换已有书签。
    func applyPreview(to profile: inout DisplayProfile) {
        guard draft == nil, let preview else { return }
        switch preview {
        case .still(let theme):
            if theme == .customImage {
                guard let image = pendingImage ?? profile.customImage else { return }
                profile.customImage = image
            }
            profile.selectStillWallpaper(theme)
        case .dynamic(let scene):
            profile.selectDynamicWallpaper(scene)
        }
    }

    mutating func edit(selection: [String]) {
        if let preview, !items.contains(preview) { selectPage(page) }
        let ids = Set(items.map(\.id))
        draft = selection.isEmpty ? ids : ids.intersection(selection)
    }

    mutating func toggle(_ id: String) {
        guard items.contains(where: { $0.id == id }) else { return }
        if draft?.contains(id) == true { draft?.remove(id) } else { draft?.insert(id) }
    }

    /// 空数组在旧配置中代表全部。取消与清空草稿都不应意外开启全部轮播。
    var savedSelection: [String]? {
        guard let draft, !draft.isEmpty else { return nil }
        let ids = items.map(\.id).filter { draft.contains($0) }
        return ids.count == items.count ? [] : ids
    }
}
