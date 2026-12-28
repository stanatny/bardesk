import SwiftUI

/// 仅时钟文字订阅时间，壁纸与组件不随秒针刷新。
struct AwayClock: View {
    let size: CGSize
    let date: Bool
    let seconds: Bool
    @Environment(\.l10n) private var table

    var body: some View {
        let fontSize = min(size.width / (seconds ? 7.5 : 5.9), size.height * (date ? 0.28 : 0.34))
        let interval: Double = seconds ? 1 : 60
        let start = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970 / interval) * interval)
        TimelineView(.periodic(from: start, by: interval)) { context in
            let time = context.date
            let style = Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
                .locale(Locale(identifier: "en_GB"))
            VStack(spacing: fontSize * 0.04) {
                Text(time.formatted(seconds ? style.second(.twoDigits) : style))
                    .font(.system(size: fontSize, weight: .light))
                    .monospacedDigit()
                if date {
                    Text(time.formatted(.dateTime.month().day().weekday(.wide)
                        .locale(Locale(identifier: table.lang == .en ? "en_US" : "zh_CN"))))
                        .font(.system(size: fontSize * 0.21, weight: .medium))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 5)
        }
    }
}
