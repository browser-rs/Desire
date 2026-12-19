import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Office 清理副本 Sheet（v0.9.42 O-15）：预览批注/修订/宏，显式选择清理项，
/// 另存新文件；源文档绝不修改。复杂修订与现代 threaded 评论诚实提示。
struct OfficeCleanupSheet: View {
    let path: String
    var onDone: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var info: OfficeCleanupService.PreviewInfo?
    @State private var removeComments = false
    @State private var removeModernComments = false
    @State private var removeTrackedChanges = false
    @State private var revisionsMode: OfficeCleanupCore.RevisionsMode = .accept
    @State private var removeMacros = false
    @State private var busy = false
    @State private var error: String?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Clean Copy"))
                        .font(.headline)
                    Text(URL(fileURLWithPath: path).lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("office.cleanup.close")
            }
            Text(String(localized: "Create a new copy with chosen comments, tracked changes or macros removed. The source document is never modified."))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let info {
                let preview = info.preview
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(format: String(localized: "Comments: %lld · Tracked changes: %lld (complex: %lld) · Macros: %lld"),
                                preview.commentCount, preview.revisionCount,
                                preview.complexRevisionCount, preview.macroParts.count))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .accessibilityIdentifier("office.cleanup.preview")
                    if preview.kind == "docx" && !preview.storyParts.isEmpty {
                        Text(String(format: String(localized: "Story parts: %@"),
                                    preview.storyParts.joined(separator: ", ")))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("office.cleanup.storyParts")
                    }
                    if preview.modernCommentCount > 0 {
                        Text(String(format: String(localized: "Modern threaded comments: %lld"), preview.modernCommentCount))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.orange)
                    }
                    if !preview.modernCommentParts.isEmpty {
                        Text(String(format: String(localized: "Modern comment parts: %@"),
                                    preview.modernCommentParts.joined(separator: ", ")))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("office.cleanup.modernParts")
                    }
                    if !preview.macroParts.isEmpty {
                        Text(String(format: String(localized: "Macro parts: %@"),
                                    preview.macroParts.joined(separator: ", ")))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityIdentifier("office.cleanup.previewBlock")
                let warningRows = warningTexts(preview)
                if !warningRows.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(warningRows.enumerated()), id: \.offset) { _, warning in
                            Text("⚠ " + warning)
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityIdentifier("office.cleanup.warnings")
                }
                Toggle(String(format: String(localized: "Remove comments (%lld)"), preview.commentCount),
                       isOn: $removeComments)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .disabled(busy || !(preview.capabilities["removeComments"] ?? false)
                        || (preview.kind == "pptx" && preview.modernCommentCount > 0
                            && !(preview.capabilities["removeModernComments"] ?? false)))
                    .accessibilityIdentifier("office.cleanup.removeComments")
                if preview.kind == "pptx" && preview.modernCommentCount > 0
                    && (preview.capabilities["removeModernComments"] ?? false) {
                    VStack(alignment: .leading, spacing: 2) {
                        Toggle(String(localized: "Also remove modern threaded comments (opt-in)"),
                               isOn: $removeModernComments)
                            .toggleStyle(.checkbox)
                            .font(.caption)
                            .disabled(busy || !removeComments)
                            .accessibilityIdentifier("office.cleanup.removeModernComments")
                        if removeComments && !removeModernComments {
                            Text(String(localized: "Enable modern threaded comment removal to remove comments."))
                                .font(.caption2)
                                .foregroundStyle(.orange)
                                .accessibilityIdentifier("office.cleanup.modernOptInHint")
                        }
                    }
                }
                Toggle(String(localized: "Remove tracked changes"),
                       isOn: $removeTrackedChanges)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .disabled(busy || !(preview.capabilities["removeRevisions"] ?? false))
                    .accessibilityIdentifier("office.cleanup.removeRevisions")
                if preview.capabilities["removeRevisions"] ?? false {
                    HStack(spacing: 8) {
                        Text(String(localized: "Simple revisions:"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker(String(localized: "Revisions"),
                               selection: $revisionsMode) {
                            Text(String(localized: "Accept")).tag(OfficeCleanupCore.RevisionsMode.accept)
                            Text(String(localized: "Reject")).tag(OfficeCleanupCore.RevisionsMode.reject)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 150)
                        .disabled(busy || !removeTrackedChanges)
                        .accessibilityIdentifier("office.cleanup.revisionsMode")
                        if preview.complexRevisionCount > 0 {
                            Text(String(format: String(localized: "(%lld complex kept)"),
                                        preview.complexRevisionCount))
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
                Toggle(String(format: String(localized: "Remove macros (%lld)"), preview.macroParts.count),
                       isOn: $removeMacros)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .disabled(busy || !(preview.capabilities["removeMacros"] ?? false))
                    .accessibilityIdentifier("office.cleanup.removeMacros")
            } else if error == nil {
                if busy {
                    ProgressView().controlSize(.small)
                } else {
                    Text(String(localized: "No document cleanup preview loaded."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("office.cleanup.error")
            } else if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("office.cleanup.result")
            }
            HStack {
                Text(String(localized: "Output will be a new file. Source is never modified."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(String(localized: "Save Clean Copy")) { chooseOutput() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(busy || !canApplySelection(info?.preview))
                    .accessibilityIdentifier("office.cleanup.save")
            }
        }
        .padding(16)
        .frame(width: 700, height: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("office.cleanup.sheet")
        .task(id: path) { await inspect() }
    }

    private var hasSelection: Bool {
        removeComments || removeTrackedChanges || removeMacros
    }

    private func canApplySelection(_ preview: OfficeCleanupCore.Preview?) -> Bool {
        guard let preview, hasSelection else { return false }
        if preview.kind == "pptx" && preview.modernCommentCount > 0
            && removeComments && !removeModernComments {
            return false
        }
        return true
    }

    private func warningTexts(_ preview: OfficeCleanupCore.Preview) -> [String] {
        var rows: [String] = []
        if preview.modernCommentCount > 0 {
            if preview.kind == "pptx"
                && !(preview.capabilities["removeModernComments"] ?? false) {
                rows.append(String(localized: "Modern threaded comment structure is not recognized; comment removal is blocked."))
            } else if preview.kind == "pptx" {
                rows.append(String(localized: "Modern threaded comments require explicit opt-in. Unknown structures stay blocked."))
            } else {
                rows.append(String(localized: "Modern threaded comments were detected. Comment removal is not supported; other cleanup options can still be used."))
            }
        }
        if preview.complexRevisionCount > 0 {
            rows.append(String(format: String(localized: "%lld complex or nested revision(s) will be kept unchanged."),
                               preview.complexRevisionCount))
        }
        if preview.hasSignatures {
            rows.append(String(localized: "The document contains a digital signature. Cleaning creates a new file and may invalidate the signature."))
        }
        return rows
    }

    private func inspect() async {
        busy = true
        error = nil
        let outcome = await OfficeCleanupService.preview(path: path)
        busy = false
        switch outcome {
        case .success(let value):
            info = value
        case .failure(let failure):
            info = nil
            error = OfficeCleanupService.message(for: failure)
                + " (" + failure.rawValue + ")"
        }
    }

    private func chooseOutput() {
        guard !busy else { return }
        let sourceURL = URL(fileURLWithPath: path)
        let panel = NSSavePanel()
        panel.title = String(localized: "Save Clean Copy")
        panel.nameFieldStringValue = "\(sourceURL.deletingPathExtension().lastPathComponent)-clean.\(sourceURL.pathExtension)"
        panel.isExtensionHidden = false
        if let type = UTType(filenameExtension: sourceURL.pathExtension) {
            panel.allowedContentTypes = [type]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        performApply(output: url, overwrite: false)
    }

    private func performApply(output: URL, overwrite: Bool) {
        guard !busy else { return }
        busy = true
        error = nil
        message = nil
        let options = OfficeCleanupCore.Options(
            removeComments: removeComments,
            revisionsMode: removeTrackedChanges ? revisionsMode : nil,
            removeMacros: removeMacros,
            removeModernComments: removeComments && removeModernComments)
        Task { @MainActor in
            let outcome = await OfficeCleanupService.apply(
                path: path, output: output.path, options: options, overwrite: overwrite)
            busy = false
            switch outcome {
            case .success(let receipt):
                let revisions = receipt.removed.revisionsAccepted + receipt.removed.revisionsRejected
                message = String(format: String(localized: "Saved clean copy · comments %lld · revisions %lld · macros %lld"),
                                 receipt.removed.comments, revisions, receipt.removed.macros)
                    + "\n" + receipt.output
                    + " · " + ByteCountFormatter.string(fromByteCount: Int64(receipt.bytes), countStyle: .file)
                onDone?()
            case .failure(let failure):
                if failure == .outputExists, !overwrite {
                    let alert = NSAlert()
                    alert.messageText = String(localized: "Replace existing file?")
                    alert.informativeText = String(localized: "The output file already exists. Replace it with the cleaned copy?")
                    alert.addButton(withTitle: String(localized: "Replace"))
                    alert.addButton(withTitle: String(localized: "Cancel"))
                    if alert.runModal() == .alertFirstButtonReturn {
                        performApply(output: output, overwrite: true)
                        return
                    }
                } else {
                    error = OfficeCleanupService.message(for: failure)
                        + " (" + failure.rawValue + ")"
                }
            }
        }
    }
}

/// 离屏快照夹具（`officecleanup`）：固定 DOCX 清理预览/选项/警告。
struct OfficeCleanupFixtureView: View {
    private let preview = OfficeCleanupCore.Preview(
        kind: "docx", commentCount: 2, modernCommentCount: 0,
        revisionCount: 1, complexRevisionCount: 1,
        macroParts: ["word/vbaProject.bin"], hasSignatures: true,
        capabilities: ["removeComments": true, "removeRevisions": true, "removeMacros": true],
        warnings: ["complex-revisions-present"])

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Clean Copy"))
                        .font(.headline)
                    Text(verbatim: "report.docx")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Divider()
            Text(String(format: String(localized: "Comments: %lld · Tracked changes: %lld (complex: %lld) · Macros: %lld"),
                        preview.commentCount, preview.revisionCount,
                        preview.complexRevisionCount, preview.macroParts.count))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
            Text("⚠ " + String(format: String(localized: "%lld complex or nested revision(s) will be kept unchanged."),
                               preview.complexRevisionCount))
                .font(.caption)
                .foregroundStyle(.orange)
            Text("⚠ " + String(localized: "The document contains a digital signature. Cleaning creates a new file and may invalidate the signature."))
                .font(.caption)
                .foregroundStyle(.orange)
            Toggle(String(format: String(localized: "Remove comments (%lld)"), preview.commentCount), isOn: .constant(true))
                .toggleStyle(.checkbox)
                .font(.caption)
            Toggle(String(localized: "Remove tracked changes"), isOn: .constant(true))
                .toggleStyle(.checkbox)
                .font(.caption)
            HStack(spacing: 8) {
                Text(String(localized: "Simple revisions:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker(String(localized: "Revisions"), selection: .constant(OfficeCleanupCore.RevisionsMode.accept)) {
                    Text(String(localized: "Accept")).tag(OfficeCleanupCore.RevisionsMode.accept)
                    Text(String(localized: "Reject")).tag(OfficeCleanupCore.RevisionsMode.reject)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 150)
                Text(String(format: String(localized: "(%lld complex kept)"), preview.complexRevisionCount))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Toggle(String(format: String(localized: "Remove macros (%lld)"), preview.macroParts.count), isOn: .constant(true))
                .toggleStyle(.checkbox)
                .font(.caption)
            Text(String(localized: "Output will be a new file. Source is never modified."))
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(String(localized: "Save Clean Copy")) {}
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("office.cleanup.fixture")
    }
}
