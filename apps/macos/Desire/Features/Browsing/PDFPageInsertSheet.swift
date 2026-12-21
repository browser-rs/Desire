import AppKit
import Foundation
import SwiftUI

/// PDF 工作台插入页面 Sheet（v0.9.45 O-18）：选本地 PDF 后输入页码范围与插入位置，
/// 实时预检选页数/结果页数；确认只修改工作台内存文档（源 PDF 不动），撤销走现有 ⌘Z。
struct PDFPageInsertSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var model: PDFWorkbenchModel
    private let sourceURL: URL
    private let clickedPageIndex: Int

    @State private var rangeText = ""
    @State private var position: Position = .afterClickedPage
    @State private var plan: PDFPageInsertCore.Plan?
    @State private var errorMessage: String?
    @State private var busy = false

    private enum Position: Hashable {
        case afterClickedPage
        case atEnd
    }

    init(model: PDFWorkbenchModel, sourceURL: URL, clickedPageIndex: Int) {
        _model = ObservedObject(wrappedValue: model)
        self.sourceURL = sourceURL
        self.clickedPageIndex = clickedPageIndex
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "doc.on.doc",
            title: String(localized: "Insert Pages from PDF…"),
            subtitle: headerSubtitle,
            width: 560,
            height: 360,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .disabled(busy)
                    .accessibilityIdentifier("pdf.page.insert.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Insert pages from another PDF into the open document. The source PDF is not modified."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    formBlock
                    previewBlock
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(busy)
                        .accessibilityIdentifier("pdf.page.insert.cancel")
                    Button(String(localized: "Insert Pages")) { applyInsert() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                        .disabled(busy || plan == nil)
                        .accessibilityIdentifier("pdf.page.insert.apply")
                }
            }
        )
        .accessibilityIdentifier("pdf.page.insert.sheet")
        .task(id: previewKey) {
            if !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
            }
            guard !Task.isCancelled else { return }
            refreshPreview()
        }
        .onChange(of: model.pageCount) { _, _ in
            refreshPreview()
        }
    }

    // MARK: - 分区

    private var headerSubtitle: String {
        if let plan {
            return String(localized: "\(sourceURL.lastPathComponent) · \(plan.sourcePageCount) pages")
        }
        return sourceURL.lastPathComponent
    }

    private var formBlock: some View {
        DesireSectionCard(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(localized: "Pages"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField(
                        "",
                        text: $rangeText,
                        prompt: Text(String(localized: "1-based page ranges, e.g. 1-3,7 (comma separated)")))
                        .textFieldStyle(.roundedBorder)
                        .disabled(busy)
                        .accessibilityIdentifier("pdf.page.insert.range")
                    Text(String(localized: "Blank means all pages."))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(localized: "Position"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $position) {
                        Text(String(localized: "After page \(afterPageNumber)"))
                            .tag(Position.afterClickedPage)
                        Text(String(localized: "At end"))
                            .tag(Position.atEnd)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .disabled(busy)
                    .accessibilityIdentifier("pdf.page.insert.position")
                }
            }
        }
    }

    @ViewBuilder
    private var previewBlock: some View {
        if let plan {
            Text(String(localized: "Will insert \(plan.insertedCount) page(s) → \(plan.resultPageCount) pages total"))
                .font(.caption.weight(.semibold))
                .accessibilityIdentifier("pdf.page.insert.preview")
        } else if let errorMessage {
            Text(errorMessage)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("pdf.page.insert.error")
        }
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button(String(localized: "Cancel")) { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(busy)
                .accessibilityIdentifier("pdf.page.insert.cancel")
            Button(String(localized: "Insert Pages")) { applyInsert() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.defaultAction)
                .disabled(busy || plan == nil)
                .accessibilityIdentifier("pdf.page.insert.apply")
        }
    }

    // MARK: - 计算 / 动作

    private var afterPageNumber: Int {
        min(max(clickedPageIndex + 1, 1), max(model.pageCount, 1))
    }

    /// 1-based 插入槽位：After clicked page = clicked+2（即第 clicked 页之后），At end = pageCount+1。
    private var insertionAt: Int {
        switch position {
        case .afterClickedPage:
            return min(clickedPageIndex + 2, model.pageCount + 1)
        case .atEnd:
            return model.pageCount + 1
        }
    }

    private var normalizedSpec: String? {
        let trimmed = rangeText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var previewKey: String {
        "\(rangeText)|\(position)|\(model.pageCount)|\(clickedPageIndex)"
    }

    private func refreshPreview() {
        switch PDFPageInsertService.plan(
            sourcePath: sourceURL.path, spec: normalizedSpec, at: insertionAt) {
        case .success(let info):
            plan = info.plan
            errorMessage = nil
        case .failure(let failure):
            plan = nil
            errorMessage = Self.message(for: failure)
        }
    }

    private func applyInsert() {
        guard !busy, plan != nil else { return }
        busy = true
        let result = PDFPageInsertService.apply(
            sourcePath: sourceURL.path, spec: normalizedSpec, at: insertionAt, save: false)
        busy = false
        switch result {
        case .success:
            dismiss()
        case .failure(let failure):
            errorMessage = Self.message(for: failure)
            plan = nil
        }
    }

    static func message(for failure: PDFPageInsertService.Failure) -> String {
        switch failure {
        case .invalidRange, .invalidIndex:
            return String(localized: "Invalid page range.")
        case .tooManyPages:
            return String(localized: "Select at most \(PDFPageInsertCore.maxSelectedPages) pages")
        case .resultTooLarge:
            return String(localized: "The resulting PDF would exceed \(PDFPageInsertCore.maxPagesPerDocument) pages")
        case .encryptedOrLocked:
            return String(localized: "This PDF is password-protected")
        case .sameSource:
            return String(localized: "Choose a PDF other than the open document")
        case .tooLarge:
            return String(localized: "The selected PDF is too large (maximum 100 MB)")
        case .notFound, .unsupportedType, .invalidInput, .noOpenPDF:
            return String(localized: "Could not read the selected PDF")
        case .noTargetFile, .writeFailed, .verificationFailed, .noUndo:
            return String(localized: "Could not insert pages")
        }
    }
}
