import AppKit
import SwiftUI

@MainActor
final class TipsState: ObservableObject {
    @Published var selected: TipTopic = .back {
        didSet { if selected != oldValue { clearFeedback() } }
    }
    @Published private(set) var agentTipFeedback: L10nKey?
    private var reset: Task<Void, Never>?

    func clearFeedback() {
        reset?.cancel()
        agentTipFeedback = nil
    }

    func copyAgentTip(_ table: L10nTable, to pasteboard: NSPasteboard) {
        reset?.cancel()
        pasteboard.clearContents()
        guard pasteboard.setString(table.t(.agentTipPrompt), forType: .string) else {
            agentTipFeedback = .agentTipCopyFailed
            return
        }
        agentTipFeedback = .agentTipCopied
        reset = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.agentTipFeedback = nil }
        }
    }
}

extension TipTopic {
    static let groups: [[TipTopic]] = [[.back, .all, .verify], [.layout, .quota, .wall], [.agent]]

    var symbol: String {
        switch self {
        case .back: "keyboard"
        case .all: "display.2"
        case .verify: "lock.fill"
        case .layout: "rectangle.3.group.fill"
        case .quota: "gauge.with.needle"
        case .wall: "photo.fill"
        case .agent: "bubble.left.and.bubble.right.fill"
        }
    }

    var detailSymbols: (String, String) {
        switch self {
        case .back: ("keyboard", "gearshape")
        case .all: ("display", "link")
        case .verify: ("lock", "lock.display")
        case .layout: ("arrow.up.arrow.down", "display.2")
        case .quota: ("square.split.2x1", "arrow.clockwise")
        case .wall: ("photo", "menubar.rectangle")
        case .agent: ("doc.on.doc", "checkmark")
        }
    }
}

private func tintColor(_ value: Int) -> Color {
    Color(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
}

private func artwork(_ name: String, _ ext: String = "png") -> Image {
    guard let url = Resources.url(forResource: name, withExtension: ext), let image = NSImage(contentsOf: url) else {
        return Image(systemName: "photo").resizable()
    }
    return Image(nsImage: image).resizable().interpolation(.high)
}

struct TipsView: View {
    @ObservedObject var state: TipsState
    @ObservedObject var settings: AppSettings
    @Environment(\.colorScheme) private var scheme

    private var table: L10nTable { L10nTable(lang: settings.resolvedLanguage) }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView { sidebar }
                .frame(width: 205)
                .background(scheme == .dark ? tintColor(0x292a2e) : tintColor(0xf0f1f5))
            Divider()
            ScrollView {
                detail.frame(maxWidth: 640, alignment: .leading)
                    .padding(.horizontal, 30).padding(.vertical, 27)
                    .frame(maxWidth: .infinity)
            }
            .id(state.selected)
            .background(scheme == .dark ? tintColor(0x1e1f22) : .white)
        }
        .onChange(of: table.lang) { _, _ in state.clearFeedback() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                artwork("AppIcon", "icns").frame(width: 40, height: 40)
                Text("bardesk").font(.system(size: 20, weight: .bold, design: .rounded))
            }
            .padding(.horizontal, 10).padding(.bottom, 6)
            ForEach(TipTopic.groups.indices, id: \.self) { group in
                Text(table.tipGroup(group)).font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary).padding(.horizontal, 12).padding(.bottom, 6).padding(.top, 18)
                ForEach(TipTopic.groups[group]) { topic in
                    let selected = state.selected == topic
                    Button {
                        state.selected = topic
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: topic.symbol).font(.system(size: 15, weight: .medium)).frame(width: 22)
                                .foregroundStyle(
                                    selected ? .white : (scheme == .dark ? tintColor(0x76b6ff) : .accentColor))
                            Text(table.tip(topic).short)
                                .font(.system(size: 14, weight: selected ? .semibold : .regular))
                                .lineLimit(1).minimumScaleFactor(0.9)
                                .foregroundStyle(selected ? Color.white : .primary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 9).frame(height: 38)
                        .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(.bottom, 2)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .padding(.horizontal, 12).padding(.top, 18).padding(.bottom, 10)
    }

    private var detail: some View {
        let topic = state.selected
        let hotkey = HotkeyService.presets[settings.hotkeyIndex].label
        let copy = table.tip(topic, hotkey: hotkey)
        return VStack(alignment: .leading, spacing: 0) {
            Text(copy.title).font(.system(size: 23, weight: .bold)).padding(.bottom, 9)
                .accessibilityAddTraits(.isHeader)
            Text(copy.intro).foregroundStyle(.secondary).font(.system(size: 14)).lineSpacing(3)
            TipIllustration(topic: topic, table: table, hotkey: hotkey)
                .padding(.top, 21).accessibilityHidden(true)
            if topic == .agent {
                prompt.padding(.top, 19)
            } else {
                note(copy.first, topic.detailSymbols.0).padding(.top, 22)
                note(copy.second, topic.detailSymbols.1).padding(.top, 12)
            }
        }
    }

    private func note(_ text: String, _ symbol: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 17)).frame(width: 22).foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(text).font(.system(size: 14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var prompt: some View {
        let copied = state.agentTipFeedback == .agentTipCopied
        let hint: L10nKey = copied ? .agentTipPaste : (state.agentTipFeedback ?? .agentTipHint)
        return VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: table.t(.agentTipPrompt).replacingOccurrences(of: "。遇到", with: "。\n遇到"))
                .font(.system(size: table.lang == .en ? 14 : 15)).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            HStack {
                Text(table.t(hint)).font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Button {
                    state.copyAgentTip(table, to: .general)
                } label: {
                    Label(
                        table.t(copied ? .agentTipCopied : .agentTipCopy),
                        systemImage: copied ? "checkmark" : "doc.on.doc"
                    )
                    .frame(minWidth: table.lang == .en ? 108 : 80)
                }
                .buttonStyle(.borderedProminent)
                .tint(copied ? tintColor(0x198a59) : .accentColor)
            }
        }
        .padding(17)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.105)))
    }
}

