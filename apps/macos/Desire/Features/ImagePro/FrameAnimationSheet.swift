import SwiftUI

/// 逐帧动画导出弹层（v0.9.21 ⑥-1）：格式（GIF / APNG）、帧顺序、每帧时长、循环次数。
/// 只收集参数——渲染与编码在 `FrameAnimationExport`，选路径在调用方。
struct FrameAnimationSheet: View {
    let visibleLayers: Int
    var suggestedDuration: Double? = nil
    /// 导入保留的逐帧延时（v0.9.25 ⑥-2）：非 nil 时显示「Use source timing」开关。
    var sourceDelays: [Double]? = nil
    var onCancel: () -> Void
    var onExport: (FrameAnimationCore.Format, FrameAnimationCore.FrameOrder,
                   Double, Int, Bool) -> Void

    @State private var format: FrameAnimationCore.Format = .gif
    @State private var order: FrameAnimationCore.FrameOrder = .bottomUp
    @State private var frameDuration: Double
    @State private var loopForever = true
    @State private var loopCount = 3
    @State private var useSourceTiming: Bool

    init(visibleLayers: Int, suggestedDuration: Double? = nil,
         sourceDelays: [Double]? = nil,
         onCancel: @escaping () -> Void,
         onExport: @escaping (FrameAnimationCore.Format, FrameAnimationCore.FrameOrder,
                              Double, Int, Bool) -> Void) {
        self.visibleLayers = visibleLayers
        self.suggestedDuration = suggestedDuration
        self.sourceDelays = sourceDelays
        self.onCancel = onCancel
        self.onExport = onExport
        _frameDuration = State(initialValue: min(1, max(0.02, suggestedDuration ?? 0.1)))
        _useSourceTiming = State(initialValue: sourceDelays != nil)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "square.stack.3d.up",
            title: String(localized: "Frame animation"),
            width: 380,
            height: 500,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(String(localized: "Image format"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Picker("", selection: $format) {
                                    Text("GIF").tag(FrameAnimationCore.Format.gif)
                                    Text("APNG").tag(FrameAnimationCore.Format.apng)
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(String(localized: "Frame order"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Picker("", selection: $order) {
                                    Text(String(localized: "Bottom to top")).tag(FrameAnimationCore.FrameOrder.bottomUp)
                                    Text(String(localized: "Top to bottom")).tag(FrameAnimationCore.FrameOrder.topDown)
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                            }
                        }
                    }
                    if sourceDelays != nil {
                        HStack(spacing: 8) {
                            Toggle(String(localized: "Use source timing"), isOn: $useSourceTiming)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .accessibilityIdentifier("image.anim.useSource")
                            Text(String(localized: "Per-frame timing from import"))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(String(localized: "Frame duration"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Slider(value: $frameDuration, in: 0.02...1, step: 0.01)
                                    .disabled(sourceDelays != nil && useSourceTiming)
                                Text(String(format: "%.2f s", frameDuration))
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(width: 52, alignment: .trailing)
                            }
                            HStack(spacing: 8) {
                                Toggle(String(localized: "Loop forever"), isOn: $loopForever)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                if !loopForever {
                                    Stepper(value: $loopCount, in: 1...1000) {
                                        Text(String(localized: "Loop count: \(loopCount)"))
                                            .font(.system(size: 11))
                                    }
                                }
                            }
                        }
                    }
                    Text(String(localized: "\(visibleLayers) visible layer(s) → \(visibleLayers) frame(s)"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Text(String(localized: "GIF is limited to 256 colors; APNG keeps full color and transparency."))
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
                    Button(String(localized: "Export")) {
                        let useSource = sourceDelays != nil && useSourceTiming
                        onExport(format, order, frameDuration, loopForever ? 0 : loopCount, useSource)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                    .disabled(visibleLayers == 0)
                    .accessibilityIdentifier("image.anim.export")
                }
            }
        )
        .accessibilityIdentifier("image.anim.sheet")
    }

}

#Preview {
    FrameAnimationSheet(visibleLayers: 3, sourceDelays: [0.05, 0.2, 0.05],
                        onCancel: {}, onExport: { _, _, _, _, _ in })
}
