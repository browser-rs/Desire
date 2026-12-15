import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// PDF 对比审阅 sheet（v0.9.25 ⑦-1；v0.9.28 ⑦-1 加页面渲染视觉对比）：
/// 当前 PDF 作为 A，与另一份 PDF（B）按页比较；左侧页状态列表，右侧文本 diff 或
/// 视觉差异（A/B/并排/覆盖 + 差异框），可导出 Markdown 报告。
struct PDFCompareSheet: View {
    let aURL: URL
    let bURL: URL
    private let initialReport: PDFCompareCore.Report?
    private let initialVisualReport: PDFVisualDiffCore.Report?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent

    @State private var ignoreWhitespace = true
    @State private var ignoreCase = false
    @State private var visualEnabled = true
    @State private var report: PDFCompareCore.Report?
    @State private var visualReport: PDFVisualDiffCore.Report?
    @State private var visualError: String?
    @State private var visualLoading = false
    @State private var errorText: String?
    @State private var loading = false
    @State private var selectedPage: Int?
    @State private var savedNote: String?
    @State private var detailMode: DetailMode = .text
    @State private var visualMode: VisualMode = .overlay
    @State private var overlayOpacity: Double = 0.5
    @State private var preview: PDFVisualDiffService.Preview?
    @State private var previewLoading = false
    @State private var compareGeneration = 0

    enum DetailMode: String {
        case text, visual
    }

    enum VisualMode: String {
        case a, b, sideBySide, overlay
    }

    init(aURL: URL, bURL: URL,
         initialReport: PDFCompareCore.Report? = nil,
         initialVisualReport: PDFVisualDiffCore.Report? = nil) {
        self.aURL = aURL
        self.bURL = bURL
        self.initialReport = initialReport
        self.initialVisualReport = initialVisualReport
        _report = State(initialValue: initialReport)
        _visualReport = State(initialValue: initialVisualReport)
        _loading = State(initialValue: initialReport == nil)
        _visualLoading = State(initialValue: initialVisualReport == nil && initialReport == nil)
        _detailMode = State(initialValue: initialVisualReport != nil ? .visual : .text)
        let firstPage = initialReport?.pages.first(where: { $0.status != .same })?.index
            ?? initialVisualReport?.pages.first(where: { $0.status != .same })?.index
        _selectedPage = State(initialValue: firstPage)
    }

    private var selected: PDFCompareCore.PageDiff? {
        guard let report, let selectedPage else { return report?.pages.first(where: { $0.status != .same }) }
        return report.pages.first(where: { $0.index == selectedPage })
    }

