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
    /// 查找替换（v0.9.21 ⑦-1c）。匹配是正文里的 UTF-16 范围——与编辑器选区同一单位。
    @State private var findVisible = false
    @State private var findQuery = ""
    @State private var findReplacement = ""
    @State private var matchCase = false
    @State private var wholeWord = false
    @State private var findMatches: [MarkdownEditCore.Match] = []
    @State private var findIndex = 0
    /// 刚替换了一处之后的"接着往下"锚点（新正文里的下限偏移）；用一次就清。
    @State private var pendingAnchor: Int?
    @State private var editorHandle = MarkdownEditorHandle()
    @FocusState private var findFieldFocused: Bool
    /// 字数 / 字符 / 行：随正文变化重算一次，不在每次渲染时扫全文。
    @State private var stats = MarkdownEditCore.Stats(words: 0, characters: 0, lines: 0)

    private var dirty: Bool { loaded && text != original }

    var body: some View {
        VStack(spacing: 0) {
            header
            if findVisible, loaded { findBar }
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
        .onChange(of: text) { _, newValue in
            stats = Self.textStats(newValue)
            if findVisible { updateFind(select: false) }
        }
        .background { findShortcuts }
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
            Button { toggleFind() } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(findVisible ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
            .help(String(localized: "Find (⌘F)"))
            .accessibilityLabel(String(localized: "Find (⌘F)"))
            .accessibilityIdentifier("md-find-toggle")
            .disabled(!loaded)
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
                .accessibilityIdentifier("md-save")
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
        MarkdownSourceEditor(text: $text, handle: editorHandle)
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
                Text(String(localized: "\(stats.words) words · \(stats.characters) chars · \(stats.lines) lines"))
                    .monospacedDigit()
                    .accessibilityIdentifier("md-stats")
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

    private static func textStats(_ text: String) -> MarkdownEditCore.Stats {
        text.isEmpty ? MarkdownEditCore.Stats(words: 0, characters: 0, lines: 0)
                     : MarkdownEditCore.stats(text)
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
        let result = DocumentText.exportDocumentDetailed(
            content: text, format: "docx", to: dest,
            sourceKind: .markdown, baseURL: fileURL.deletingLastPathComponent())
        if result.ok {
            let warning = result.warnings.isEmpty ? "" : " · " + result.warnings.prefix(2).joined(separator: "; ")
            flash(String(localized: "Exported → \(dest.lastPathComponent)") + warning)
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
        let base = fileURL.deletingLastPathComponent()
        let prepared = MarkdownExportCore.prepare(content: text, kind: .markdown, baseURL: base)
        Task { @MainActor in
            let outcome = await DocumentConvert.renderHTMLToPDFDetailed(prepared.html, baseURL: base, to: dest)
            exporting = false
            let ok = outcome.ok
            let fallback = outcome.pagination.mode == "geometric-fallback"
                ? " · " + String(localized: "geometric fallback pagination")
                : ""
            let warning = (prepared.warnings.isEmpty ? "" : " · " + prepared.warnings.prefix(2).joined(separator: "; ")) + fallback
            flash((ok ? String(localized: "Exported → \(dest.lastPathComponent)")
                      : String(localized: "PDF export failed")) + warning)
        }
    }

    private func flash(_ message: String) {
        flashNote = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if flashNote == message { flashNote = nil }
        }
    }

    // MARK: - 查找替换（v0.9.21 ⑦-1c）

    private var findBar: some View {
        MarkdownFindBar(query: $findQuery, replacement: $findReplacement,
                        matchCase: $matchCase, wholeWord: $wholeWord,
                        counter: counterText, hasMatches: !findMatches.isEmpty,
                        onPrevious: findPrevious, onNext: findNext,
                        onReplace: replaceCurrent, onReplaceAll: replaceAll,
                        onClose: closeFind, queryFocused: $findFieldFocused)
            .onChange(of: findQuery) { _, _ in updateFind(select: true) }
            .onChange(of: matchCase) { _, _ in updateFind(select: true) }
            .onChange(of: wholeWord) { _, _ in updateFind(select: true) }
    }

    /// ⌘F 开关查找条；⌘G / ⇧⌘G 下一处 / 上一处；Esc 关闭并把焦点交回编辑器。
    private var findShortcuts: some View {
        Group {
            Button { toggleFind() } label: { EmptyView() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(!loaded)
            Button { findNext() } label: { EmptyView() }
                .keyboardShortcut("g", modifiers: .command)
                .disabled(findMatches.isEmpty)
            Button { findPrevious() } label: { EmptyView() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(findMatches.isEmpty)
            Button { closeFind() } label: { EmptyView() }
                .keyboardShortcut(.cancelAction)
                .disabled(!findVisible)
        }
    }

    private var counterText: String {
        if findQuery.isEmpty { return "" }
        return findMatches.isEmpty ? String(localized: "No matches")
                                   : "\(findIndex + 1)/\(findMatches.count)"
    }

    private var currentRange: NSRange? {
        guard findMatches.indices.contains(findIndex) else { return nil }
        return NSRange(location: findMatches[findIndex].offset,
                       length: findMatches[findIndex].length)
    }

    private func toggleFind() {
        if findVisible {
            closeFind()
            return
        }
        findVisible = true
        // 要选中的是源码：纯预览模式下看不到编辑器。
        if mode == .preview { mode = .split }
        updateFind(select: true)
    }

    private func closeFind() {
        findVisible = false
        findQuery = ""
        findReplacement = ""
        findMatches = []
        findIndex = 0
        pendingAnchor = nil
        editorHandle.setFindHighlights(nil, current: nil)
        editorHandle.focus()
    }

    /// 重算匹配并重画高亮。`select` = 把当前匹配滚到可见处（查询变化、按钮、快捷键）；
    /// 正文被编辑时传 false——用户可能正在编辑器里打字，抢选区会打断输入，只刷新计数。
    /// 刚替换了一处时按 `pendingAnchor` 接着选到替换串之后的第一处。
    private func updateFind(select: Bool) {
        let anchor = pendingAnchor
        pendingAnchor = nil
        let previous = findIndex
        findMatches = findVisible
            ? MarkdownEditCore.matches(text: text, query: findQuery,
                                       caseSensitive: matchCase, wholeWord: wholeWord)
            : []
        if let anchor {
            findIndex = findMatches.firstIndex { $0.offset >= anchor } ?? 0
        } else if select || !findMatches.indices.contains(previous) {
            findIndex = 0
        }
        showCurrentMatch(scroll: select || anchor != nil)
    }

    private func findNext() {
        guard !findMatches.isEmpty else { return }
        findIndex = (findIndex + 1) % findMatches.count
        showCurrentMatch(scroll: true)
    }

    private func findPrevious() {
        guard !findMatches.isEmpty else { return }
        findIndex = (findIndex + findMatches.count - 1) % findMatches.count
        showCurrentMatch(scroll: true)
    }

    /// 重画高亮（全部匹配铺底色、当前匹配加深）；`scroll` 才动选区——纯编辑正文时
    /// 传 false，不碰用户正在用的选区。
    private func showCurrentMatch(scroll: Bool) {
        editorHandle.setFindHighlights(
            findMatches.map { NSRange(location: $0.offset, length: $0.length) },
            current: currentRange)
        if scroll { editorHandle.select(currentRange) }
    }

    private func replaceCurrent() {
        guard currentRange != nil,
              let result = MarkdownEditCore.replacing(
                text: text, query: findQuery, replacement: findReplacement, at: findIndex,
                caseSensitive: matchCase, wholeWord: wholeWord) else { return }
        // 替换处之后的第一处成为当前匹配（onChange(of: text) 里按锚点选）。
        pendingAnchor = result.inserted.location + result.inserted.length
        editorHandle.replaceText(with: result.text)
    }

    /// 全部替换 = 编辑器里的一步撤销；保存仍走 `MarkdownDocumentIO`（留 .bak）。
    private func replaceAll() {
        let (updated, count) = MarkdownEditCore.replacingAll(
            text: text, query: findQuery, replacement: findReplacement,
            caseSensitive: matchCase, wholeWord: wholeWord)
        guard count > 0 else { return }
        editorHandle.replaceText(with: updated)
        flash(String(localized: "Replaced \(count) occurrences"))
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
