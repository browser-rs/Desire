import SwiftUI
import Translation
import WebKit

struct ReaderView: View {
    @Environment(\.appAccent) private var appAccent: Color
    let title: String
    let contentHTML: String
    /// 提取时的页面 URL（v0.7.28）：相对图片/链接的解析基准。
    let baseURL: URL?
    let isLoading: Bool
    let onClose: () -> Void
    /// 阅读视图里点到链接：关闭阅读模式并在原标签打开（v0.7.28）。
    let onOpenURL: (URL) -> Void
    /// 共享的 Reader 控制器（v0.9.46 B-17：由标签 BrowserState 持有，查找/打印共用）。
    let controller: ReaderController
    /// 打开查找栏（由 ContentView 提供，FindBar 位于标签内容上方）。
    let onFind: () -> Void

    /// 站点级偏好（v0.7.29）：打开时套用该 host 的覆盖（没有则跟随全局）。
    init(title: String, contentHTML: String, baseURL: URL?, isLoading: Bool,
         onClose: @escaping () -> Void, onOpenURL: @escaping (URL) -> Void,
         controller: ReaderController, onFind: @escaping () -> Void) {
        self.title = title
        self.contentHTML = contentHTML
        self.baseURL = baseURL
        self.isLoading = isLoading
        self.onClose = onClose
        self.onOpenURL = onOpenURL
        self.controller = controller
        self.onFind = onFind
        _settings = State(initialValue: ReaderSettings.load(host: baseURL?.host))
    }

    @State private var settings: ReaderSettings
    @ObservedObject private var speech = ReaderSpeechService.shared
    @ObservedObject private var highlightStore = ReaderHighlightStore.shared
    @State private var showHighlights = false
    /// 自定义阅读配色面板（v0.9.27 ①-1）。
    @State private var showColors = false
    /// 朗读源剥离 HTML 后的纯文本（body 出现一次后缓存，避免每帧重剥）。
    @State private var plainText: String = ""
    /// "保存离线"的瞬时反馈（v0.7.28）。
    @State private var offlineNote: String?
    /// AI 摘要（v0.8.6）：旁路调用模型 + 弹层开关。
    @StateObject private var summaryModel = ReaderSummaryModel()
    @State private var showSummary = false
    /// 整页翻译（v0.8.43）：端上 Translation.framework，段落级双语对照。
    @StateObject private var translationModel = ReaderTranslationModel()
    /// Reader 翻译目标（v0.9.6 件 ①）：空 = 跟随系统；否则 BCP-47 标识。
    @AppStorage("reader.translation.target", store: AppPrefs.defaults)
    private var translationTargetCode = ""

    private var pageURLString: String { baseURL?.absoluteString ?? "" }

    /// 只在高亮集合/颜色变化时重绘标记（备注输入不应每次重包 DOM）。
    private var highlightRenderKey: String {
        highlightStore.list(for: pageURLString)
            .map { "\($0.id.uuidString)-\($0.color.rawValue)" }
            .joined(separator: "|")
    }

    private var speechText: String { plainText.isEmpty ? Self.stripHTML(contentHTML) : plainText }

