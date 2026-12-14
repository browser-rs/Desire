import SwiftUI

/// PDF 压缩 sheet（v0.9.23 ⑦-2）：选档位 → 另存为新文件。写回/失败提示都经
/// `onCompress` 回调；源文件永不改动。
struct PDFCompressSheet: View {
    var onCompress: (String) -> String?
    @Environment(\.dismiss) private var dismiss

    @State private var presetID = PDFCompressCore.presets.first?.id ?? "raster150"
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Compress PDF"))
                .font(.system(size: 13, weight: .semibold))
            Picker(String(localized: "Preset"), selection: $presetID) {
                ForEach(PDFCompressCore.presets, id: \.id) { preset in
                    Text(preset.title).tag(preset.id)
                }
            }
            .labelsHidden()
            if let preset = PDFCompressCore.preset(id: presetID), !preset.keepsSearchableText {
                Text(String(localized: "Pages are rendered as JPEG images: text is no longer selectable or searchable."))
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
            } else {
                Text(String(localized: "Pages are copied with text and vectors intact; savings are limited."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Text(String(localized: "The compressed file is saved separately — the source PDF is never modified."))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            if let errorText {
                Text(errorText)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                Button(String(localized: "Choose Output…")) { run() }
                    .buttonStyle(.borderedProminent)
            }
            .font(.system(size: 12))
        }
        .padding(14)
        .frame(width: 430)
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
