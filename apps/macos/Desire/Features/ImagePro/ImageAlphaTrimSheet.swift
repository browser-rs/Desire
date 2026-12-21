import SwiftUI

/// 透明边自动裁切预览（v0.9.30 ⑥-1）：阈值/边距/全画布重算触发后台分块扫描，
/// 原文提示与预览尺寸更新；确认才调用 document.setCrop（一次撤销）。
struct ImageAlphaTrimSheet: View {
    @Environment(\.appAccent) private var appAccent
    @ObservedObject var store: ImageAlphaTrimStore
    @Environment(\.dismiss) private var dismiss
    @State private var threshold: Double = 0
    @State private var padding: Double = 0
    @State private var fullCanvas = false
    @State private var applyNote: String?

    var body: some View {
        DesireSheetScaffold(
            icon: "scissors",
            title: String(localized: "Trim Transparent Edges"),
            width: 580,
            height: 500,
            actions: {
                Button(String(localized: "Done")) { close() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    sizeSummary
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(String(localized: "Transparency threshold"))
                                    .font(.system(size: 11, weight: .medium))
                                Slider(value: $threshold, in: 0...254, step: 1)
                                    .accessibilityIdentifier("image.trim.threshold")
                                Text(verbatim: "\(Int(threshold.rounded()))")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .frame(width: 28, alignment: .trailing)
                            }
                            HStack(spacing: 8) {
                                Text(String(localized: "Padding"))
                                    .font(.system(size: 11, weight: .medium))
                                TextField(String(localized: "Padding"), value: $padding,
                                          format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .controlSize(.small)
                                    .frame(width: 70)
                                    .accessibilityIdentifier("image.trim.padding")
                                Text(String(localized: "px"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                Stepper("", value: $padding, in: 0...1024, step: 1)
                                    .labelsHidden()
                                    .controlSize(.small)
                                Spacer()
                            }
                            Toggle(String(localized: "Recompute from full canvas (replaces current crop)"),
                                   isOn: $fullCanvas)
                                .toggleStyle(.checkbox)
                                .controlSize(.small)
                                .disabled(store.document.cropRect == nil)
                                .accessibilityIdentifier("image.trim.fullCanvas")
                            Text(String(localized: "Defaults to the current crop when one exists. Scans the visible composite at source precision — hidden layers are preserved and text/shape layers stay editable."))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    previewBox
                    if let applyNote {
                        DesireSheetNotice(kind: .success, message: applyNote)
                            .accessibilityIdentifier("image.trim.result")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { close() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("image.trim.cancel")
                    if let preview = store.preview, preview.status == .changed,
                       !store.scanning, let crop = preview.suggestedCrop {
                        Button(String(format: String(localized: "Set Crop %lld × %lld"),
                                      crop.width, crop.height)) {
                            apply()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("image.trim.apply")
                    }
                }
            }
        )
        .accessibilityIdentifier("image.trim.sheet")
        .onAppear {
            if store.preview == nil, !store.scanning {
                store.requestPreview(threshold: Int(threshold.rounded()),
                                     padding: Int(padding.rounded()),
                                     scanFullCanvas: fullCanvas)
            }
        }
        .onChange(of: threshold) { _, value in
            store.requestPreview(threshold: Int(value.rounded()),
                                 padding: Int(padding.rounded()),
                                 scanFullCanvas: fullCanvas)
        }
        .onChange(of: padding) { _, value in
            let clamped = max(0, min(1024, value.rounded()))
            if clamped != value { padding = clamped }
            store.requestPreview(threshold: Int(threshold.rounded()),
                                 padding: Int(clamped),
                                 scanFullCanvas: fullCanvas)
        }
        .onChange(of: fullCanvas) { _, value in
            store.requestPreview(threshold: Int(threshold.rounded()),
                                 padding: Int(padding.rounded()),
                                 scanFullCanvas: value)
        }
    }

    private var sizeSummary: some View {
        let canvasW = Int(store.document.canvasSize.width.rounded())
        let canvasH = Int(store.document.canvasSize.height.rounded())
        let currentCrop = store.document.cropRect
        let currentW = Int((currentCrop?.width ?? store.document.canvasSize.width).rounded())
        let currentH = Int((currentCrop?.height ?? store.document.canvasSize.height).rounded())
        let outputW = store.preview?.outputWidth ?? currentW
        let outputH = store.preview?.outputHeight ?? currentH
        return HStack(spacing: 12) {
            Text(String(format: String(localized: "Canvas %lld × %lld"), canvasW, canvasH))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(String(format: String(localized: "Current export %lld × %lld"), currentW, currentH))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(String(format: String(localized: "Estimated export %lld × %lld"), outputW, outputH))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(appAccent)
                .accessibilityIdentifier("image.trim.outputSize")
            Spacer()
        }
    }

    @ViewBuilder
    private var previewBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            if store.scanning {
                HStack(spacing: 8) {
                    ProgressView(value: store.progress)
                        .controlSize(.small)
                    Text(String(format: String(localized: "Scanning… %lld%%"),
                                Int((store.progress * 100).rounded())))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            if store.stale {
                Text(String(localized: "The document changed while scanning — rescanning…"))
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
            }
            if let code = store.errorCode {
                Text(localizedError(code: code, fallback: store.errorMessage ?? ""))
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("image.trim.error")
            } else if let preview = store.preview {
                switch preview.status {
                case .changed:
                    if let crop = preview.suggestedCrop {
                        Text(String(format: String(localized: "Suggested crop: %lld × %lld at (%lld, %lld)"),
                                    crop.width, crop.height, crop.x, crop.y))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .accessibilityIdentifier("image.trim.suggested")
                    }
                case .unchanged:
                    Text(String(localized: "No transparent edges to trim — the current crop is already tight."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("image.trim.unchanged")
                case .noContent:
                    Text(String(localized: "The scanned area is fully transparent — the canvas is kept unchanged."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("image.trim.noContent")
                }
            } else if !store.scanning && store.errorCode == nil {
                Text(String(localized: "Preparing preview…"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
    }

    private func localizedError(code: String, fallback: String) -> String {
        switch code {
        case "invalid-threshold":
            return String(localized: "Threshold must be between 0 and 254.")
        case "invalid-padding":
            return String(localized: "Padding must be between 0 and 1024 pixels.")
        case "unsupported-animation":
            return String(localized: "Animated documents cannot be trimmed — only the current frame would be scanned.")
        case "too-large":
            return String(localized: "This canvas exceeds the 100 megapixel trim limit.")
        case "stale":
            return String(localized: "The document changed after this preview — run preview again.")
        case "image-unavailable":
            return String(localized: "Could not render the document composite for trimming.")
        default:
            return fallback.isEmpty ? String(localized: "Could not scan transparent edges.") : fallback
        }
    }

    private func apply() {
        guard store.preview != nil else { return }
        let outcome = store.apply(expectedRevision: store.previewRevision,
                                  generation: previewGeneration)
        switch outcome {
        case .failure(let failure):
            store.requestPreview(threshold: Int(threshold.rounded()),
                                 padding: Int(padding.rounded()),
                                 scanFullCanvas: fullCanvas)
            applyNote = localizedError(code: failure.code, fallback: failure.message)
        case .success(let applied):
            if applied.applied {
                applyNote = String(format: String(localized: "Crop set to %lld × %lld (one undo step)."),
                                   applied.outputWidth, applied.outputHeight)
            } else {
                applyNote = String(localized: "No change — the canvas was left untouched.")
            }
        }
    }

    private func close() {
        store.cancelPreview()
        dismiss()
    }

    private var previewGeneration: Int? {
        store.previewGeneration
    }
}
