import SwiftUI

/// 对齐并堆栈弹层（v0.9.25 ⑥-1）：合成模式、是否平移对齐、是否同时校正旋转/缩放。
/// 纯参数表单，动作由调用方执行。
struct LayerStackSheet: View {
    let selectedCount: Int
    var onCancel: () -> Void
    var onStack: (LayerStackCore.Mode, Bool, Bool) -> Void

    @State private var mode: LayerStackCore.Mode = .mean
    @State private var align = true
    @State private var transform = true

    var body: some View {
        DesireSheetScaffold(
            icon: "square.stack.3d.down.right",
            title: String(localized: "Align & Stack"),
            width: 380,
            height: 400,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Combines \(selectedCount) selected pixel layer(s) into one new layer. Only selected pixel layers are used."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    DesireSectionCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Picker(String(localized: "Blend mode"), selection: $mode) {
                                Text(String(localized: "Mean")).tag(LayerStackCore.Mode.mean)
                                Text(String(localized: "Median")).tag(LayerStackCore.Mode.median)
                                Text(String(localized: "Maximum")).tag(LayerStackCore.Mode.max)
                                Text(String(localized: "Minimum")).tag(LayerStackCore.Mode.min)
                                Text(String(localized: "Sharpest")).tag(LayerStackCore.Mode.sharpest)
                            }
                            .accessibilityIdentifier("image.stack.mode")
                            Toggle(String(localized: "Align layers before stacking"), isOn: $align)
                                .accessibilityIdentifier("image.stack.align")
                            Toggle(String(localized: "Also correct rotation & scale (up to ±10°, ±10%)"),
                                   isOn: $transform)
                                .disabled(!align)
                                .accessibilityIdentifier("image.stack.transform")
                        }
                    }
                    Text(String(localized: "Rotation and scale are estimated from the layer content; low-confidence layers fall back to translation alignment."))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { onCancel() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Stack")) {
                        onStack(mode, align, align && transform)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedCount < 2)
                    .accessibilityIdentifier("image.stack.apply")
                }
            }
        )
        .accessibilityIdentifier("image.stack.sheet")
    }

}
