import SwiftUI

/// docx 段落纯文本编辑 sheet（v0.9.4 件 7-1；v0.9.10 ⑦-1 正文+页眉页脚）：
/// 只改文字，保留首个 run 的格式；内容控件/域/修订段落只读并注明原因。
/// 图片、表格、其他 part 原样保留，写前 .bak。
struct DocxParagraphEditorView: View {
    let fileURL: URL
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var parts: [DocxTextPatcher.PartParagraphs] = []
    @State private var edits: [String: String] = [:]
    @State private var errorText: String?

    private var changed: [DocxTextPatcher.PartEdit] {
        parts.flatMap { part in
            part.paragraphs.compactMap { paragraph in
                guard paragraph.editable,
                      let value = edits[key(part, paragraph)],
                      value != paragraph.text else { return nil }
                return DocxTextPatcher.PartEdit(part: part.part,
                                                paragraph: paragraph.index,
                                                text: value)
            }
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
                ForEach(parts, id: \.part) { part in
                    Section(header: Text(part.label)) {
                        ForEach(part.paragraphs, id: \.index) { paragraph in
                            row(paragraph, part: part)
                        }
                    }
                }
            }
            .listStyle(.inset)
        }
        .frame(width: 680, height: 620)
        .onAppear(perform: load)
    }

    private func row(_ paragraph: DocxParagraphCore.Paragraph,
                     part: DocxTextPatcher.PartParagraphs) -> some View {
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
                            get: { edits[key(part, paragraph)] ?? paragraph.text },
                            set: { edits[key(part, paragraph)] = $0 }),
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

    private func key(_ part: DocxTextPatcher.PartParagraphs,
                     _ paragraph: DocxParagraphCore.Paragraph) -> String {
        "\(part.part)|\(paragraph.index)"
    }

    private func load() {
        parts = DocxTextPatcher.parts(in: fileURL) ?? []
        edits = [:]
        if parts.allSatisfy({ $0.paragraphs.isEmpty }) {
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
        guard let applied = DocxTextPatcher.update(file: fileURL, partEdits: list),
              applied > 0 else {
            errorText = String(localized: "Could not update this .docx in place; nothing changed.")
            return
        }
        onSaved()
        dismiss()
    }
}
