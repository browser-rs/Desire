import Foundation
import SwiftUI

/// DOCX 修订/批注面板（v0.9.13 ⑦-1）。
/// 修订可接受/拒绝（简单、非嵌套）；批注只读。写前 `.bak`。
struct DocxRevisionPanel: View {
    let fileURL: URL
    let onApplied: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var revisions: [DocxRevision] = []
    @State private var comments: [DocxComment] = []
    @State private var selected = Set<String>()
    @State private var errorText: String?
    @State private var newCommentParagraph = "1"
    @State private var newCommentText = ""
    @State private var ownCommentIDs = Set<String>()
    @State private var replyingTo: String?
    @State private var replyText = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "pencil.and.list.clipboard")
                    .foregroundStyle(.secondary)
                Text("Tracked Changes")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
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
                Section(String(localized: "Add Comment")) {
                    HStack(spacing: 8) {
                        TextField(String(localized: "Paragraph"), text: $newCommentParagraph)
                            .frame(width: 80)
                            .textFieldStyle(.roundedBorder)
                        TextField(String(localized: "Comment"), text: $newCommentText)
                            .textFieldStyle(.roundedBorder)
                        Button(String(localized: "Add")) { addComment() }
                            .controlSize(.small)
                            .disabled(newCommentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Text(String(localized: "Paragraph number starts at 1 (see the document outline)."))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                if revisions.isEmpty {
                    Text("No tracked changes in the body.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                ForEach(revisions) { revision in
                    HStack(alignment: .top, spacing: 8) {
                        Button {
                            if selected.contains(revision.id) { selected.remove(revision.id) }
                            else { selected.insert(revision.id) }
                        } label: {
                            Image(systemName: selected.contains(revision.id)
                                  ? "checkmark.square.fill" : "square")
                        }
                        .buttonStyle(.plain)
                        .disabled(!revision.isSimple)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(revision.kind == .insertion
                                     ? String(localized: "Inserted")
                                     : String(localized: "Deleted"))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(revision.kind == .insertion ? .green : .red)
                                if !revision.author.isEmpty {
                                    Text(revision.author)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                                if !revision.date.isEmpty {
                                    Text(revision.date)
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                if !revision.isSimple {
                                    Text("Complex · read-only")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.orange)
                                }
                            }
                            Text(revision.text.isEmpty ? "—" : revision.text)
                                .font(.system(size: 12))
                                .lineLimit(3)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                if !comments.isEmpty {
                    Section(String(localized: "Comments")) {
                        ForEach(comments.filter { $0.parentID == nil }) { comment in
                            VStack(alignment: .leading, spacing: 5) {
                                commentRow(comment)
                                ForEach(comments.filter { $0.parentID == comment.id }) { reply in
                                    HStack(spacing: 6) {
                                        Rectangle()
                                            .fill(Color.secondary.opacity(0.25))
                                            .frame(width: 2)
                                        commentRow(reply)
                                    }
                                    .padding(.leading, 10)
                                }
                                if replyingTo == comment.id {
                                    HStack(spacing: 6) {
                                        TextField(String(localized: "Reply"), text: $replyText)
                                            .textFieldStyle(.roundedBorder)
                                        Button(String(localized: "Send")) {
                                            addReply(to: comment.id)
                                        }
                                        .controlSize(.small)
                                        .disabled(replyText.trimmingCharacters(
                                            in: .whitespacesAndNewlines).isEmpty)
                                    }
                                    .padding(.leading, 10)
                                } else {
                                    Button(String(localized: "Reply")) {
                                        replyingTo = comment.id
                                        replyText = ""
                                    }
                                    .font(.system(size: 10))
                                    .buttonStyle(.link)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.inset)
            Divider()
            HStack(spacing: 8) {
                Button(String(localized: "Accept Selected")) { apply(.accept, ids: Array(selected)) }
                    .disabled(selected.isEmpty)
                    .controlSize(.small)
                Button(String(localized: "Reject Selected")) { apply(.reject, ids: Array(selected)) }
                    .disabled(selected.isEmpty)
                    .controlSize(.small)
                Spacer()
                Button(String(localized: "Accept All")) { apply(.accept, ids: nil) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(revisions.allSatisfy { !$0.isSimple })
                Button(String(localized: "Reject All")) { apply(.reject, ids: nil) }
                    .controlSize(.small)
                    .disabled(revisions.allSatisfy { !$0.isSimple })
            }
            .padding(12)
        }
        .frame(width: 640, height: 560)
        .onAppear(perform: load)
    }

    private func load() {
        revisions = DocxTextPatcher.revisions(in: fileURL)
        comments = DocxTextPatcher.comments(in: fileURL)
        selected = Set(revisions.filter(\.isSimple).map(\.id))
    }

    private func commentRow(_ comment: DocxComment) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(comment.author.isEmpty ? "—" : comment.author)
                    .font(.system(size: 10, weight: .semibold))
                if let paragraph = comment.paragraphIndex {
                    Text("¶ \(paragraph + 1)")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
            Text(comment.text)
                .font(.system(size: 12))
                .lineLimit(4)
            if ownCommentIDs.contains(comment.id) {
                Button(String(localized: "Delete")) { deleteComment(comment.id) }
                    .font(.system(size: 10))
                    .buttonStyle(.link)
            }
        }
    }

    private func addReply(to commentID: String) {
        guard let numeric = Int(commentID) else { return }
        let text = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        errorText = nil
        writeBackup()
        switch DocxTextPatcher.addReply(file: fileURL, commentID: numeric,
                                         author: NSFullUserName(), text: text) {
        case .success(let result):
            ownCommentIDs.insert(String(result.id))
            replyingTo = nil
            replyText = ""
            load()
        case .failure(let error):
            errorText = error.localizedDescription
        }
    }

    private func addComment() {
        // 界面统一 1 起（段落编辑器显示 #N）；桥保持 0 起（v0.9.19 F12）。
        guard let paragraph = Int(newCommentParagraph.trimmingCharacters(in: .whitespaces)),
              paragraph >= 1 else {
            errorText = String(localized: "Paragraph must be a 1-based number.")
            return
        }
        let text = newCommentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        errorText = nil
        writeBackup()
        switch DocxTextPatcher.addComment(file: fileURL, paragraphIndex: paragraph - 1,
                                          author: NSFullUserName(), text: text) {
        case .success(let result):
            ownCommentIDs.insert(String(result.id))
            newCommentText = ""
            load()
        case .failure(let error):
            errorText = error.localizedDescription
        }
    }

    private func deleteComment(_ id: String) {
        guard let numeric = Int(id) else { return }
        errorText = nil
        writeBackup()
        switch DocxTextPatcher.deleteComment(file: fileURL, id: numeric) {
        case .success:
            ownCommentIDs.remove(id)
            load()
        case .failure(let error):
            errorText = error.localizedDescription
        }
    }

    private func writeBackup() {
        let backup = fileURL.deletingPathExtension().appendingPathExtension("docx.bak")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.copyItem(at: fileURL, to: backup)
    }

    private func apply(_ action: DocxTextPatcher.RevisionAction, ids: [String]?) {
        errorText = nil
        let backup = fileURL.appendingPathExtension("bak")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.copyItem(at: fileURL, to: backup)
        switch DocxTextPatcher.editRevisions(file: fileURL, action: action, ids: ids) {
        case .success(let result):
            if result.applied == 0 {
                errorText = String(localized: "Nothing was changed.")
                return
            }
            onApplied()
            dismiss()
        case .failure(let error):
            errorText = error.localizedDescription
        }
    }
}
