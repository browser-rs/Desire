import AppKit
import SwiftUI

/// 离屏快照夹具（`officefullcleanup`，v0.9.44 O-17）：固定 DOCX 全故事区与
/// PPTX 现代线程批注 opt-in 预览/选项/警告；数据在 init 就备好。
struct OfficeFullCleanupFixtureView: View {
    private let docxPreview: OfficeCleanupCore.Preview
    private let pptxPreview: OfficeCleanupCore.Preview

    init() {
        docxPreview = OfficeCleanupCore.Preview(
            kind: "docx", commentCount: 5, modernCommentCount: 0,
            revisionCount: 6, complexRevisionCount: 1,
            macroParts: ["word/vbaProject.bin"], hasSignatures: true,
            capabilities: [
                "removeComments": true, "removeRevisions": true,
                "removeMacros": true, "removeModernComments": false,
            ],
            warnings: ["complex-revisions-present"],
            storyParts: [
                "word/document.xml", "word/endnotes.xml", "word/footer2.xml",
                "word/footnotes.xml", "word/header1.xml",
            ],
            modernCommentParts: [])
        pptxPreview = OfficeCleanupCore.Preview(
            kind: "pptx", commentCount: 1, modernCommentCount: 6,
            revisionCount: 0, complexRevisionCount: 0,
            macroParts: ["ppt/vbaProject.bin"], hasSignatures: true,
            capabilities: [
                "removeComments": true, "removeRevisions": false,
                "removeMacros": true, "removeModernComments": true,
            ],
            warnings: ["modern-comments-present"],
            storyParts: [],
            modernCommentParts: [
                "ppt/comments/modernComment1.xml", "ppt/comments/modernComment2.xml",
            ])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Clean Copy"))
                        .font(.headline)
                    Text(verbatim: "report.docx · deck.pptx")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Divider()
            docxSection
            Divider()
            pptxSection
            Spacer(minLength: 0)
            HStack {
                Text(String(localized: "Output will be a new file. Source is never modified."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(String(localized: "Save Clean Copy")) {}
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("office.fullcleanup.fixture")
    }

    private var docxSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(localized: "DOCX · all stories"))
                .font(.caption.weight(.semibold))
            Text(String(format: String(localized: "Comments: %lld · Tracked changes: %lld (complex: %lld) · Macros: %lld"),
                        docxPreview.commentCount, docxPreview.revisionCount,
                        docxPreview.complexRevisionCount, docxPreview.macroParts.count))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .accessibilityIdentifier("office.fullcleanup.docxCounts")
            Text(String(format: String(localized: "Story parts: %@"),
                        docxPreview.storyParts.joined(separator: ", ")))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("office.fullcleanup.storyParts")
            Text("⚠ " + String(format: String(localized: "%lld complex or nested revision(s) will be kept unchanged."),
                               docxPreview.complexRevisionCount))
                .font(.caption)
                .foregroundStyle(.orange)
            Text("⚠ " + String(localized: "The document contains a digital signature. Cleaning creates a new file and may invalidate the signature."))
                .font(.caption)
                .foregroundStyle(.orange)
            Toggle(String(format: String(localized: "Remove comments (%lld)"), docxPreview.commentCount),
                   isOn: .constant(true))
                .toggleStyle(.checkbox)
                .font(.caption)
            Toggle(String(localized: "Remove tracked changes"), isOn: .constant(true))
                .toggleStyle(.checkbox)
                .font(.caption)
            HStack(spacing: 8) {
                Text(String(localized: "Simple revisions:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker(String(localized: "Revisions"),
                       selection: .constant(OfficeCleanupCore.RevisionsMode.accept)) {
                    Text(String(localized: "Accept")).tag(OfficeCleanupCore.RevisionsMode.accept)
                    Text(String(localized: "Reject")).tag(OfficeCleanupCore.RevisionsMode.reject)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 138)
                Text(String(format: String(localized: "(%lld complex kept)"),
                            docxPreview.complexRevisionCount))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Toggle(String(format: String(localized: "Remove macros (%lld)"), docxPreview.macroParts.count),
                   isOn: .constant(true))
                .toggleStyle(.checkbox)
                .font(.caption)
        }
    }

    private var pptxSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(localized: "PPTX · modern threaded comments"))
                .font(.caption.weight(.semibold))
            Text(String(format: String(localized: "Comments: %lld · Tracked changes: %lld (complex: %lld) · Macros: %lld"),
                        pptxPreview.commentCount, pptxPreview.revisionCount,
                        pptxPreview.complexRevisionCount, pptxPreview.macroParts.count))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .accessibilityIdentifier("office.fullcleanup.pptxCounts")
            Text(String(format: String(localized: "Modern threaded comments: %lld"),
                        pptxPreview.modernCommentCount))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.orange)
            Text(String(format: String(localized: "Modern comment parts: %@"),
                        pptxPreview.modernCommentParts.joined(separator: ", ")))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("office.fullcleanup.modernParts")
            Text("⚠ " + String(localized: "Modern threaded comments require explicit opt-in. Unknown structures stay blocked."))
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("office.fullcleanup.modernWarning")
            Toggle(String(format: String(localized: "Remove comments (%lld)"), pptxPreview.commentCount),
                   isOn: .constant(true))
                .toggleStyle(.checkbox)
                .font(.caption)
            Toggle(String(localized: "Also remove modern threaded comments (opt-in)"),
                   isOn: .constant(true))
                .toggleStyle(.checkbox)
                .font(.caption)
                .accessibilityIdentifier("office.fullcleanup.removeModernComments")
            Toggle(String(format: String(localized: "Remove macros (%lld)"), pptxPreview.macroParts.count),
                   isOn: .constant(true))
                .toggleStyle(.checkbox)
                .font(.caption)
        }
    }
}
