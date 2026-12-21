import AppKit
import SwiftUI
import UniformTypeIdentifiers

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
    @State private var sourceSnapshot: OfficeSourceSnapshot?
    @State private var conflictStamp: OfficeSourceVersionCore.Stamp?
    @State private var showConflict = false

    init(fileURL: URL, slideIndex: Int, initialText: String = "",
         initialAuthor: String? = nil, onSaved: @escaping (String) -> Void) {
        self.fileURL = fileURL
        self.slideIndex = slideIndex
        self.onSaved = onSaved
        _text = State(initialValue: initialText)
        _author = State(initialValue: initialAuthor ?? PPTXCommentCore.defaultAuthor)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "text.bubble",
            title: String(localized: "Add Comment"),
            subtitle: String(localized: "Slide \(slideIndex)"),
            width: 420,
            height: 360,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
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
                                    .frame(height: 120)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                                    )
                                    .accessibilityIdentifier("pptx.comments.text")
                            }
                        }
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(saving ? String(localized: "Saving…") : String(localized: "Save")) {
                        save()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(saving)
                    .accessibilityIdentifier("pptx.comments.save")
                }
            }
        )
        .accessibilityIdentifier("pptx.comments.sheet")
        .onAppear {
            if sourceSnapshot == nil {
                sourceSnapshot = OfficeSourceSnapshot(sourceURL: fileURL)
            }
        }
        .sheet(isPresented: $showConflict) {
            if let snapshot = sourceSnapshot {
                OfficeSourceConflictSheet(
                    fileName: fileURL.lastPathComponent,
                    opened: snapshot.stamp,
                    current: conflictStamp,
                    onReload: {
                        showConflict = false
                        dismiss()
                    },
                    onSaveCopy: {
                        showConflict = false
                        saveCopy()
                    },
                    onCancel: { showConflict = false })
            }
        }
    }

    private func sourceStillMatches() -> Bool {
        if sourceSnapshot == nil {
            sourceSnapshot = OfficeSourceSnapshot(sourceURL: fileURL)
        }
        guard let snapshot = sourceSnapshot else {
            errorText = String(localized: "Could not read this .pptx file.")
            return false
        }
        switch snapshot.currentCheck() {
        case .match:
            return true
        case .changed(_, let current):
            conflictStamp = current
            showConflict = true
            return false
        case .missing:
            errorText = String(localized: "The source file no longer exists.")
            return false
        case .unreadable:
            errorText = String(localized: "The source file could not be read.")
            return false
        }
    }

    private func save() {
        if let failure = PPTXCommentCore.validate(text: text, author: author) {
            errorText = failure
            return
        }
        guard sourceStillMatches() else { return }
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

    private func saveCopy() {
        if let failure = PPTXCommentCore.validate(text: text, author: author) {
            errorText = failure
            return
        }
        guard let snapshot = sourceSnapshot else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileURL.deletingPathExtension().lastPathComponent
            + "-copy." + fileURL.pathExtension
        panel.allowedContentTypes = [UTType(filenameExtension: fileURL.pathExtension) ?? .data]
        guard panel.runModal() == .OK, let output = panel.url else { return }
        let slide = slideIndex
        let body = text
        let reviewer = author
        let ok = snapshot.saveCopy(to: output) { work in
            (try? PPTXCommentPatcher.add(from: work, slideIndex: slide,
                                         text: body, author: reviewer,
                                         inPlace: true)) != nil
        }
        if ok {
            onSaved(String(localized: "Comment added · backup: .pptx.bak"))
            dismiss()
        } else {
            errorText = String(localized: "Could not save a copy.")
        }
    }
}
