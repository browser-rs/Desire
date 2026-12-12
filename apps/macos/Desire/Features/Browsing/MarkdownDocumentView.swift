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
    /// 返回时拦截未保存修改（v0.9.19 F17）。
    @State private var confirmDiscard = false
    @State private var previewHTML = ""
    @State private var flashNote: String?
    @State private var exporting = false
    /// 大纲（v0.9.7 件 ⑦-1）：随预览一起按 600ms 去抖重算。
    @State private var outline: [MarkdownOutlineCore.Heading] = []
    @State private var activeAnchor: String?
    @State private var scrollRequest: PreviewScrollRequest?
    @State private var showOutline =
        (AppPrefs.defaults.object(forKey: "markdown.outlineVisible") as? Bool) ?? true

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
                workspace
            }
            statusBar
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .task(id: fileURL) { load() }
        .task(id: text) { await refreshPreview() }
        .onChange(of: showOutline) { _, visible in
            AppPrefs.defaults.set(visible, forKey: "markdown.outlineVisible")
        }
    }

    private var workspace: some View {
        HStack(spacing: 0) {
            if showOutline {
                outlineSidebar
                    .frame(width: 210)
                    .background(Color(nsColor: .windowBackgroundColor))
                Divider()
            }
            content
        }
    }

    private var outlineSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet.indent")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(appAccent)
                Text(String(localized: "Outline"))
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text("\(outline.count)")
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            Divider()
            if outline.isEmpty {
                Text(String(localized: "No headings"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(12)
                Spacer(minLength: 0)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(outline) { heading in
                                outlineRow(heading)
                                    .id(heading.id)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onChange(of: activeAnchor) { _, anchor in
                        guard let anchor,
                              let heading = outline.first(where: { $0.anchor == anchor }) else { return }
                        withAnimation(.easeInOut(duration: 0.15)) {
                            proxy.scrollTo(heading.id, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func outlineRow(_ heading: MarkdownOutlineCore.Heading) -> some View {
        let selected = activeAnchor == heading.anchor
        return Button {
            jump(to: heading)
        } label: {
            Text(heading.title.isEmpty ? String(localized: "Untitled section") : heading.title)
                .font(.system(size: 11.5,
                              weight: heading.level <= 2 ? .medium : .regular))
                .foregroundStyle(selected ? AnyShapeStyle(appAccent) : AnyShapeStyle(.primary))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .padding(.leading, CGFloat(max(0, heading.level - 1)) * 10 + 8)
                .padding(.trailing, 8)
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? appAccent.opacity(0.10) : Color.clear)
        }
        .buttonStyle(.plain)
        .help(heading.title)
    }

    private func jump(to heading: MarkdownOutlineCore.Heading) {
        if mode == .source { mode = .split }
        activeAnchor = heading.anchor
        scrollRequest = PreviewScrollRequest(anchor: heading.anchor, token: UUID())
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                if dirty { confirmDiscard = true } else { onBack() }
            } label: {
                Label(String(localized: "Back to Page"), systemImage: "chevron.left")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .alert(String(localized: "Discard unsaved changes?"), isPresented: $confirmDiscard) {
                Button(String(localized: "Discard"), role: .destructive) { onBack() }
                Button(String(localized: "Keep Editing"), role: .cancel) {}
            }
            .foregroundStyle(appAccent)
            Text(fileName + (dirty ? " •" : ""))
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button {
                showOutline.toggle()
            } label: {
                Image(systemName: "list.bullet.indent")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(showOutline ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
            .help(String(localized: "Show or hide the outline"))
            .accessibilityLabel(String(localized: "Outline"))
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
                               baseURL: fileURL.deletingLastPathComponent(),
                               scrollRequest: scrollRequest,
                               onSectionChange: { anchor in
                                   activeAnchor = anchor
                               })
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
        let rendered = await Task.detached(priority: .userInitiated) {
            (MarkdownPreviewHTML.document(markdown: source),
             MarkdownOutlineCore.outline(source))
        }.value
        guard !Task.isCancelled else { return }
        previewHTML = rendered.0
        outline = rendered.1
        if !outline.contains(where: { $0.anchor == activeAnchor }) {
            activeAnchor = outline.first?.anchor
        }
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

/// 大纲点击 → 预览滚动请求（token 让同一锚点可重复触发）。
private struct PreviewScrollRequest: Equatable {
    let anchor: String
    let token: UUID
}

/// 预览用 WKWebView（相对图片路径经 baseURL 解析；标题 id 可跳转，
/// 滚动节流上报当前章节——v0.9.7 件 ⑦-1）。
private struct MarkdownPreviewWebView: NSViewRepresentable {
    let html: String
    let baseURL: URL?
    let scrollRequest: PreviewScrollRequest?
    let onSectionChange: (String?) -> Void

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(context.coordinator, name: "section")
        configuration.userContentController.addUserScript(WKUserScript(
            source: Self.scrollSpyJS, injectionTime: .atDocumentEnd,
            forMainFrameOnly: true))
        let webview = WKWebView(frame: .zero, configuration: configuration)
        webview.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = webview
        return webview
    }

    func updateNSView(_ webview: WKWebView, context: Context) {
        context.coordinator.onSectionChange = onSectionChange
        if context.coordinator.lastHTML != html {
            context.coordinator.lastHTML = html
            webview.loadHTMLString(html, baseURL: baseURL)
        }
        if let request = scrollRequest,
           context.coordinator.lastToken != request.token {
            context.coordinator.lastToken = request.token
            webview.evaluateJavaScript(
                "document.getElementById(\(JSString.literal(request.anchor)))?.scrollIntoView({block:'start'})")
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private static let scrollSpyJS = """
    (function () {
      if (window.__desireOutlineSpy) return;
      window.__desireOutlineSpy = true;
      var scheduled = false;
      function report() {
        scheduled = false;
        var headings = Array.prototype.slice.call(
          document.querySelectorAll('h1,h2,h3,h4,h5,h6'));
        var current = '';
        for (var i = 0; i < headings.length; i++) {
          if (headings[i].getBoundingClientRect().top <= 80) {
            current = headings[i].id || '';
          } else {
            break;
          }
        }
        try {
          window.webkit.messageHandlers.section.postMessage(current);
        } catch (e) {}
      }
      window.addEventListener('scroll', function () {
        if (!scheduled) {
          scheduled = true;
          requestAnimationFrame(report);
        }
      }, { passive: true });
      report();
    })();
    """

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var lastHTML = ""
        var lastToken: UUID?
        var onSectionChange: ((String?) -> Void)?
        weak var webView: WKWebView?

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "section" else { return }
            let anchor = message.body as? String
            onSectionChange?(anchor?.isEmpty == true ? nil : anchor)
        }

        deinit {
            webView?.configuration.userContentController
                .removeScriptMessageHandler(forName: "section")
        }
    }
}
