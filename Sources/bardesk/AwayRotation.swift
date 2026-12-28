import Combine

/// 统一背景只排一次计时、抽一次随机数。当前帧属于这次离席，不写入图库选择或日常适配档。
@MainActor
final class AwayRotation: ObservableObject {
    static let shared = AwayRotation()

    private enum Group: Hashable {
        case shared
        case screen(DisplaySelectionIdentity)
    }

    private struct Playlist: Equatable {
        let kind: WallpaperKind
        let start: String
        let config: SlideshowConfig
    }

    private struct Playback {
        let list: Playlist
        let carousel: BackgroundCarousel
        var current: String
        var pendingWake = false
    }

    private let makeCarousel: () -> BackgroundCarousel
    private var groups: [Group: Playback] = [:]
    private var membership: [DisplaySelectionIdentity: Group] = [:]
    private var paused = false

    init(makeCarousel: @escaping @MainActor () -> BackgroundCarousel = { BackgroundCarousel() }) {
        self.makeCarousel = makeCarousel
    }

    func profile(for id: DisplaySelectionIdentity, store: AwayStore) -> DisplayProfile {
        var profile = store.profile(for: id)
        if let group = membership[id], let playback = groups[group], playback.list.kind == profile.wallpaperKind {
            profile.activeWallpaperID = playback.current
        }
        return profile
    }

    /// 插拔和排列变化时，已在播放的组保持进度，新接入的屏直接加入当前画面。
    func reconcile(_ screens: [DashboardDisplay], store: AwayStore) {
        var members: [DisplaySelectionIdentity: Group] = [:]
        var lists: [Group: Playlist] = [:]
        for screen in screens {
            let id = screen.identity
            let group: Group = store.usesSharedWallpaper(for: id) ? .shared : .screen(id)
            if lists[group] == nil {
                let profile = store.configuration(for: id).profile
                guard profile.isAutoSwitching(profile.wallpaperKind) else { continue }
                let kind = profile.wallpaperKind
                let config = profile.activeSlideshow
                let ids = BackgroundPolicy.wallpaperIDs(kind: kind, selected: config.themes)
                guard ids.count > 1 else { continue }
                let start = ids.contains(profile.activeWallpaperID) ? profile.activeWallpaperID : ids[0]
                lists[group] = Playlist(kind: kind, start: start, config: config)
            }
            members[id] = group
        }
        guard members != membership || lists != groups.mapValues(\.list) else { return }
        objectWillChange.send()
        membership = members
        for key in groups.keys where groups[key]?.list != lists[key] {
            groups.removeValue(forKey: key)?.carousel.stopScheduling()
        }
        for (key, list) in lists where groups[key] == nil {
            let carousel = makeCarousel()
            groups[key] = Playback(list: list, carousel: carousel, current: list.start)
            carousel.onAdvance = { [weak self, weak carousel] reason in
                guard let self, let carousel, self.groups[key]?.carousel === carousel else { return }
                self.advance(key, wake: reason == "wake")
            }
            if list.config.interval == .onWake { carousel.start() }
            // 每个组独占一个调度器。统一组用固定编号，避免重排屏幕时重置计时。
            carousel.schedule(displayID: 0, config: list.config, current: list.start, kind: list.kind)
        }
    }

    private func advance(_ key: Group, wake: Bool) {
        guard let playback = groups[key] else { return }
        guard !paused else {
            if wake { groups[key]?.pendingWake = true }
            return
        }
        let next = playback.carousel.nextWallpaper(after: playback.current, kind: playback.list.kind,
                                                  config: playback.list.config)
        guard next != playback.current else { return }
        objectWillChange.send()
        groups[key]?.current = next
    }

    /// 系统唤醒可能早于解锁或显示器点亮。等画面可见后再切，定时事件不补播。
    func setPaused(_ value: Bool) {
        guard paused != value else { return }
        paused = value
        guard !paused else { return }
        for key in groups.keys where groups[key]?.pendingWake == true {
            groups[key]?.pendingWake = false
            advance(key, wake: true)
        }
    }

    func stop() {
        paused = false
        guard !groups.isEmpty else { return }
        objectWillChange.send()
        for playback in groups.values { playback.carousel.stopScheduling() }
        groups.removeAll()
        membership.removeAll()
    }
}
