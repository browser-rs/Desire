import SwiftUI

/// PDF 压缩 sheet（v0.9.23 ⑦-2）：选档位 → 另存为新文件。写回/失败提示都经
/// `onCompress` 回调；源文件永不改动。
struct PDFCompressSheet: View {
    var onCompress: (String) -> String?
    @Environment(\.dismiss) private var dismiss

    @State private var presetID = PDFCompressCore.presets.first?.id ?? "raster150"
    @State private var errorText: String?

    var body: some View {
        DesireSheetScaffold(
            icon: "doc.zipper",
            title: String(localized: "Compress PDF"),
            width: 430,
            height: 290,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(localized: "Preset"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Picker(String(localized: "Preset"), selection: $presetID) {
                                ForEach(PDFCompressCore.presets, id: \.id) { preset in
                                    Text(preset.title).tag(preset.id)
                                }
                            }
                            .labelsHidden()
                        }
                    }
                    if let preset = PDFCompressCore.preset(id: presetID), !preset.keepsSearchableText {
                        DesireSheetNotice(
                            kind: .warning,
                            message: String(localized: "Pages are rendered as JPEG images: text is no longer selectable or searchable."))
                    } else {
                        DesireSheetNotice(
                            kind: .info,
                            message: String(localized: "Pages are copied with text and vectors intact; savings are limited."))
                    }
                    Text(String(localized: "The compressed file is saved separately — the source PDF is never modified."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Choose Output…")) { run() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
        )
        .accessibilityIdentifier("pdf.compress.sheet")
    }

    private func run() {
        errorText = nil
        if let failure = onCompress(presetID) {
            errorText = failure
        } else {
            dismiss()
        }
    }
}