    private var visualSelection: PDFVisualDiffCore.PageVisual? {
        guard let visualReport else { return nil }
        if let selectedPage {
            return visualReport.pages.first(where: { $0.index == selectedPage })
        }
        return visualReport.pages.first(where: { $0.status != .same })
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
        .frame(width: 880, height: 620)
        .onAppear {
            if initialReport == nil { runCompare() }
        }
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
        HStack(spacing: 10) {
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
            }
            if let visualReport {
                let changed = visualReport.summary.changed + visualReport.summary.added
                    + visualReport.summary.removed
                Text(String(format: String(localized: "Visual changed pages: %lld"), changed))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("pdf.compare.visualSummary")
            }
            Spacer()
            Toggle(String(localized: "Visual compare"), isOn: $visualEnabled)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .accessibilityIdentifier("pdf.compare.visualToggle")
                .onChange(of: visualEnabled) { _, enabled in
                    if !enabled { detailMode = .text }
                    runCompare()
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
                                if visualEnabled, let vp = visualPage(page.index),
                                   vp.status != .same {
                                    Text(visualStatusLabel(vp.status))
                                        .font(.system(size: 8.5, design: .monospaced))
                                        .foregroundStyle(visualColor(vp.status))
                                        .help(String(format: "%.2f%% changed", vp.changedFraction * 100))
                                }
                                Text(statusLabel(page))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                if page.textless {
                                    Image(systemName: "text.badge.xmark")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.orange)
                                        .help(String(localized: "No extractable text"))
                                }
                                if visualEnabled && visualLoading {
                                    ProgressView().controlSize(.mini)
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
            .frame(minWidth: 180, idealWidth: 210, maxWidth: 250)

            if let page = selected {
                pageDetail(page)
                    .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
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
                if visualEnabled || visualReport != nil {
                    Picker("", selection: $detailMode) {
                        Text(String(localized: "Text diff")).tag(DetailMode.text)
                        Text(String(localized: "Visual diff")).tag(DetailMode.visual)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 180)
                    .accessibilityIdentifier("pdf.compare.detailMode")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            Divider()
            if detailMode == .visual && visualEnabled {
                visualPageDetail(page)
            } else {
                textDiffBody(page)
            }
        }
    }

    @ViewBuilder
    private func textDiffBody(_ page: PDFCompareCore.PageDiff) -> some View {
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

    @ViewBuilder
    private func visualPageDetail(_ page: PDFCompareCore.PageDiff) -> some View {
        if visualLoading {
            ProgressView(String(localized: "Rendering visual comparison…"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let visualError {
            Text(visualError)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let vp = visualPage(page.index) {
            if vp.status == .skipped {
                Text(String(localized: "skipped"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if vp.status == .unavailable {
                Text(String(localized: "unavailable"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                visualDetailBody(vp)
                    .task(id: "\(page.index)-\(visualReport != nil)-\(visualEnabled)") {
                        await loadPreview(pageIndex: page.index)
                    }
            }
        } else if visualEnabled {
            ProgressView(String(localized: "Rendering visual comparison…"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text(String(localized: "No visual differences"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func visualDetailBody(_ vp: PDFVisualDiffCore.PageVisual) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                visualModeButton(String(localized: "A"), mode: .a,
                                 id: "pdf.compare.aMode")
                visualModeButton(String(localized: "B"), mode: .b,
                                 id: "pdf.compare.bMode")
                visualModeButton(String(localized: "Side by side"), mode: .sideBySide,
                                 id: "pdf.compare.sideBySideMode")
                visualModeButton(String(localized: "Overlay"), mode: .overlay,
                                 id: "pdf.compare.overlayMode")
                if visualMode == .overlay {
                    Slider(value: $overlayOpacity, in: 0...1)
                        .frame(width: 110)
                        .controlSize(.mini)
                        .accessibilityIdentifier("pdf.compare.overlaySlider")
                        .help(String(localized: "Overlay opacity"))
                    Text("\(Int((overlayOpacity * 100).rounded()))%")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
                Spacer()
                if vp.status == .changed {
                    Text(String(format: "%.2f%% changed", vp.changedFraction * 100))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.orange)
                } else {
                    Text(visualStatusLabel(vp.status))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(visualColor(vp.status))
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)

            if previewLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if preview == nil {
                Text(String(localized: "No preview"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let preview {
                visualCanvas(preview, pageVisual: vp)
            }
        }
    }

    private func visualModeButton(_ title: String, mode: VisualMode, id: String) -> some View {
        Button(title) { visualMode = mode }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .tint(visualMode == mode ? appAccent : nil)
            .accessibilityIdentifier(id)
    }

    private func visualCanvas(_ preview: PDFVisualDiffService.Preview,
                              pageVisual: PDFVisualDiffCore.PageVisual) -> some View {
        let aImage = preview.aPNG.flatMap(NSImage.init(data:))
        let bImage = preview.bPNG.flatMap(NSImage.init(data:))
        return GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack(alignment: .topLeading) {
                switch visualMode {
                case .a:
                    if let aImage {
                        Image(nsImage: aImage).resizable().interpolation(.medium)
                            .frame(width: side, height: side)
                    } else {
                        placeholderImage
                    }
                case .b:
                    if let bImage {
                        Image(nsImage: bImage).resizable().interpolation(.medium)
                            .frame(width: side, height: side)
                    } else {
                        placeholderImage
                    }
                case .sideBySide:
                    HStack(spacing: 4) {
                        if let aImage {
                            Image(nsImage: aImage).resizable().interpolation(.medium)
                                .scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else { placeholderImage }
                        if let bImage {
                            Image(nsImage: bImage).resizable().interpolation(.medium)
                                .scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else { placeholderImage }
                    }
                    .frame(width: side, height: side)
                case .overlay:
                    ZStack(alignment: .topLeading) {
                        if let aImage {
                            Image(nsImage: aImage).resizable().interpolation(.medium)
                                .frame(width: side, height: side)
                        } else { placeholderImage }
                        if let bImage {
                            Image(nsImage: bImage).resizable().interpolation(.medium)
                                .frame(width: side, height: side)
                                .opacity(overlayOpacity)
                        }
                        if pageVisual.status == .changed {
                            ForEach(Array(pageVisual.boxes.enumerated()), id: \.offset) { _, box in
                                Rectangle()
                                    .stroke(Color.orange, lineWidth: 1.5)
                                    .background(Color.orange.opacity(0.12))
                                    .frame(width: max(1, CGFloat(box.width) * side),
                                           height: max(1, CGFloat(box.height) * side))
                                    .offset(x: CGFloat(box.x) * side,
                                            y: CGFloat(box.y) * side)
                            }
                        }
                    }
                    if pageVisual.status == .same {
                        Text(String(localized: "No visual differences"))
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.black.opacity(0.65)))
                            .foregroundStyle(.white)
                            .position(x: side / 2, y: side - 18)
                    }
                }
            }
            .frame(width: side, height: side)
            .clipped()
            .background(Color.white)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private var placeholderImage: some View {
        Text(String(localized: "No preview"))
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(width: 240, height: 160)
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
                var text = "A: \(aURL.lastPathComponent)\nB: \(bURL.lastPathComponent)\n"
                    + "\(s.same) same, \(s.changed) changed, +\(s.added) added, -\(s.removed) removed; "
                    + "+\(s.totalAddedLines) / -\(s.totalRemovedLines) lines"
                if let visualReport {
                    let vs = visualReport.summary
                    text += "\nVisual: \(vs.same) same, \(vs.changed) changed, +\(vs.added) added, -\(vs.removed) removed, \(vs.unavailable) unavailable, \(vs.skipped) skipped"
                }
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

    private func visualPage(_ index: Int) -> PDFVisualDiffCore.PageVisual? {
        visualReport?.pages.first(where: { $0.index == index })
    }

    private func statusLabel(_ page: PDFCompareCore.PageDiff) -> String {
        switch page.status {
        case .same: String(localized: "same")
        case .changed: String(localized: "changed")
        case .added: String(localized: "added")
        case .removed: String(localized: "removed")
        }
    }

    private func visualStatusLabel(_ status: PDFVisualDiffCore.Status) -> String {
        switch status {
        case .same: String(localized: "same")
        case .changed: String(localized: "changed")
        case .added: String(localized: "added")
        case .removed: String(localized: "removed")
        case .unavailable: String(localized: "unavailable")
        case .skipped: String(localized: "skipped")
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

    private func visualColor(_ status: PDFVisualDiffCore.Status) -> Color {
        switch status {
        case .same: .secondary.opacity(0.5)
        case .changed: .orange
        case .added: .green
        case .removed: .red
        case .unavailable: .secondary
        case .skipped: .secondary.opacity(0.7)
        }
    }

    private func runCompare() {
        compareGeneration += 1
        let generation = compareGeneration
        let wantVisual = visualEnabled
        loading = true
        errorText = nil
        visualError = nil
        visualLoading = wantVisual
        preview = nil
        if !wantVisual { visualReport = nil }
        let options = PDFCompareCore.Options(ignoreWhitespace: ignoreWhitespace,
                                             ignoreCase: ignoreCase)
        Task { @MainActor in
            let result = await PDFCompareService.compare(aURL: aURL, bURL: bURL,
                                                         options: options)
            guard generation == compareGeneration else { return }
            loading = false
            switch result {
            case .success(let rep):
                report = rep
                if selectedPage == nil {
                    selectedPage = rep.pages.first(where: { $0.status != .same })?.index
                }
            case .failure(let failure):
                errorText = failure.localizedDescription
                visualLoading = false
                return
            }
            guard wantVisual else {
                visualLoading = false
                return
            }
            let visualResult = await PDFVisualDiffService.compare(aURL: aURL, bURL: bURL)
            guard generation == compareGeneration else { return }
            visualLoading = false
            switch visualResult {
            case .success(let visual):
                visualReport = visual
                if selectedPage == nil {
                    selectedPage = visual.pages.first(where: { $0.status != .same })?.index
                        ?? report?.pages.first?.index
                }
            case .failure(let failure):
                visualError = failure.localizedDescription
            }
        }
    }

    @MainActor
    private func loadPreview(pageIndex: Int) async {
        previewLoading = true
        preview = nil
        let result = await PDFVisualDiffService.preview(aURL: aURL, bURL: bURL,
                                                         pageIndex: pageIndex)
        guard !Task.isCancelled else { return }
        previewLoading = false
        switch result {
        case .success(let loaded):
            preview = loaded
        case .failure:
            preview = nil
        }
    }

    private func exportReport() {
        guard let report else { return }
        let panel = NSSavePanel()
        panel.title = String(localized: "Export Compare Report")
        panel.nameFieldStringValue = "\(aURL.deletingPathExtension().lastPathComponent)-vs-\(bURL.deletingPathExtension().lastPathComponent).md"
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var markdown = PDFCompareCore.reportMarkdown(report,
                                                     titleA: aURL.lastPathComponent,
                                                     titleB: bURL.lastPathComponent)
        if visualEnabled, let visualReport {
            markdown += "\n\n" + PDFVisualDiffCore.markdown(visualReport)
        }
        do {
            try markdown.write(to: url, atomically: true, encoding: .utf8)
            savedNote = String(localized: "Report saved → \(url.lastPathComponent)")
        } catch {
            savedNote = String(localized: "Export failed: \(error.localizedDescription)")
        }
    }
}
