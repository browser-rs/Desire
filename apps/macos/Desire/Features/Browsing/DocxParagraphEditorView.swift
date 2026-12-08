import SwiftUI

/// docx 段落纯文本编辑 sheet（v0.9.4 件 7-1）：只改文字，保留首个 run 的格式；
/// 内容控件/域/修订段落只读并注明原因。图片、表格、页眉原样保留，写前 .bak。
struct DocxParagraphEditorView: View {
    let fileURL: URL
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var paragraphs: [DocxParagraphCore.Paragraph] = []
    @State private var edits: [Int: String] = [:]
    @State private var errorText: String?

    private var changed: [(paragraph: Int, text: String)] {
        paragraphs.compactMap { paragraph in
            guard paragraph.editable,
                  let value = edits[paragraph.index], value != paragraph.text else { return nil }
            return (paragraph.index, value)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "pencil.line")
                    .foregroundStyle(.secondary)
                Text("Edit Paragraphs")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(String(localized: "Cancel")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button(String(localized: "Save")) { save() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(changed.isEmpty)
            }
            .padding(12)
            if let errorText {
                Text(errorText)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
            }
            Divider()
            List {
                ForEach(paragraphs, id: \.index) { paragraph in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("#\(paragraph.index)")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.tertiary)
                            if !paragraph.editable {
                                Text(paragraph.reason ?? String(localized: "Read-only"))
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.orange)
                            }
                        }
                        if paragraph.editable {
                            TextField(String(localized: "Paragraph text"),
                                      text: Binding(
                                        get: { edits[paragraph.index] ?? paragraph.text },
                                        set: { edits[paragraph.index] = $0 }),
                                      axis: .vertical)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                                .lineLimit(1...6)
                        } else {
                            Text(paragraph.text.isEmpty ? "—" : paragraph.text)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .listStyle(.inset)
        }
        .frame(width: 640, height: 560)
        .onAppear(perform: load)
    }

    private func load() {
        paragraphs = DocxTextPatcher.paragraphs(in: fileURL) ?? []
        edits = [:]
        if paragraphs.isEmpty {
            errorText = String(localized: "Could not read this .docx file.")
        }
    }

    private func save() {
        let list = changed
        guard !list.isEmpty else { return }
        let fm = FileManager.default
        let backup = fileURL.deletingPathExtension().appendingPathExtension("docx.bak")
        try? fm.removeItem(at: backup)
        try? fm.copyItem(at: fileURL, to: backup)
        guard let applied = DocxTextPatcher.update(file: fileURL, edits: list), applied > 0 else {
            errorText = String(localized: "Could not update this .docx in place; nothing changed.")
            return
        }
        onSaved()
        dismiss()
    }
}
