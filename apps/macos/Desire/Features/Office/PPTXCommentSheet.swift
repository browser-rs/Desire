import SwiftUI

/// 添加 PPTX 批注 sheet（v0.9.27 ⑦-1）：文本 + 作者，默认原地保存
/// （先留 .pptx.bak，写后 unzip -t + 回读校验）。
struct PPTXCommentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let fileURL: URL
    let slideIndex: Int
    let onSaved: (String) -> Void

    @State private var text: String
    @State private var author: String
    @State private var errorText: String?
    @State private var saving = false

    init(fileURL: URL, slideIndex: Int, initialText: String = "",
         initialAuthor: String? = nil, onSaved: @escaping (String) -> Void) {
        self.fileURL = fileURL
        self.slideIndex = slideIndex
        self.onSaved = onSaved
        _text = State(initialValue: initialText)
        _author = State(initialValue: initialAuthor ?? PPTXCommentCore.defaultAuthor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "text.bubble")
                    .foregroundStyle(.secondary)
                Text(String(localized: "Add Comment"))
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                Button(String(localized: "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            Text(String(localized: "Slide \(slideIndex)"))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "Author"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                TextField(String(localized: "Author"), text: $author)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .accessibilityIdentifier("pptx.comments.author")
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "Comment"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .font(.system(size: 12))
                    .frame(height: 110)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                    )
                    .accessibilityIdentifier("pptx.comments.text")
            }
            if let errorText {
                Text(errorText)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(saving ? String(localized: "Saving…") : String(localized: "Save")) {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .disabled(saving)
                .accessibilityIdentifier("pptx.comments.save")
            }
        }
        .padding(16)
        .frame(width: 420)
        .accessibilityIdentifier("pptx.comments.sheet")
    }

    private func save() {
        if let failure = PPTXCommentCore.validate(text: text, author: author) {
            errorText = failure
            return
        }
        saving = true
        errorText = nil
        let source = fileURL
        let slide = slideIndex
        let body = text
        let reviewer = author
        Task { @MainActor in
            let outcome = await Task.detached { () -> Result<PPTXCommentPatcher.Result, Error> in
                Result {
                    try PPTXCommentPatcher.add(from: source, slideIndex: slide,
                                               text: body, author: reviewer,
                                               inPlace: true)
                }
            }.value
            saving = false
            switch outcome {
            case .success(let result):
                let backupName = result.backupPath.map {
                    ($0 as NSString).lastPathComponent
                } ?? ".pptx.bak"
                onSaved(String(localized: "Comment added · backup: \(backupName)"))
                dismiss()
            case .failure(let error):
                errorText = error.localizedDescription
            }
        }
    }
}
