import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// PDF 对比审阅 sheet（v0.9.25 ⑦-1）：当前 PDF 作为 A，与另一份 PDF（B）按页
/// 文本对比；左侧页状态列表，右侧行级 diff（删除红/新增绿），可导出 Markdown 报告。
struct PDFCompareSheet: View {
    let aURL: URL
    let bURL: URL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent

    @State private var ignoreWhitespace = true
    @State private var ignoreCase = false
    @State private var report: PDFCompareCore.Report?
    @State private var errorText: String?
    @State private var loading = false
    @State private var selectedPage: Int?
    @State private var savedNote: String?

    private var selected: PDFCompareCore.PageDiff? {
        guard let report, let selectedPage else { return report?.pages.first(where: { $0.status != .same }) }
        return report.pages.first(where: { $0.index == selectedPage })
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            optionsBar
            Divider()
            if loading {
                ProgressView(String(localized: "Comparing…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorText {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                    Text(errorText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(String(localized: "Retry")) { runCompare() }
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let report {
                compareBody(report)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            footer
        }
        .frame(width: 820, height: 560)
        .onAppear { runCompare() }
        .accessibilityIdentifier("pdf.compare.sheet")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.on.doc")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Compare PDFs"))
                    .font(.system(size: 13.5, weight: .semibold))
                Text("A: \(aURL.lastPathComponent)  ·  B: \(bURL.lastPathComponent)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(String(localized: "Done")) { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var optionsBar: some View {
        HStack(spacing: 12) {
            if let report {
                let s = report.summary
                Text(String(localized: "\(s.same) same"))
                    .foregroundStyle(.secondary)
                Text(String(localized: "\(s.changed) changed"))
                    .foregroundStyle(.orange)
                Text(String(localized: "+\(s.added) added"))
                    .foregroundStyle(.green)
                Text(String(localized: "−\(s.removed) removed"))
                    .foregroundStyle(.red)
                Text(String(localized: "lines +\(s.totalAddedLines) / −\(s.totalRemovedLines)"))
                    .foregroundStyle(.secondary)
                if !report.textlessPages.isEmpty {
                    Text(String(localized: "\(report.textlessPages.count) page(s) without text"))
                        .foregroundStyle(.orange)
                        .help(String(localized: "Scanned pages have no text layer — OCR is not applied to comparison"))
                }
                Spacer()
            } else {
                Spacer()
            }
            Toggle(String(localized: "Ignore whitespace"), isOn: $ignoreWhitespace)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .onChange(of: ignoreWhitespace) { _, _ in runCompare() }
            Toggle(String(localized: "Ignore case"), isOn: $ignoreCase)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .onChange(of: ignoreCase) { _, _ in runCompare() }
        }
        .font(.system(size: 10.5, design: .monospaced))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func compareBody(_ report: PDFCompareCore.Report) -> some View {
        HSplitView {
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(report.pages, id: \.index) { page in
                        Button {
                            selectedPage = page.index
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(color(page.status))
                                    .frame(width: 7, height: 7)
                                Text(String(localized: "Page \(page.index)"))
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                Spacer(minLength: 2)
                                Text(statusLabel(page))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                if page.textless {
                                    Image(systemName: "text.badge.xmark")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.orange)
                                        .help(String(localized: "No extractable text"))
                                }
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 5)
                                .fill(selected?.index == page.index
                                      ? appAccent.opacity(0.14)
                                      : Color(nsColor: .controlBackgroundColor).opacity(0.45)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("pdf.compare.page.\(page.index)")
                    }
                }
                .padding(8)
            }
            .frame(minWidth: 150, idealWidth: 170, maxWidth: 210)

            if let page = selected {
                pageDetail(page)
                    .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text(String(localized: "Select a page to view its diff."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func pageDetail(_ page: PDFCompareCore.PageDiff) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(String(localized: "Page \(page.index) — \(statusLabel(page))"))
                    .font(.system(size: 11.5, weight: .semibold))
                Text(String(localized: "+\(page.added) −\(page.removed)"))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                if page.truncated {
                    Text(String(localized: "truncated"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            Divider()
            if page.status == .same {
                Text(page.textless
                     ? String(localized: "Same (no extractable text on this page).")
                     : String(localized: "No text differences on this page."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if page.lines.isEmpty {
                Text(String(localized: "No line differences (textless page)."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView([.vertical, .horizontal]) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(page.lines.enumerated()), id: \.offset) { _, line in
                            diffRow(line)
                        }
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func diffRow(_ line: PDFCompareCore.DiffLine) -> some View {
        let bg: Color = line.kind == .insert ? Color.green.opacity(0.14)
            : (line.kind == .delete ? Color.red.opacity(0.14) : .clear)
        let mark: String = line.kind == .insert ? "+" : (line.kind == .delete ? "-" : " ")
        return HStack(alignment: .top, spacing: 6) {
            Text(mark).frame(width: 10)
            Text(line.oldLine.map(String.init) ?? "").frame(width: 34, alignment: .trailing)
            Text(line.newLine.map(String.init) ?? "").frame(width: 34, alignment: .trailing)
            Text(line.text).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 10.5, design: .monospaced))
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
        .background(bg)
        .textSelection(.enabled)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let savedNote {
                Text(savedNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(String(localized: "Copy Summary")) {
                guard let report else { return }
                let s = report.summary
                let text = "A: \(aURL.lastPathComponent)\nB: \(bURL.lastPathComponent)\n"
                    + "\(s.same) same, \(s.changed) changed, +\(s.added) added, -\(s.removed) removed; "
                    + "+\(s.totalAddedLines) / -\(s.totalRemovedLines) lines"
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                savedNote = String(localized: "Summary copied.")
            }
            .disabled(report == nil)
            Button(String(localized: "Export Markdown Report…")) { exportReport() }
                .disabled(report == nil)
                .accessibilityIdentifier("pdf.compare.export")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func statusLabel(_ page: PDFCompareCore.PageDiff) -> String {
        switch page.status {
        case .same: String(localized: "same")
        case .changed: String(localized: "changed")
        case .added: String(localized: "added")
        case .removed: String(localized: "removed")
        }
    }

    private func color(_ status: PDFCompareCore.Status) -> Color {
        switch status {
        case .same: .secondary.opacity(0.5)
        case .changed: .orange
        case .added: .green
        case .removed: .red
        }
    }

    private func runCompare() {
        loading = true
        errorText = nil
        let options = PDFCompareCore.Options(ignoreWhitespace: ignoreWhitespace,
                                             ignoreCase: ignoreCase)
        Task { @MainActor in
            let result = await PDFCompareService.compare(aURL: aURL, bURL: bURL, options: options)
            loading = false
            switch result {
            case .success(let rep):
                report = rep
                if selectedPage == nil {
                    selectedPage = rep.pages.first(where: { $0.status != .same })?.index
                }
            case .failure(let failure):
                errorText = failure.localizedDescription
            }
        }
    }

    private func exportReport() {
        guard let report else { return }
        let panel = NSSavePanel()
        panel.title = String(localized: "Export Compare Report")
        panel.nameFieldStringValue = "\(aURL.deletingPathExtension().lastPathComponent)-vs-\(bURL.deletingPathExtension().lastPathComponent).md"
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let markdown = PDFCompareCore.reportMarkdown(report,
                                                     titleA: aURL.lastPathComponent,
                                                     titleB: bURL.lastPathComponent)
        do {
            try markdown.write(to: url, atomically: true, encoding: .utf8)
            savedNote = String(localized: "Report saved → \(url.lastPathComponent)")
        } catch {
            savedNote = String(localized: "Export failed: \(error.localizedDescription)")
        }
    }
}
