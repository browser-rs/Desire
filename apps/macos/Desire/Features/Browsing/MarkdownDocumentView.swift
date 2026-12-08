import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Markdown 工作台（v0.9.3 件 7-3）：独立 .md 文档视图——源码编辑 + 实时预览
/// + 保存（.bak）+ 导出 docx/PDF。渲染与电子书/工具箱共用 `MarkdownHTMLCore`
/// （v0.9.3 补了表格；图片此前已有）。
struct MarkdownDocumentView: View {
    @Environment(\.appAccent) private var appAccent: Color
    let fileURL: URL
    let fileName: String
    let onBack: () -> Void

    private enum Mode: String, CaseIterable {
        case source, split, preview
        var title: String {
            switch self {
            case .source: String(localized: "Source")
            case .split: String(localized: "Split")
            case .preview: String(localized: "Preview")
            }
        }
    }

    @State private var text = ""
    @State private var original = ""
    @State private var loaded = false
    @State private var loadError: String?
    @State private var mode: Mode = .split
    @State private var previewHTML = ""
    @State private var flashNote: String?
    @State private var exporting = false

    private var dirty: Bool { loaded && text != original }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let loadError {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                    Text(loadError)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !loaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                content
            }
            statusBar
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .task(id: fileURL) { load() }
        .task(id: text) { await refreshPreview() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button { onBack() } label: {
                Label(String(localized: "Back to Page"), systemImage: "chevron.left")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(appAccent)
            Text(fileName + (dirty ? " •" : ""))
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Picker("", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 190)
            Button(String(localized: "Save")) { save() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!dirty)
            Button(String(localized: "Export Word…")) { exportWord() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!loaded || exporting)
            Button(String(localized: "Export PDF…")) { exportPDF() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!loaded || exporting)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .source:
            sourceEditor
        case .preview:
            preview
        case .split:
            HSplitView {
                sourceEditor.frame(minWidth: 280, idealWidth: 480)
                preview.frame(minWidth: 280, idealWidth: 520)
            }
        }
    }

    private var sourceEditor: some View {
        TextEditor(text: $text)
            .font(.system(size: 12, design: .monospaced))
            .scrollContentBackground(.hidden)
            .background(Color(nsColor: .textBackgroundColor))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
    }

    private var preview: some View {
        MarkdownPreviewWebView(html: previewHTML,
                               baseURL: fileURL.deletingLastPathComponent())
            .background(Color(nsColor: .textBackgroundColor))
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            if let flashNote {
                Text(flashNote).foregroundStyle(appAccent)
            }
            Spacer()
            if loaded {
                Text("\(text.count) chars · \(lineCount) lines")
                    .monospacedDigit()
            }
            Text(fileURL.path)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.tertiary)
        }
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
    }

    private var lineCount: Int {
        text.isEmpty ? 0 : text.components(separatedBy: "\n").count
    }

    private func load() {
        if let content = MarkdownDocumentIO.load(fileURL) {
            text = content
            original = content
            loaded = true
            loadError = nil
        } else {
            loadError = String(localized: "Could not read this Markdown file.")
        }
    }

    private func refreshPreview() async {
        guard loaded else { return }
        let source = text
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled else { return }
        let html = await Task.detached(priority: .userInitiated) {
            MarkdownPreviewHTML.document(markdown: source)
        }.value
        guard !Task.isCancelled else { return }
        previewHTML = html
    }

    private func save() {
        guard loaded, dirty else { return }
        if MarkdownDocumentIO.save(text, to: fileURL) {
            original = text
            flash(String(localized: "Saved"))
        } else {
            flash(String(localized: "Save failed"))
        }
    }

    private func exportWord() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileURL.deletingPathExtension().lastPathComponent + ".docx"
        if let type = UTType(filenameExtension: "docx") {
            panel.allowedContentTypes = [type]
        }
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        if DocumentText.exportDocument(content: text, format: "docx", to: dest) {
            flash(String(localized: "Exported → \(dest.lastPathComponent)"))
        } else {
            flash(String(localized: "Word export failed"))
        }
    }

    private func exportPDF() {
        guard loaded else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileURL.deletingPathExtension().lastPathComponent + ".pdf"
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        exporting = true
        let html = MarkdownPreviewHTML.document(markdown: text)
        Task { @MainActor in
            let ok = await DocumentConvert.renderHTMLToPDF(html, to: dest)
            exporting = false
            flash(ok ? String(localized: "Exported → \(dest.lastPathComponent)")
                     : String(localized: "PDF export failed"))
        }
    }

    private func flash(_ message: String) {
        flashNote = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if flashNote == message { flashNote = nil }
        }
    }
}

/// 预览用 WKWebView（相对图片路径经 baseURL 解析）。
private struct MarkdownPreviewWebView: NSViewRepresentable {
    let html: String
    let baseURL: URL?

    func makeNSView(context: Context) -> WKWebView {
        let webview = WKWebView(frame: .zero)
        webview.setValue(false, forKey: "drawsBackground")
        return webview
    }

    func updateNSView(_ webview: WKWebView, context: Context) {
        guard context.coordinator.lastHTML != html else { return }
        context.coordinator.lastHTML = html
        webview.loadHTMLString(html, baseURL: baseURL)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var lastHTML = ""
    }
}