    private static func stripHTML(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: onClose) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("Back")
                    }
                    .font(.system(size: 13))
                }
                .buttonStyle(.plain)
                Spacer()

                Button(action: onFind) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(String(localized: "Find in Reader"))
                .accessibilityIdentifier("reader.find")

                // 字号步进
                HStack(spacing: 4) {
                    Button { stepFont(-1) } label: {
                        Text("A").font(.system(size: 11))
                    }
                    Button { stepFont(1) } label: {
                        Text("A").font(.system(size: 15, weight: .medium))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                // TTS 朗读（0.6.5）：端上合成，暂停/继续/停止三态。
                HStack(spacing: 4) {
                    if speech.isSpeaking {
                        // 逐段模式（v0.8.43）：上一段/下一段 + 进度指示，
                        // 朗读跟随高亮当前段落。
                        if speech.paragraphCount > 0 {
                            Button {
                                speech.speakParagraphJump(-1)
                            } label: {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .opacity(speech.canJumpPrevious ? 1 : 0.35)
                            .help("Previous Paragraph")

                            Text("\(speech.currentParagraphIndex.map { $0 + 1 } ?? 1)/\(speech.paragraphCount)")
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(.secondary)

                            Button {
                                speech.speakParagraphJump(1)
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .opacity(speech.canJumpNext ? 1 : 0.35)
                            .help("Next Paragraph")
                        }

                        Button {
                            speech.togglePause()
                        } label: {
                            Image(systemName: speech.isPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 12))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(speech.isPaused ? "Resume Reading" : "Pause Reading")

                        Button {
                            speech.stop()
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 12))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Stop Reading")
                    } else {
                        Button {
                            startSpeech()
                        } label: {
                            Image(systemName: "speaker.wave.3")
                                .font(.system(size: 12))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Read Aloud")
                    }
                }
                .foregroundStyle(speech.isSpeaking ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))

                // 行距切换（紧凑/标准/宽松）
                if let offlineNote {
                    Text(offlineNote)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Button { saveOffline() } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Save offline copy")
                Button { saveToBooks() } label: {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(String(localized: "Save to Books"))
                Button { addHighlight() } label: {
                    Image(systemName: "highlighter")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Highlight selection")
                Button { showHighlights = true } label: {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Highlights")
                Button { showSummary = true } label: {
                    Image(systemName: summaryModel.isBusy ? "sparkles" : "sparkles")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(summaryModel.isBusy ? appAccent : Color.secondary)
                .help("AI Summary")

                // 整页翻译（v0.8.43）：端上翻译，段落级双语对照 + 缓存 + 显隐/清除
                if translationModel.isActive {
                    ProgressView()
                        .scaleEffect(0.6)
                        .frame(height: 16)
                }
                Menu {
                    if translationModel.isApplied {
                        Button(translationModel.isHidden
                               ? String(localized: "Show Translation")
                               : String(localized: "Hide Translation")) {
                            toggleTranslationHidden()
                        }
                        Button(String(localized: "Clear Translation")) {
                            clearTranslation()
                        }
                    } else if !translationModel.isActive {
                        Button(String(localized: "Translate")) {
                            startTranslation()
                        }
                    }
                    Divider()
                    // 翻译目标（v0.9.6 件 ①）：Web/划词翻译早已遵守全局目标；
                    // Reader 此前只看系统语言。切换目标会重新翻译（缓存键含目标）。
                    Menu(translationTargetTitle) {
                        ForEach(Self.translationTargets, id: \.code) { option in
                            Button {
                                setTranslationTarget(option.code)
                            } label: {
                                if option.code == translationTargetCode {
                                    Label(option.title, systemImage: "checkmark")
                                } else {
                                    Text(option.title)
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: translationModel.isApplied
                          ? "character.bubble.fill" : "character.bubble")
                        .font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 20)
                .help("Translation")
                Menu {
                    ForEach([1.4, 1.7, 2.0], id: \.self) { spacing in
                        Button(spacing == 1.4 ? "Tight" : spacing == 1.7 ? "Normal" : "Loose") {
                            settings.lineSpacing = spacing
                            settings.save()
                        }
                    }
                } label: {
                    Image(systemName: "text.line.height")
                        .font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 20)

                // 字体族（v0.9.26 ①-1）
                Menu {
                    ForEach(ReaderTypographyCore.FontFamily.allCases) { family in
                        Button {
                            settings.fontFamily = family
                            settings.save()
                        } label: {
                            if settings.fontFamily == family {
                                Label(family.rawValue.capitalized, systemImage: "checkmark")
                            } else {
                                Text(family.rawValue.capitalized)
                            }
                        }
                        .accessibilityIdentifier("reader.font.\(family.rawValue)")
                    }
                } label: {
                    Image(systemName: "textformat")
                        .font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 20)
                .help(String(localized: "Font family"))

                // 版心与对齐（v0.9.26 ①-1）
                Menu {
                    ForEach(ReaderTypographyCore.PageWidth.allCases) { width in
                        Button {
                            settings.pageWidth = width
                            settings.save()
                        } label: {
                            if settings.pageWidth == width {
                                Label(width.rawValue.capitalized, systemImage: "checkmark")
                            } else {
                                Text(width.rawValue.capitalized)
                            }
                        }
                        .accessibilityIdentifier("reader.width.\(width.rawValue)")
                    }
                    Divider()
                    Button {
                        settings.textAlign = .left
                        settings.save()
                    } label: {
                        if settings.textAlign == .left {
                            Label(String(localized: "Left"), systemImage: "checkmark")
                        } else {
                            Text(String(localized: "Left"))
                        }
                    }
                    .accessibilityIdentifier("reader.align.left")
                    Button {
                        settings.textAlign = .justify
                        settings.save()
                    } label: {
                        if settings.textAlign == .justify {
                            Label(String(localized: "Justify"), systemImage: "checkmark")
                        } else {
                            Text(String(localized: "Justify"))
                        }
                    }
                    .accessibilityIdentifier("reader.align.justify")
                } label: {
                    Image(systemName: "text.alignleft")
                        .font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 20)
                .help(String(localized: "Page width & alignment"))

                // 主题（v0.9.27 ①-1 加自定义配色入口）
                Menu {
                    ForEach(ReaderSettings.Theme.allCases) { theme in
                        Button(theme == .custom
                               ? String(localized: "Custom")
                               : theme.rawValue.capitalized) {
                            settings.theme = theme
                            settings.save()
                        }
                    }
                    Divider()
                    Button(String(localized: "Custom Colors…")) {
                        showColors = true
                    }
                    .accessibilityIdentifier("reader.colors.open")
                } label: {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 20)

                // 站点级偏好（v0.7.29）：把当前字号/行距/主题钉到本站。
                Menu {
                    Button(String(localized: "Remember for this site")) {
                        settings.saveForSite(baseURL?.host)
                    }
                    Button(String(localized: "Use global settings")) {
                        ReaderSettings.clearSiteOverride(baseURL?.host)
                        settings = ReaderSettings.load()
                    }
                } label: {
                    Image(systemName: "pin")
                        .font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 20)
                .help("Use these settings for this site only")

                if isLoading {
                    ProgressView()
                        .scaleEffect(0.7)
                        .frame(height: 16)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            if isLoading {
                Spacer()
                VStack(spacing: 12) {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("Extracting content…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else if contentHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No readable content found")
                        .font(.headline)
                    Text("This page may not have a readable article format.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                ReaderWebView(html: wrappedHTML,
                              baseURL: baseURL,
                              urlKey: baseURL?.absoluteString ?? "",
                              controller: controller,
                              onOpenURL: onOpenURL)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(settingsIdentity) // 设置变化重载（HTML 模板内联样式）
            }
        }
        // 离开阅读模式即停朗读（切标签/关面板不残留语音）。
        .onDisappear {
            speech.stop()
            speech.onParagraphChange = nil
        }
        // 整页翻译（v0.8.43）：invalidate 的配置触发端上翻译会话。
        .translationTask(translationModel.configuration) { session in
            await translationModel.translateAll(session: session) { translations in
                await controller.applyTranslations(translations)
            }
        }
        // 设置变化重建 webview 后：重打段落标记 + 回填已应用译文（朗读高亮与
        // 翻译对照共用 data-desire-para 标记）。webview 挂载是异步的，稍候再打。
        .task(id: settingsIdentity) {
            guard translationModel.isApplied else { return }
            try? await Task.sleep(for: .milliseconds(350))
            _ = await controller.tagParagraphs()
            await controller.applyTranslations(translationModel.appliedTranslations)
            if translationModel.isHidden {
                await controller.setTranslationsHidden(true)
            }
        }
        .onChange(of: translationModel.phase) { _, phase in
            guard case .failed(let message) = phase else { return }
            offlineNote = message
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                if offlineNote == message { offlineNote = nil }
            }
        }
        .sheet(isPresented: $showSummary) {
            ReaderSummarySheet(model: summaryModel,
                               articleText: speechText.isEmpty
                                   ? Self.stripHTML(contentHTML) : speechText)
        }
        .sheet(isPresented: $showColors) {
            ReaderColorsSheet(settings: $settings)
        }
        .sheet(isPresented: $showHighlights) {
            ReaderHighlightsSheet(url: pageURLString,
                                  store: highlightStore,
                                  onJump: { id in
                                      Task { await controller.scrollTo(id) }
                                  },
                                  onClose: { showHighlights = false })
        }
        .onChange(of: highlightRenderKey) { _, _ in
            Task { await controller.apply(highlightStore.list(for: pageURLString)) }
        }
    }

    private var settingsIdentity: String {
        ReaderTypographyCore.updateKey(settings.values)
    }

    private func stepFont(_ delta: Int) {
        settings.fontSize = max(14, min(26, settings.fontSize + delta))
        settings.save()
    }

    /// 朗读入口（v0.8.43 逐段化）：先从阅读 DOM 采集段落（索引与页面元素
    /// 一一对应，朗读时高亮跟随滚动）；采集失败退回整篇朗读。段落计数/跳转
    /// 控件由 `speech.paragraphCount` 驱动。
    private func startSpeech() {
        Task { @MainActor in
            let paragraphs = await controller.tagParagraphs()
            guard !paragraphs.isEmpty else {
                speech.onParagraphChange = nil
                speech.speak(speechText)
                return
            }
            speech.onParagraphChange = { index in
                Task { await controller.scrollToParagraph(index) }
            }
            speech.speakParagraphs(paragraphs)
        }
    }

    // MARK: 整页翻译（v0.8.43）

    private static let translationTargets: [(code: String, title: String)] = [
        ("", String(localized: "Follow System")),
        ("zh-Hans", String(localized: "Simplified Chinese")),
        ("zh-Hant", String(localized: "Traditional Chinese")),
        ("en", "English"),
        ("ja", "日本語"),
    ]

    private var translationTargetTitle: String {
        let current = Self.translationTargets.first { $0.code == translationTargetCode }
            ?? Self.translationTargets[0]
        return String(localized: "Target: \(current.title)")
    }

    private func setTranslationTarget(_ code: String) {
        guard code != translationTargetCode else { return }
        translationTargetCode = code
        // 已译/翻译中：立刻按新目标重来（旧目标缓存不复用）。
        if translationModel.isApplied || translationModel.isActive {
            startTranslation()
        }
    }

    private func startTranslation() {
        Task { @MainActor in
            let paragraphs = await controller.tagParagraphs()
            let blocks = paragraphs.enumerated().map {
                ReaderTranslationBlock(id: $0.offset, text: $0.element)
            }
            await translationModel.start(
                pageURL: pageURLString, blocks: blocks,
                fixed: translationTargetCode.isEmpty ? nil : translationTargetCode) {
                translations in
                await controller.applyTranslations(translations)
            }
        }
    }

    private func toggleTranslationHidden() {
        let hidden = !translationModel.isHidden
        translationModel.setHidden(hidden)
        Task { await controller.setTranslationsHidden(hidden) }
    }

    private func clearTranslation() {
        translationModel.clear()
        Task { await controller.clearTranslations() }
    }

    /// 高亮当前选区（v0.7.29）：值/锚点存本地，阅读视图立即重绘。
    private func addHighlight() {
        guard !pageURLString.isEmpty else { return }
        Task { @MainActor in
            guard let anchor = await controller.selectedAnchor() else {
                offlineNote = String(localized: "Select text first")
                return
            }
            _ = highlightStore.add(url: pageURLString, quote: anchor.quote,
                                   prefix: anchor.prefix, suffix: anchor.suffix)
            await controller.apply(highlightStore.list(for: pageURLString))
            offlineNote = String(localized: "Highlighted")
            try? await Task.sleep(for: .seconds(1.5))
            offlineNote = nil
        }
    }

    /// 保存离线（v0.7.28）：把干净的阅读正文挂到阅读列表条目的离线缓存上
    /// （没有条目就先加一条）——列表右键"Open Offline Copy"即可离线打开。
    private func saveOffline() {
        guard let baseURL,
              !contentHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            offlineNote = String(localized: "Nothing to save")
            return
        }
        guard let store = AppState.live?.readingListStore else {
            offlineNote = String(localized: "Reading list unavailable")
            return
        }
        let urlString = baseURL.absoluteString
        if store.items.first(where: { $0.url == urlString }) == nil {
            store.add(title: title.isEmpty ? (baseURL.host ?? urlString) : title,
                      url: urlString)
        }
        guard let item = store.items.first(where: { $0.url == urlString }),
              let outcome = ReadingListCache.saveReaderHTML(wrappedHTML, itemID: item.id) else {
            offlineNote = String(localized: "Could not save offline")
            return
        }
        store.setCache(item.id, fileURL: outcome.fileURL)
        offlineNote = String(localized: "Saved offline")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            offlineNote = nil
        }
    }

    /// 存入书架（v0.8.35）：正文 + 图片本地化成离线 HTML 书。
    private func saveToBooks() {
        guard let baseURL,
              !contentHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            offlineNote = String(localized: "Nothing to save")
            return
        }
        let displayTitle = title.isEmpty ? (baseURL.host ?? baseURL.absoluteString) : title
        Task { @MainActor in
            do {
                let result = try await EbookWebBookImporter.importArticle(
                    title: displayTitle, html: contentHTML, baseURL: baseURL)
                offlineNote = result.existed
                    ? String(localized: "Already in Books")
                    : String(localized: "Saved to Books")
            } catch {
                offlineNote = error.localizedDescription
            }
            try? await Task.sleep(for: .seconds(2))
            offlineNote = nil
        }
    }

    private var wrappedHTML: String {
        let themeCSS = ReaderThemeCore.css(theme: settings.theme.rawValue,
                                           palette: settings.customPalette)
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
            body {
                font-family: \(settings.fontFamily.css);
                font-size: \(settings.fontSize)px;
                line-height: \(settings.lineSpacing);
                padding: 20px 30px;
                max-width: \(settings.pageWidth.maxWidth)px;
                text-align: \(settings.textAlign.css);
                margin: 0 auto;
            }
            h1 {
                font-family: -apple-system;
                font-size: \(settings.fontSize + 10)px;
                font-weight: 700;
                line-height: 1.2;
                margin-bottom: 0.5em;
            }
            p { margin: 1em 0; }
            img { max-width: 100%; height: auto; border-radius: 4px; }
            pre { overflow-x: auto; padding: 12px; border-radius: 6px; font-size: \(settings.fontSize - 4)px; }
            code { font-size: \(settings.fontSize - 4)px; padding: 2px 6px; border-radius: 3px; }
            blockquote { border-left: 3px solid #007aff; margin: 1em 0; padding: 0.5em 1em; }
            \(themeCSS)
        </style>
        </head>
        <body>
        <h1>\(title)</h1>
        \(contentHTML)
        </body>
        </html>
        """
    }
}

private struct ReaderWebView: NSViewRepresentable {
    let html: String
    let baseURL: URL?
    let urlKey: String
    let controller: ReaderController
    let onOpenURL: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(urlKey: urlKey, controller: controller, onOpenURL: onOpenURL)
    }

    func makeNSView(context: Context) -> WKWebView {
        let wv = WKWebView()
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        controller.attach(wv)
        // baseURL 让相对图片/链接可解析（v0.7.28：此前是 nil，图全裂）。
        wv.loadHTMLString(html, baseURL: baseURL)
        return wv
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        // 设置变化经 .id 重挂载，无需 update 处理。
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        coordinator.persistScroll(of: nsView)
        coordinator.controller.detach(nsView)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let urlKey: String
        let controller: ReaderController
        let onOpenURL: (URL) -> Void

        init(urlKey: String, controller: ReaderController,
             onOpenURL: @escaping (URL) -> Void) {
            self.urlKey = urlKey
            self.controller = controller
            self.onOpenURL = onOpenURL
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            // 阅读视图里的链接不再在阅读视图内漫游：回到原标签打开。
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url {
                decisionHandler(.cancel)
                onOpenURL(url)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if !urlKey.isEmpty,
               let y = ReaderScrollMemory.restore(for: urlKey), y > 0 {
                webView.evaluateJavaScript("window.scrollTo(0, \(y));", completionHandler: nil)
            }
            controller.markReady()
            // 重开/换字号后重绘高亮（v0.7.29）。
            Task { @MainActor [controller, urlKey] in
                await controller.apply(ReaderHighlightStore.shared.list(for: urlKey))
            }
        }

        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url { onOpenURL(url) }
            return nil
        }

        func persistScroll(of webView: WKWebView) {
            let key = urlKey
            guard !key.isEmpty else { return }
            webView.evaluateJavaScript("window.scrollY") { value, _ in
                if let y = value as? Double, y > 0 {
                    ReaderScrollMemory.save(y, for: key)
                }
            }
        }
    }
}

/// 阅读视图的滚动位置记忆（v0.7.28）：按页面 URL 存最近位置——字号/主题切换会
/// 重建 webview，重新打开阅读模式也不该回到顶部。
enum ReaderScrollMemory {
    private static let key = "reader.scrollPositions"
    private static let cap = 200

    static func restore(for urlKey: String) -> Double? {
        guard !urlKey.isEmpty else { return nil }
        let map = AppPrefs.defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        return map[urlKey]
    }

    static func save(_ y: Double, for urlKey: String) {
        guard !urlKey.isEmpty else { return }
        var map = AppPrefs.defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        map[urlKey] = y
        if map.count > cap {
            for stale in map.keys.prefix(map.count - cap) { map.removeValue(forKey: stale) }
        }
        AppPrefs.defaults.set(map, forKey: key)
    }
}

#Preview {
    ReaderView(title: "示例文章标题",
               contentHTML: "<p>这是阅读模式的内容预览。</p><p>第二段内容。</p>",
               baseURL: URL(string: "https://example.com/article"),
               isLoading: false,
               onClose: {},
               onOpenURL: { _ in },
               controller: ReaderController(),
               onFind: {})
        .frame(width: 600, height: 400)
}


// MARK: - AI 摘要弹层（v0.8.6）

private struct ReaderSummarySheet: View {
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var model: ReaderSummaryModel
    let articleText: String

    var body: some View {
        DesireSheetScaffold(
            icon: "sparkles",
            title: "AI Summary",
            width: 470,
            height: 420,
            closeTitle: String(localized: "Close"),
            showsFooter: false,
            scrollsContent: false,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        ForEach(ReaderSummaryModel.Kind.allCases) { kind in
                            Button(kind.buttonLabel) {
                                model.run(articleText: articleText, kind: kind)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(appAccent.opacity(0.12)))
                            .foregroundStyle(appAccent)
                            .disabled(model.isBusy)
                        }
                        Spacer()
                        if model.isBusy {
                            ProgressView().scaleEffect(0.6).frame(height: 14)
                        }
                    }

                    Divider()

                    switch model.phase {
                    case .idle:
                        Text("Summarize this article or extract its key points with a side model call — it does not open an agent turn.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 20)
                    case .streaming, .done:
                        ScrollView {
                            Text(model.text.isEmpty ? "…" : model.text)
                                .font(.system(size: 12.5))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                        }
                        if model.phase == .done, !model.text.isEmpty {
                            HStack {
                                Spacer()
                                Button(String(localized: "Copy")) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(model.text, forType: .string)
                                }
                                .font(.system(size: 11.5, weight: .medium))
                                .buttonStyle(.plain)
                                .foregroundStyle(appAccent)
                            }
                        }
                    case .failed(let message):
                        VStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                            Text(message)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    }
                }
            },
            footer: { EmptyView() }
        )
        .onDisappear { model.reset() }
    }
}
