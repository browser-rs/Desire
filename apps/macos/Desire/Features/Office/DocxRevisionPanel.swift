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
                    Section(String(localized: "Comments (read-only)")) {
                        ForEach(comments) { comment in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(comment.author.isEmpty ? "—" : comment.author)
                                        .font(.system(size: 10, weight: .semibold))
                                    if let paragraph = comment.paragraphIndex {
                                        Text("¶ \(paragraph)")
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                Text(comment.text)
                                    .font(.system(size: 12))
                                    .lineLimit(4)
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
