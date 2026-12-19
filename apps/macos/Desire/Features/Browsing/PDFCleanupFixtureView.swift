import AppKit
import SwiftUI

/// 离屏快照夹具（`pdfcleanup`）：固定 12 页样本的预览计数/警告/选项/结果，
/// 不读用户文件、不发起写操作。
struct PDFCleanupFixtureView: View {
    private let preview: PDFCleanupCore.Preview
    private let verification: PDFCleanupCore.Verification
    private let expected: PDFCleanupCore.Counts
    private let outputName = "proposal-clean.pdf"

    init() {
        let input = PDFCleanupCore.Counts(
            pageCount: 12, scannedPages: 12,
            annotationCounts: ["Highlight": 2, "Link": 1],
            widgetCount: 2, fieldCounts: ["text": 2],
            attachmentCount: 1,
            metadataKeyNames: ["Title", "Author", "Subject", "Keywords", "Creator", "Producer"],
            metadataValueBytes: 512,
            hasOutline: true, hasSignatureFields: true,
            scanLimited: false)
        let output = PDFCleanupCore.expectedPostCounts(input, options: .init())
        preview = PDFCleanupCore.preview(counts: input, options: .init())
        expected = output
        verification = PDFCleanupCore.verify(
            input: input, output: output, options: .init(),
            textLengthInput: 1_200, textLengthOutput: 1_200)
    }

    private var annotationTotal: Int {
        preview.counts.annotationCounts.values.reduce(0, +)
    }

    private var removedMetadataKeys: Int {
        preview.counts.metadataKeyNames.count - expected.metadataKeyNames.count
    }

    private var removedAnnotations: Int {
        let before = preview.counts.annotationCounts.values.reduce(0, +)
        let after = expected.annotationCounts.values.reduce(0, +)
        return before - after
    }

    private var removedAttachments: Int {
        (preview.counts.attachmentCount ?? 0) - (expected.attachmentCount ?? 0)
    }

    private var removedWidgets: Int {
        preview.counts.widgetCount - expected.widgetCount
    }

    private var removedOutline: Int {
        (preview.counts.hasOutline ? 1 : 0) - (expected.hasOutline ? 1 : 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.doc")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Clean Copy"))
                        .font(.headline)
                    Text(verbatim: "proposal.pdf")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Text(String(localized: "Create a new PDF copy with selected metadata, annotations, attachments or outline removed. The source PDF is never modified."))
                .font(.caption)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Preview"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 16) {
                    metric(String(localized: "Pages"), "\(preview.counts.pageCount)")
                    metric(String(localized: "Annotations"), "\(annotationTotal)")
                    metric(String(localized: "Form fields"), "\(preview.counts.widgetCount)")
                    metric(String(localized: "Metadata fields"), "\(preview.counts.metadataKeyNames.count)")
                    metric(String(localized: "Attachments"), "\(preview.counts.attachmentCount ?? 0)")
                    metric(String(localized: "Outline"), preview.counts.hasOutline
                           ? String(localized: "Yes") : String(localized: "No"))
                    metric(String(localized: "Signature fields"), preview.counts.hasSignatureFields
                           ? String(localized: "Yes") : String(localized: "No"))
                }
                ForEach(Array(preview.warnings.enumerated()), id: \.offset) { _, code in
                    Text("⚠ " + PDFCleanupSheet.warningText(code))
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(String(localized: "Options"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Toggle(String(localized: "Remove metadata fields (\(preview.counts.metadataKeyNames.count))"),
                       isOn: .constant(true))
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Toggle(String(localized: "Remove annotations & links (\(annotationTotal))"),
                       isOn: .constant(true))
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Toggle(String(localized: "Remove form fields / widgets (\(preview.counts.widgetCount))"),
                       isOn: .constant(false))
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Toggle(String(localized: "Remove embedded attachments (\(preview.counts.attachmentCount ?? 0))"),
                       isOn: .constant(true))
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Toggle(String(localized: "Remove outline / bookmarks"),
                       isOn: .constant(false))
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Text(String(localized: "Form widgets are preserved unless form fields are removed."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "Result"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(String(localized: "Clean copy saved: \(outputName)"))
                    .font(.caption)
                Text(String(localized: "Removed: \(removedMetadataKeys) metadata · \(removedAnnotations) annotations · \(removedWidgets) widgets · \(removedAttachments) attachments · outline \(removedOutline)"))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(verification.ok
                     ? String(localized: "Verified")
                     : String(localized: "Cleaned copy verification failed."))
                    .font(.caption)
                    .foregroundStyle(verification.ok ? Color.secondary : Color.red)
                ForEach(Array(verification.warnings.enumerated()), id: \.offset) { _, code in
                    Text("⚠ " + PDFCleanupSheet.warningText(code))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
            Spacer(minLength: 0)
            HStack {
                Text(String(localized: "Output will be a new file. Source is never modified."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(String(localized: "Choose Output…")) {}
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("pdf.cleanup.fixture")
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
        }
    }
}
