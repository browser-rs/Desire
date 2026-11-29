import SwiftUI

/// 选区/蒙版精修面板（v0.8.88 批 1 件 1）：参数绑定到 session，预览由
/// session 后台重算；Apply/Cancel 走 session。面板零业务逻辑。
struct ImageEditorRefinePanel: View {
    @ObservedObject var session: ImageEditorSession
    @Environment(\.appAccent) private var appAccent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if session.isRefineActive == false {
                Text(String(localized: "Make a selection first, then refine its edges."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(String(localized: "Use Current Selection")) {
                    _ = session.beginRefine()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(session.document.selection.isEmpty)
            } else {
                HStack {
                    Text(String(localized: "Background"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { session.refineBackground },
                        set: { session.refineBackground = $0
                               session.scheduleRefinePreview() }
                    )) {
                        Text(String(localized: "Overlay")).tag(ImageMaskRefinement.Background.overlay)
                        Text(String(localized: "Black")).tag(ImageMaskRefinement.Background.black)
                        Text(String(localized: "White")).tag(ImageMaskRefinement.Background.white)
                        Text(String(localized: "Checkerboard")).tag(ImageMaskRefinement.Background.checkerboard)
                        Text(String(localized: "Original")).tag(ImageMaskRefinement.Background.original)
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 150)
                }
                slider(String(localized: "Refine Radius"),
                       value: param(\.radius), range: 0...40)
                slider(String(localized: "Smooth"),
                       value: param(\.smooth), range: 0...10)
                slider(String(localized: "Feather"),
                       value: param(\.feather), range: 0...20)
                slider(String(localized: "Contrast"),
                       value: param(\.contrast), range: -1...1)
                slider(String(localized: "Shift Edge"),
                       value: param(\.shift), range: -1...1)
                slider(String(localized: "Decontaminate Colors"),
                       value: param(\.decontaminate), range: 0...1)

                Divider()
                HStack {
                    Text(String(localized: "Output"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { session.refineOutput },
                        set: { session.refineOutput = $0 }
                    )) {
                        Text(String(localized: "Selection")).tag(ImageEditorSession.RefineOutput.selection)
                        Text(String(localized: "Layer Mask")).tag(ImageEditorSession.RefineOutput.layerMask)
                        Text(String(localized: "New Layer")).tag(ImageEditorSession.RefineOutput.newLayer)
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 150)
                }
                HStack {
                    Button(String(localized: "Cancel")) {
                        session.endRefine()
                    }
                    Spacer()
                    Button(String(localized: "Apply")) {
                        _ = session.applyRefine()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(session.refinePreviewReady == false)
                }
                .controlSize(.small)
                HStack(spacing: 6) {
                    if session.refinePreviewReady {
                        Image(systemName: "checkmark.circle")
                            .foregroundStyle(.green)
                        Text(String(localized: "Preview ready"))
                    } else {
                        ProgressView().controlSize(.mini)
                        Text(String(localized: "Computing preview…"))
                    }
                }
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                Text(String(localized: "Preview updates live; Apply writes one history step."))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .onDisappear {
            if session.isRefineActive { session.endRefine() }
        }
    }

    private func param(_ keyPath: WritableKeyPath<ImageMaskRefinement.Parameters, Double>)
        -> Binding<Double> {
        Binding(
            get: { session.refineParameters[keyPath: keyPath] },
            set: { session.refineParameters[keyPath: keyPath] = $0
                   session.scheduleRefinePreview() }
        )
    }

    private func slider(_ title: String, value: Binding<Double>,
                        range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.1f", value.wrappedValue))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            Slider(value: value, in: range)
                .controlSize(.mini)
        }
    }
}