enum TipScreenshot: String, CaseIterable {
    case dashboard, quota

    func resource(in table: L10nTable) -> String {
        "tips-\(rawValue)-\(table.lang == .zhHans ? "zh" : "en")"
    }
}

/// 插图只使用内置示例。打开技巧不会查询账号或更改屏幕设置。
private struct TipIllustration: View {
    let topic: TipTopic
    let table: L10nTable
    let hotkey: String

    private var dashboard: Image { artwork(TipScreenshot.dashboard.resource(in: table)) }

    private var palette: [Color] {
        let shades: [Int] =
            switch topic {
            case .quota: [0x112c36, 0x1b494b, 0x122936]
            case .wall, .all: [0x122739, 0x244765, 0x143f4a]
            case .layout, .verify: [0x2c2959, 0x314b72, 0x1b2c4f]
            default: [0x172f4f, 0x394673, 0x453772]
            }
        return shades.map(tintColor)
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: palette, startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [tintColor(0x6eaeff).opacity(0.35), .clear], center: .top, startRadius: 0, endRadius: 260)
            switch topic {
            case .back: shortcut
            case .all: displays
            case .verify: verification
            case .layout: layouts
            case .quota: quota
            case .wall: wallpapers
            case .agent: agent
            }
        }
        .foregroundStyle(.white)
        .frame(height: topic == .agent ? (table.lang == .en ? 158 : 190) : 214)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var shortcut: some View {
        VStack(spacing: 23) {
            dashboard.frame(width: 368, height: 92).roundedArt()
            HStack(spacing: 10) {
                ForEach(hotkey.components(separatedBy: " "), id: \.self) { key in
                    Text(key).font(.system(size: 21, weight: .medium, design: .rounded))
                        .padding(.horizontal, 16).frame(minWidth: 57, minHeight: 42)
                        .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.5)))
                }
            }
        }
    }

    private var displays: some View {
        VStack(spacing: 18) {
            HStack(alignment: .bottom, spacing: 14) {
                ForEach([172, 206], id: \.self) { width in
                    VStack(spacing: 0) {
                        artwork("blue-hour-1920x1088", "webp").scaledToFill()
                            .frame(width: CGFloat(width), height: CGFloat(width) * 0.54)
                            .overlay {
                                if width == 206 {
                                    Text("11:28").font(.system(size: 36, weight: .light)).monospacedDigit()
                                }
                            }
                            .roundedArt()
                        Rectangle().fill(.white.opacity(0.55)).frame(width: 24, height: 12)
                        Capsule().fill(.white.opacity(0.8)).frame(width: 67, height: 3)
                    }
                }
            }
            Label(table.t(.tabAway), systemImage: "figure.walk").font(.headline)
        }
    }

    private var verification: some View {
        HStack(spacing: 22) {
            Image(systemName: "lock.shield.fill").font(.system(size: 68)).foregroundStyle(.white.opacity(0.85))
            VStack(alignment: .leading, spacing: 8) {
                Text(table.t(.tabAway)).font(.headline)
                HStack(spacing: 0) {
                    Text(table.t(.returnDirectly)).padding(.horizontal, 10)
                    Text(table.t(.verifyReturn)).padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.blue, in: RoundedRectangle(cornerRadius: 7))
                }
                .padding(3).background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
            }
            .font(.system(size: 14)).padding(16)
            .background(.black.opacity(0.42)).roundedArt()
        }
    }

    private var layouts: some View {
        VStack(spacing: 22) {
            ForEach(1...2, id: \.self) { number in
                let symbols =
                    number == 1
                    ? ["clock", "cpu", "memorychip", "wifi"]
                    : ["cpu", "memorychip", "wifi", "gauge.with.needle", "clock"]
                HStack(spacing: 8) {
                    VStack(spacing: 5) {
                        Image(systemName: "display").font(.system(size: 26))
                        Text("\(table.t(.displayFallback)) \(number)").font(.caption)
                    }.frame(width: 70)
                    ForEach(symbols, id: \.self) { symbol in
                        Image(systemName: symbol).font(.system(size: 23))
                            .frame(width: symbol == "clock" && number == 1 ? 120 : 56, height: 56)
                            .background(
                                symbol == "clock" ? Color.blue.opacity(0.85) : Color.white.opacity(0.13),
                                in: RoundedRectangle(cornerRadius: 9))
                    }
                }
            }
        }
    }

    private var quota: some View {
        HStack(spacing: 8) {
            VStack(spacing: 8) {
                Image(systemName: "arrow.left")
                Text(table.t(.quotaPrevious))
            }.frame(maxWidth: .infinity)
            artwork(TipScreenshot.quota.resource(in: table)).aspectRatio(contentMode: .fit)
                .frame(width: 232)
                .overlay {
                    Path { path in
                        path.move(to: CGPoint(x: 116, y: 9))
                        path.addLine(to: CGPoint(x: 116, y: 175))
                    }.stroke(.white.opacity(0.82), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                }.roundedArt()
            VStack(spacing: 8) {
                Image(systemName: "arrow.right")
                Text(table.t(.quotaNext))
            }.frame(maxWidth: .infinity)
        }
        .font(.system(size: 14, weight: .medium)).multilineTextAlignment(.center)
    }

    private var wallpapers: some View {
        VStack(spacing: 13) {
            artwork("blue-hour-1920x480", "webp").frame(width: 368, height: 92).roundedArt()
            HStack(spacing: 8) {
                ForEach(["quiet-lanes", "blue-hour", "tea-terraces"], id: \.self) { name in
                    artwork(name + "-1920x480", "webp").frame(width: 96, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6).inset(by: -2).stroke(
                                .white, lineWidth: name == "blue-hour" ? 2 : 0))
                }
            }
            Text(table.t(.previewApply)).font(.headline).padding(.horizontal, 14).padding(.vertical, 5)
                .background(.blue, in: Capsule())
        }
    }
    private var agent: some View {
        ZStack {
            HStack(spacing: 5) {
                ForEach([0xff665e, 0xfebe42, 0x44ca60], id: \.self) { c in
                    Circle().fill(tintColor(c)).frame(width: 7, height: 7)
                }
                Spacer()
                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.18)).frame(width: 75, height: 6)
                Spacer()
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(.white.opacity(0.7))
            }.padding(.horizontal, 12).padding(.top, 6).frame(width: 304, height: 99, alignment: .top)
                .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 10)).overlay(
                    RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.26))
                ).offset(x: -23, y: -19)
            dashboard.frame(width: 368, height: 92)
                .clipShape(RoundedRectangle(cornerRadius: 10)).overlay(
                    RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.28))
                ).shadow(color: .black.opacity(0.47), radius: 12, y: 6).offset(y: 10)
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(
                    LinearGradient(
                        colors: [tintColor(0xa28afa), tintColor(0x6955da)], startPoint: .topLeading,
                        endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.38))
                Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: 24)).foregroundStyle(.white)
            }.frame(width: 52, height: 52).shadow(color: .black.opacity(0.3), radius: 7, y: 4).offset(x: 161, y: 37)
        }
    }
}

extension View {
    fileprivate func roundedArt() -> some View {
        clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.35)))
            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
    }
}
