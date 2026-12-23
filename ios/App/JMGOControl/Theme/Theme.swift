import SwiftUI

/// 统一设计主题：颜色、间距、圆角、排版。
enum Design {
    // 圆角
    static let corner: CGFloat = 18
    static let buttonCorner: CGFloat = 22

    // 间距
    static let padSmall: CGFloat = 8
    static let pad: CGFloat = 16
    static let padLarge: CGFloat = 24

    private static func adaptive(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    static let accent = adaptive(UIColor(red: 0.57, green: 0.26, blue: 0.02, alpha: 1),
                                 UIColor(red: 1, green: 0.73, blue: 0.42, alpha: 1))
    static let onAccent = adaptive(.white, .black)
    static let accentSecondary = adaptive(UIColor(red: 0, green: 0.4, blue: 0.33, alpha: 1),
                                          UIColor(red: 0.39, green: 0.9, blue: 0.75, alpha: 1))
    static let outline = adaptive(.black.withAlphaComponent(0.18), .white.withAlphaComponent(0.3))

    // 排版
    static let title = Font.system(.title2, design: .rounded, weight: .semibold)
    static let headline = Font.system(.headline, design: .rounded, weight: .semibold)
    static let body = Font.system(.body, design: .rounded)
    static let caption = Font.system(.caption, design: .rounded)
}
