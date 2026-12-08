import SwiftUI

/// 皮肤共用的小部件：列标题、读数、说明、阶段占位
enum SkinText {
    static func caption(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .custom("Menlo-Regular", size: size).weight(weight) }
    static func zh(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .default) }
    static func number(_ size: CGFloat) -> Font { .custom("DINAlternate-Bold", size: size) }
}

/// 读数行：数字用等宽数字，单位与相邻列保持对齐（数字 9→99→100 不跳动）
struct Readout: View {
    let value: String
    let unit: String
    let color: Color
    let numberSize: CGFloat
    var unitSize: CGFloat? = nil
    var before: String? = nil     // 数字前缀，如 "/ 128 GB" 的斜杠

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value)
                .font(SkinText.number(numberSize))
                .monospacedDigit()
                .glow(color, radius: numberSize * 0.25)
                .frame(minWidth: numberSize * 1.6, alignment: .trailing)
            Text(unit)
                .font(SkinText.caption(unitSize ?? numberSize * 0.36))
                .foregroundColor(Theme.textMuted)
        }
        .lineLimit(1)
    }
}

/// 第二阶段占位格
struct PhaseTwoCell: View {
    let title: String
    let subtitle: String
    let symbol: String
    let unit: CGFloat
    var body: some View {
        VStack(spacing: unit * 0.6) {
            Text(title).font(SkinText.zh(unit * 0.75)).foregroundColor(Theme.textMuted).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: symbol).font(.system(size: unit * 3, weight: .light)).foregroundColor(.white.opacity(0.28)).frame(maxHeight: .infinity)
            Text("第二阶段").font(SkinText.zh(unit * 0.9)).foregroundColor(Theme.textMuted)
            Text(subtitle).font(SkinText.zh(unit * 0.65, .regular)).foregroundColor(Theme.textMuted.opacity(0.8))
        }
    }
}

extension Date {
    var weekdayZh: String {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "EEEE"
        return f.string(from: self)
    }
    var monthDayZh: String {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M月d日"
        return f.string(from: self)
    }
}
