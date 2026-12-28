import AppKit
import SwiftUI

/// 统一缩放所有显示器，保留相对位置。系统坐标原点在左下，SwiftUI 在左上。
enum AwayDisplayGeometry {
    static func frames(_ frames: [CGRect], in size: CGSize) -> [CGRect] {
        let bounds = frames.reduce(CGRect.null) { $0.union($1) }
        guard !bounds.isEmpty, size.width > 0, size.height > 0 else { return [] }
        let scale = min(size.width / bounds.width, size.height / bounds.height)
        return frames.map { frame in
            CGRect(x: size.width / 2 + (frame.minX - bounds.midX) * scale,
                   y: size.height / 2 + (bounds.midY - frame.maxY) * scale,
                   width: frame.width * scale, height: frame.height * scale)
        }
    }
}

/// 设置页和背景选择器共用坐标及编号。缩略图只用海报，避免再开一组动态渲染器。
struct AwayDisplayMap: View {
    let displays: [DashboardDisplay]
    let selection: DisplaySelectionIdentity?
    let configuration: (DisplaySelectionIdentity) -> AwayConfiguration
    let select: ((DisplaySelectionIdentity) -> Void)?
    @Environment(\.l10n) private var table

    var body: some View {
        GeometryReader { geometry in
            let frames = AwayDisplayGeometry.frames(displays.map(\.frame), in: geometry.size)
            ForEach(Array(frames.enumerated()), id: \.offset) { index, frame in
                let identity = displays[index].identity
                let points = displays[index].frame.size
                let config = configuration(identity)
                let selected = selection == identity
                let gap = min(4, max(0, min(frame.width, frame.height) * 0.08))
                let size = frame.insetBy(dx: gap, dy: gap).size
                let title = table.lang == .en ? "Display \(index + 1)" : "显示器 \(index + 1)"
                Group {
                    if let select {
                        Button { select(identity) } label: {
                            thumbnail(config, number: index + 1, size: size, selected: selected)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(title)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .help(title + " · \(Int(points.width)) × \(Int(points.height))")
                    } else {
                        thumbnail(config, number: index + 1, size: size, selected: selected)
                    }
                }
                .position(x: frame.midX, y: frame.midY)
            }
        }
    }

    private func thumbnail(_ config: AwayConfiguration, number: Int, size: CGSize, selected: Bool) -> some View {
        let badge = min(21, size.height * 0.55, size.width * 0.28)
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return AwayWallpaperThumbnail(profile: config.profile)
            .overlay {
                switch config.mode {
                case .background: EmptyView()
                case .clock:
                    VStack(spacing: 1) {
                        Text(Date.now, format: config.showSeconds ? .dateTime.hour().minute().second() : .dateTime.hour().minute())
                            .monospacedDigit()
                            .font(.system(size: max(1, min(size.width * 0.17, size.height * 0.34)), weight: .light))
                        if config.showDate {
                            Text(Date.now, format: .dateTime.month().day())
                                .font(.system(size: max(1, min(size.width * 0.06, size.height * 0.15))))
                        }
                    }
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, badge)
                case .widgets:
                    Text(config.profile.enabledWidgets.map { WidgetRegistry.descriptor($0).code(for: .dial, narrow: true) }
                        .joined(separator: "   ·   "))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.65)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, badge + 9)
                }
            }
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .topLeading) {
                Text("\(number)")
                    .font(.system(size: max(1, badge * 0.58), weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: badge, height: badge)
                    .background(selected ? Color.accentColor : .black.opacity(0.65), in: Circle())
                    .padding(6)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.black, lineWidth: 3))
            .overlay(shape.stroke(selected ? Color.accentColor : .white.opacity(0.25), lineWidth: selected ? 2.5 : 0.8))
            .contentShape(shape)
    }
}

struct AwayWallpaperThumbnail: View {
    let profile: DisplayProfile

    var body: some View {
        GeometryReader { geometry in
            let regular = WallpaperFraming.useTallSource(geometry.size)
            ZStack {
                BackdropView.solidBackground
                if profile.usesVideoWallpaper {
                    Image(systemName: "film").foregroundStyle(.white)
                } else if profile.wallpaperKind == .dynamic {
                    DynamicWallpaperPoster(scene: profile.dynamicWallpaper)
                } else {
                    BackdropImage(theme: profile.background, regular: regular, customImage: profile.customImage)
                }
                BackdropView.dimOverlay(regular: regular, dimming: profile.backgroundDimming)
            }
        }
        .allowsHitTesting(false)
    }
}

/// 临时显示只读编号，保持焦点和鼠标事件在原窗口。
@MainActor
final class AwayDisplayNumbers {
    private var panels: [NSPanel] = []
    private var removal: Task<Void, Never>?

    func identify(_ displays: [DashboardDisplay]) {
        hide()
        for (index, display) in displays.enumerated() {
            let frame = display.frame
            let side = min(142, frame.width, frame.height)
            let rect = NSRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side)
            let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            panel.level = NSWindow.Level(rawValue: ScreenPickerCoordinator.presentationLevel.rawValue + 1)
            panel.contentView = NSHostingView(rootView:
                Text("\(index + 1)")
                    .font(.system(size: side * 0.56, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: side, height: side)
                    .background(.black.opacity(0.80), in: RoundedRectangle(cornerRadius: 24)))
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        removal = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            self?.hide()
        }
    }

    func hide() {
        removal?.cancel()
        removal = nil
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
    }
}
