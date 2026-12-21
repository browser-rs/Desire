import SwiftUI

/// 统一分组卡片：`controlBackgroundColor` 半透明填充 + 细描边 + 连续圆角。
struct DesireSectionCard<Content: View>: View {
    var padding: CGFloat = 12
    var radius: CGFloat = 12
    var fillOpacity: Double = 0.45
    let content: Content

    init(padding: CGFloat = 12,
         radius: CGFloat = 12,
         fillOpacity: Double = 0.45,
         @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.radius = radius
        self.fillOpacity = fillOpacity
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(fillOpacity))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            )
    }
}
