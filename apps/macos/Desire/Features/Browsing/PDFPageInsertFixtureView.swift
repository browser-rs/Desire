import AppKit
import Foundation
import SwiftUI

/// 离屏快照夹具（`pdfpageinsert`）：固定 3 页目标 + 6 页源 PDF 的插入预检
/// （选 1-3,5 共 4 页，插到第 2 页之后 → 共 7 页），不读用户文件、不发起写操作。
struct PDFPageInsertFixtureView: View {
    private let plan: PDFPageInsertCore.Plan
    private let sourceName = "appendix.pdf"

    init() {
        if case .success(let computed) = PDFPageInsertCore.plan(
            targetPageCount: 3, sourcePageCount: 6, spec: "1-3,5", at: 3) {
            plan = computed
        } else {
            plan = PDFPageInsertCore.Plan(
                sourceIndices: [0, 1, 2, 4], targetPageCount: 3,
                sourcePageCount: 6, insertionIndex: 2, resultPageCount: 7)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.doc")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Insert Pages from PDF…"))
                        .font(.headline)
                    Text(String(localized: "\(sourceName) · \(plan.sourcePageCount) pages"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Text(String(localized: "Insert pages from another PDF into the open document. The source PDF is not modified."))
                .font(.caption)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(localized: "Pages"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField(
                        "",
                        text: .constant("1-3,5"),
                        prompt: Text(String(localized: "1-based page ranges, e.g. 1-3,7 (comma separated)")))
                        .textFieldStyle(.roundedBorder)
                    Text(String(localized: "Blank means all pages."))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(localized: "Position"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("", selection: .constant(0)) {
                        Text(String(localized: "After page \(2)"))
                            .tag(0)
                        Text(String(localized: "At end"))
                            .tag(1)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            Text(String(localized: "Will insert \(plan.insertedCount) page(s) → \(plan.resultPageCount) pages total"))
                .font(.caption.weight(.semibold))
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button(String(localized: "Insert Pages")) {}
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("pdf.page.insert.fixture")
    }
}
