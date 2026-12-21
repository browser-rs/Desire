import SwiftUI

/// 关键帧曲线视图（v0.9.13 ⑤-1）：只读曲线 + 复制/粘贴；
/// 点编辑仍在检查器/关键帧道，渲染模型不变。
struct KeyframeCurveSheet: View {
    @ObservedObject var store: VideoEditorStore
    let clip: TimelineCore.Clip
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @State private var notice: String?

    private var property: TimelineCore.Keyframe.Property { store.keyframeProperty }
    private var points: [TimelineCore.Keyframe] {
        KeyframeCurveCore.points(from: clip.keyframes ?? [], property: property)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "point.topleft.down.to.point.bottomright.curvepath",
            title: String(localized: "Keyframe Curve"),
            width: 520,
            height: 400,
            closeTitle: String(localized: "Close"),
            actions: {
                Button(String(localized: "Copy Curve")) {
                    let count = store.copyKeyframeCurve(
                        on: clip.id, property: property)
                    notice = count > 0
                        ? String(localized: "Copied \(count) keyframes.")
                        : String(localized: "No keyframes to copy.")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button(String(localized: "Paste at Playhead")) {
                    let count = store.pasteKeyframeCurve(
                        on: clip.id, at: store.playhead - clip.start)
                    notice = count > 0
                        ? String(localized: "Pasted \(count) keyframes.")
                        : String(localized: "Nothing to paste.")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(KeyframePropertyUI.title(property))
                            .font(.system(size: 11, weight: .medium))
                        Text("\(points.count) keyframes")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                        Spacer()
                    }
                    DesireSectionCard(padding: 10) {
                        Canvas { context, size in
                            var path = Path()
                            let values = points.map(\.value)
                            let low = values.min() ?? 0
                            let high = values.max() ?? 1
                            let span = max(1e-9, high - low)
                            let duration = max(0.001, clip.duration)
                            for (index, point) in points.enumerated() {
                                let x = CGFloat(point.time / duration) * size.width
                                let y = size.height
                                    - CGFloat((point.value - low) / span) * (size.height - 24) - 12
                                if index == 0 {
                                    path.move(to: CGPoint(x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                            }
                            context.stroke(path, with: .color(appAccent), lineWidth: 1.5)
                            for point in points {
                                let x = CGFloat(point.time / duration) * size.width
                                let y = size.height
                                    - CGFloat((point.value - low) / span) * (size.height - 24) - 12
                                let rect = CGRect(x: x - 3, y: y - 3, width: 6, height: 6)
                                context.fill(Path(ellipseIn: rect), with: .color(appAccent))
                            }
                        }
                        .frame(height: 220)
                    }
                    if let notice {
                        DesireSheetNotice(kind: .info, message: notice)
                    }
                    Text(String(localized: "Drag keyframes on the timeline lane or use the inspector to edit values. The curve is a read-only overview."))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            },
            footer: { EmptyView() }
        )
        .accessibilityIdentifier("video.curve.sheet")
    }
}
