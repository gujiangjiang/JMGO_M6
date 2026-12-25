import SwiftUI

extension View {
    /// 让系统列表负责分组、行高、分隔线和大字号布局。
    func remoteList() -> some View {
        listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(BackgroundMaterial())
            .navigationBarTitleDisplayMode(.inline)
    }

    func glassCard(cornerRadius: CGFloat = Design.corner) -> some View {
        glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
