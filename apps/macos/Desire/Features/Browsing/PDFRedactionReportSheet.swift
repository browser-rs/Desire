import AppKit
import SwiftUI

/// 涂黑报告上下文（v0.9.32 O-04）：输出文件名 + 独立回读验证报告。
struct PDFRedactionReportContext: Identifiable {
    let id = UUID()
    let outputName: String
    let outputURL: URL?
    let report: PDFRedactionVerifyCore.Report
}

/// 涂黑结果验证报告 Sheet：成功列出验证摘要；失败列出问题码并说明输出已删除、
/// 源文件未改动。报告不含被涂文字。
struct PDFRedactionReportSheet: View {
    let context: PDFRedactionReportContext
    let onReveal: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        DesireSheetScaffold(
            icon: context.report.isVerified ? "checkmark.shield.fill" : "exclamationmark.triangle.fill",
            title: context.report.isVerified
                ? String(localized: "Redacted copy verified")
                : String(localized: "Redaction verification failed"),
            subtitle: context.report.isVerified ? context.outputName : nil,
            accent: context.report.isVerified ? .green : .orange,
            width: 480,
            height: 420,
            showsFooter: false,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if context.report.isVerified {
                        Text(String(localized: "Rasterized pages have no selectable text; unredacted pages kept their text and annotations."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        DesireSectionCard(padding: 10) {
                            summary
                        }
                        Label(context.outputName, systemImage: "doc")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text(String(localized: "The unverified copy was removed. The source file was not changed."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(context.report.issues, id: \.self) { issue in
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text("•")
                                            .font(.system(size: 11))
                                        Text(issueLabel(issue))
                                            .font(.system(size: 11.5))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityIdentifier("pdf.redaction.issue.\(issue.code.rawValue)")
                                }
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        Spacer()
                        if context.report.isVerified {
                            Button(String(localized: "Reveal in Finder")) { onReveal() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .accessibilityIdentifier("pdf.redaction.reveal")
                        }
                        Button(String(localized: "Done")) { dismiss() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier("pdf.redaction.done")
                    }
                }
            },
            footer: { EmptyView() }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf.redaction.report")
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 5) {
            row(String(localized: "Pages"), "\(context.report.outputPages)")
            row(String(localized: "Redacted pages"), "\(context.report.redactedPages.count)")
            row(String(localized: "Checked rectangles"), "\(context.report.checkedRects)")
            row(String(localized: "Pages with text removed"), "\(context.report.textRemovedPages.count)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
        }
    }

    private func issueLabel(_ issue: PDFRedactionVerifyCore.Issue) -> String {
        let text: String
        switch issue.code {
        case .outputUnreadable:
            text = String(localized: "The output PDF could not be reopened.")
        case .pageCountMismatch:
            text = String(localized: "Page count differs from the source.")
        case .pageBoundsChanged:
            text = String(localized: "Page size differs from the source.")
        case .redactedTextExtractable:
            text = String(localized: "A redacted page still has selectable text.")
        case .redactionRectNotDark:
            text = String(localized: "A redaction rectangle is not fully covered in black.")
        case .unredactedTextLost:
            text = String(localized: "An unredacted page lost text.")
        case .unredactedAnnotationLost:
            text = String(localized: "An unredacted page lost annotations.")
        case .outputSameAsSource:
            text = String(localized: "Output must differ from the source.")
        }
        if let page = issue.page {
            return "\(text) · \(String(format: String(localized: "Page %lld"), page))"
        }
        return text
    }
}
