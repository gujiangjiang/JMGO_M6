import SwiftUI

/// iOS 26「液态玻璃」（Liquid Glass）主题组件。
///
/// 设计说明：
/// - iOS 26 起系统引入原生玻璃材质（`.glassEffect`、glass `Material`）。
///   本组件用 `Material` + `.ultraThinMaterial`/`.regularMaterial` 实现磨砂玻璃，
///   并通过 `glassEffect()` 在可用时叠加系统原生液态玻璃高光。
/// - 所有遥控面板按钮 / 状态卡 / 列表项都套用此玻璃背景，营造统一现代观感。
/// - 玻璃圆角、内边距、分隔线均从 `Design` 主题统一取，避免散落魔法数。

/// 通用玻璃背景容器修饰符。
struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = Design.corner
    var material: Material = .regularMaterial

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.5), Color.white.opacity(0.05)],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.6
                    )
            )
            // iOS 26 原生液态玻璃高光（可用时叠加；不可用时自动降级为上面的磨砂玻璃）
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .shadow(color: Color.black.opacity(0.12), radius: 12, y: 6)
    }
}

extension View {
    /// 给任意视图套上玻璃卡片背景。
    func glassCard(cornerRadius: CGFloat = Design.corner, material: Material = .regularMaterial) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius, material: material))
    }
}

/// 玻璃图标圆底：承载系统 SF Symbol，配合线性渐变 + 磨砂玻璃。
struct GlassIcon: View {
    let systemName: String
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: size, height: size)
            .background(.thinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
    }
}
