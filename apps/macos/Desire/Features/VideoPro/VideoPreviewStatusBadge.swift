import SwiftUI

/// 预览重建状态徽标（v0.9.32 V-02）：仅最新预览请求仍在构建时显示，
/// 不阻塞编辑控件；离屏快照 `videopreviewbusy` 复用同一组件。
struct VideoPreviewStatusBadge: View {
    var foreground: Color = .primary

    var body: some View {
        HStack(spacing: 5) {
            ProgressView()
                .controlSize(.mini)
                .scaleEffect(0.62)
            Text(String(localized: "Updating preview…"))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(foreground.opacity(0.85))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(foreground.opacity(0.12)))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("video.preview.updating")
    }
}
