import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// 内建 PDF 查看器：主框架导航落 application/pdf 时由
/// BrowserState.presentPDFViewer 拦下，下载到临时文件后在这里用 PDFKit 渲染。
/// v0.8.15 PDF 工作台：大纲/缩略图/批注三 tab 侧栏、⌘F 查找、页码跳转、
/// 批注（高亮/下划线/便签/箭头/矩形）、页面管理（旋转/删除/重排/提取）与 ⌘S 另存。
/// 模型在 PDFWorkbenchModel（Store 层）；本文件只渲染 + PDFView 子类的事件拦截。
struct PDFViewerView: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    let fileURL: URL
    let fileName: String
    /// 进度记忆稳定键（源 URL / 本地路径回退；v0.8.21）。
    var positionKey: String? = nil
    let onBack: () -> Void

    @State private var model: PDFWorkbenchModel?
    @State private var zoom: CGFloat = 1
    @State private var loadFailed = false
    /// 侧栏：nil = 收起；大纲/缩略图/批注/表单四态。
    @State private var sidebar: SidebarTab?
    @State private var pageJumpText = ""
    @State private var searchVisible = false
    @State private var searchQuery = ""
    @State private var searchDebounceTask: Task<Void, Never>?
    @State private var noteText = ""
    /// 缩略图就绪回调自增触发重算（懒生成完成即上屏）。
    @State private var thumbnailTick = 0
    // 加密解锁（v0.8.16）
    @State private var passwordText = ""
    @State private var unlockFailed = false
    /// 双页对开（v0.8.17 基础件 4）。
    @State private var isTwoUp = false
    /// 表单批量填充提示（v0.9.12 ⑦-2）。
    @State private var formBulkMessage: String?
    /// 安全入口的面板与确认（v0.9.21 ⑦-1b）：水印 / 打开密码 / 涂黑副本。
    @State private var securitySheet: SecuritySheet?
    @State private var pendingRedact = false
    /// 涂黑验证报告（v0.9.32 O-04）。
    @State var redactionReport: PDFRedactionReportContext?
    /// PDF 对比审阅（v0.9.25 ⑦-1）：选另一份 PDF 作为 B。
    @State private var compareRequest: PDFCompareRequest?
    @State private var showPreflight = false
    /// 清理副本 Sheet（v0.9.43 O-16）。
    @State private var showCleanup = false
    /// 插入页面 Sheet（v0.9.45 O-18）。
    @State private var insertRequest: PDFPageInsertRequest?

    struct PDFCompareRequest: Identifiable {
        let id = UUID()
        let url: URL
    }

    struct PDFPageInsertRequest: Identifiable {
        let id = UUID()
        let model: PDFWorkbenchModel
        let sourceURL: URL
        let clickedPageIndex: Int
    }

    enum SecuritySheet: String, Identifiable {
        case watermark, password, compress
        var id: String { rawValue }
    }

    enum SidebarTab {
        case outline, thumbnails, annotations, forms
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            toolbar
            HStack(spacing: 0) {
                if let sidebar, let model, !model.isLocked {
                    sidebarPane(model, tab: sidebar)
                        .frame(width: 190)
                        .background(Color(nsColor: .underPageBackgroundColor))
                    Divider()
                }
                if let model {
                    if model.isLocked {
                        lockedPane(model)
                    } else {
                        PDFKitRepresentedView(model: model, zoom: $zoom, twoUp: isTwoUp)
                            .ignoresSafeArea(edges: .bottom)
                    }
                } else if loadFailed {
                    errorPane
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .top) {
            if searchVisible, let model, !model.isLocked {
                searchBar(model)
            }
        }
        .overlay {
            if let model, let pending = model.pendingNote {
                noteInputSheet(model, pending: pending)
            }
        }
        .overlay(alignment: .bottom) {
            if let model { PDFStatusNoteOverlay(model: model) }
        }
        .sheet(item: $compareRequest) { request in
            PDFCompareSheet(aURL: URL(fileURLWithPath: fileURL.path), bURL: request.url)
        }
        .sheet(isPresented: $showPreflight) {
            PDFPreflightSheet(path: fileURL.path)
        }
        .sheet(isPresented: $showCleanup) {
            if let model, let source = model.fileURL {
                PDFCleanupSheet(path: source.path)
            }
        }
        .sheet(item: $insertRequest) { request in
            PDFPageInsertSheet(model: request.model,
                               sourceURL: request.sourceURL,
                               clickedPageIndex: request.clickedPageIndex)
        }
        .sheet(item: $redactionReport) { context in
            PDFRedactionReportSheet(context: context, onReveal: {
                if let url = context.outputURL {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            })
        }
        .background {
            // ⇧⌘C 原样复制（v0.8.18）：⌘C 走段落化（PDFView.copy override），
            // 需要原始断行时用这个。
            Button {
                if let text = model?.attachedView?.currentSelection?.string, !text.isEmpty {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    model?.statusNote = String(localized: "Copied raw text")
                }
            } label: { EmptyView() }
            .keyboardShortcut("c", modifiers: [.command, .shift])
        }
        .onAppear(perform: load)
        .sheet(item: $securitySheet) { kind in
            if let model {
                switch kind {
                case .watermark:
                    PDFWatermarkSheet { exportWatermarked(model, draft: $0) }
                case .password:
                    PDFPasswordSheet { exportLocked(model, password: $0) }
                case .compress:
                    PDFCompressSheet { presetID in compressPDF(model, presetID: presetID) }
                }
            }
        }
        .confirmationDialog(
            String(localized: "Export a redacted copy?"),
            isPresented: $pendingRedact, titleVisibility: .visible) {
            Button(String(localized: "Export Redacted Copy…")) {
                if let model { exportRedactedCopy(model) }
            }
            .accessibilityIdentifier("pdf-redact-confirm")
            Button(String(localized: "Cancel"), role: .cancel) {}
                .accessibilityIdentifier("pdf-redact-cancel")
        } message: {
            Text(String(localized: "Every rectangle drawn with the rectangle tool is blacked out. Those pages become images — their text can no longer be selected or searched."))
        }
        .onDisappear {
            model?.zoomValue = Double(zoom)
            model?.savePosition(filePath: progressKey)
        }
        .onChange(of: fileURL) { _, _ in
            model?.zoomValue = Double(zoom)
            model?.savePosition(filePath: progressKey)
            model = nil
            loadFailed = false
            load()
        }
        // 进度记忆：翻页/缩放即存（UserDefaults 写入廉价；恢复在 load）。
        .onChange(of: model?.pageIndex) { _, _ in
            guard let model, !model.isLocked else { return }
            model.zoomValue = Double(zoom)
            model.savePosition(filePath: fileURL.path)
        }
        .onChange(of: zoom) { _, newZoom in
            guard let model, !model.isLocked else { return }
            model.zoomValue = Double(newZoom)
            model.savePosition(filePath: fileURL.path)
        }
    }

    /// 进度/位置记忆键：优先稳定源键，回退文件路径（本地文件）。
    private var progressKey: String {
        positionKey ?? fileURL.path
    }

    private func load() {
        guard model == nil else { return }
        // fileURL 可能带 #page=N fragment（摘录库深链，v0.8.18）：
        // PDFDocument 打开用净路径，fragment 解析成初始页码。
        let cleanURL = URL(fileURLWithPath: fileURL.path)
        var initialPage: Int?
        if let fragment = fileURL.fragment(),
           fragment.hasPrefix("page="), let n = Int(fragment.dropFirst("page=".count)), n >= 1 {
            initialPage = n - 1
        }
        if let m = PDFWorkbenchModel.load(fileURL: cleanURL, fileName: fileName) {
            model = m
            PDFWorkbenchRegistry.shared.register(m, fileURL: cleanURL)
            if m.isLocked { return }
            if let initialPage, initialPage < m.pageCount {
                m.requestGoToPage(initialPage)
                m.statusNote = String(localized: "Opened at page \(initialPage + 1)")
                if m.annotationCount > 0 {
                    m.statusNote = String(localized: "This PDF contains \(m.annotationCount) annotation(s)")
                }
                return
            }
            // 阅读进度记忆（v0.8.16）：恢复上次页码与缩放。
            if let pos = PDFWorkbenchModel.loadPosition(filePath: progressKey),
               pos.page < m.pageCount {
                m.zoomValue = pos.zoom
                zoom = CGFloat(pos.zoom)
                m.requestGoToPage(pos.page)
                m.statusNote = String(localized: "Back to your last position · p\(pos.page + 1)")
            }
            if m.annotationCount > 0 {
                m.statusNote = String(localized: "This PDF contains \(m.annotationCount) annotation(s)")
            }
        } else {
            loadFailed = true
        }
    }

    /// 加密 PDF 密码浮层（v0.8.16）：解锁前不渲染内容；错码原地重试。
    private func lockedPane(_ model: PDFWorkbenchModel) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.shield")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text(String(localized: "This PDF is password-protected"))
                .font(.system(size: 12, weight: .medium))
            SecureField(String(localized: "Password"), text: $passwordText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .onSubmit { tryUnlock(model) }
            if unlockFailed {
                Text(String(localized: "Wrong password — try again"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
            }
            Button(String(localized: "Unlock")) { tryUnlock(model) }
                .keyboardShortcut(.defaultAction)
            Button(String(localized: "Back to Page")) { onBack() }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tryUnlock(_ model: PDFWorkbenchModel) {
        guard model.unlock(withPassword: passwordText) else {
            unlockFailed = true
            passwordText = ""
            return
        }
        unlockFailed = false
        passwordText = ""
        // 与 load() 同一条恢复路径。
        if let pos = PDFWorkbenchModel.loadPosition(filePath: progressKey),
           pos.page < model.pageCount {
            model.zoomValue = pos.zoom
            zoom = CGFloat(pos.zoom)
            model.requestGoToPage(pos.page)
        }
        model.statusNote = String(localized: "Unlocked")
    }

    private var errorPane: some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 24))
                .foregroundStyle(.secondary)
            Text(String(localized: "Could not open this PDF."))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 头部

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                onBack()
            } label: {
                Label(String(localized: "Back to Page"), systemImage: "chevron.left")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(appAccent)

            Text(fileName)
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
            if model?.hasUnsavedChanges == true {
                Text("Edited")
                    .font(.system(size: 9.5, weight: .medium))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.orange.opacity(0.15)))
                    .foregroundStyle(.orange)
            }

            Spacer(minLength: 8)

            if let model {
                HStack(spacing: 3) {
                    TextField("1", text: $pageJumpText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 10, design: .monospaced))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 34)
                        .onSubmit { jumpToPage(model) }
                    Text("/ \(model.pageCount)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))

                Button {
                    searchVisible.toggle()
                    if !searchVisible { model.runSearch("") }
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .keyboardShortcut("f", modifiers: .command)
                .help(String(localized: "Find (⌘F)"))

                Button {
                    savePDF(model)
                } label: {
                    Label(String(localized: "Save (⌘S)"), systemImage: "square.and.arrow.down")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(appAccent)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!model.hasUnsavedChanges)
                .help(String(localized: "Export annotated PDF (⌘S)"))

                Menu { exportActions(model) } label: {
                    Image(systemName: "square.on.square")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                // 菜单里不只是"栅格化"了（涂黑 / 水印 / 密码）：提示改成统称，并给标识。
                .help(String(localized: "Export"))
                .accessibilityLabel(String(localized: "Export"))
                .accessibilityIdentifier("pdf-export-menu")
                // 闭合的菜单项不进无障碍树：同一组按钮作为无障碍子元素挂上，
                // 不打开菜单就能被读屏软件与自动化按下。
                .accessibilityChildren { exportActions(model) }

                Button {
                    askAgentAboutPDF(model)
                } label: {
                    Image(systemName: "sparkles")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .help(String(localized: "Ask Agent about this PDF (⌘⇧A)"))
            }

            Button {
                zoom = max(0.5, zoom - 0.1)
            } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            .buttonStyle(.plain)
            Text("\(Int(zoom * 100))%")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 34)
            Button {
                zoom = min(4, zoom + 0.1)
            } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            .buttonStyle(.plain)
            Button {
                zoom = 1
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(.plain)
            .help(String(localized: "Reset Zoom"))

            Button {
                NSWorkspace.shared.open(URL(fileURLWithPath: fileURL.path))
            } label: {
                Image(systemName: "arrow.up.forward.app")
            }
            .buttonStyle(.plain)
            .help(String(localized: "Open in Preview"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func jumpToPage(_ model: PDFWorkbenchModel) {
        guard let n = Int(pageJumpText.trimmingCharacters(in: .whitespaces)),
              n >= 1, n <= model.pageCount else {
            pageJumpText = ""
            return
        }
        model.requestGoToPage(n - 1)
        pageJumpText = ""
    }

    private func savePDF(_ model: PDFWorkbenchModel) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = model.suggestedName
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        _ = model.save(to: dest)
    }

    /// PDF 问 Agent（⌘⇧A，v0.8.15）：取文预填提问进活会话，
    /// 管道对齐文档查看器的 askAboutDocument。
    private func askAgentAboutPDF(_ model: PDFWorkbenchModel) {
        guard let session = AgentScheduler.shared.deliveryTarget else {
            model.statusNote = String(localized: "No live agent session")
            return
        }
        let text = PDFTextExtractor.extractText(from: fileURL, maxChars: 8_000) ?? ""
        let prompt = String(localized: "请阅读这份 PDF（\(fileName)）并回答我的问题。内容：\n\(text)\n\n我的问题：")
        session.sendMessage(prompt, recordHistory: true)
        NotificationCenter.default.post(name: .desireShowAgentPanel, object: nil)
        model.statusNote = String(localized: "Sent to the Agent")
    }

    // MARK: - 工具条（侧栏切换 + 批注工具）

    private var toolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                sidebarTabButton("sidebar.leading", tab: .outline,
                                 help: String(localized: "Outline"))
                sidebarTabButton("photo.on.rectangle", tab: .thumbnails,
                                 help: String(localized: "Page thumbnails"))
                sidebarTabButton("note.text", tab: .annotations,
                                 help: String(localized: "Annotations"))
                sidebarTabButton("checklist", tab: .forms,
                                 help: String(localized: "Form fields"))
            }
            Button {
                showPreflight = true
            } label: {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 11))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(String(localized: "Compatibility…"))
            .accessibilityIdentifier("pdf.preflight.button")
            Divider().frame(height: 14)
            Button {
                isTwoUp.toggle()
            } label: {
                Image(systemName: isTwoUp ? "rectangle.split.2x1" : "rectangle")
                    .font(.system(size: 11))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isTwoUp ? appAccent.opacity(0.14) : Color.clear))
            }
            .buttonStyle(.plain)
            .foregroundStyle(isTwoUp ? appAccent : Color.secondary)
            .help(isTwoUp ? String(localized: "Two-up view") : String(localized: "Single page"))
            if let model, !model.isLocked {
                HStack(spacing: 3) {
                    ForEach(PDFWorkbenchModel.AnnotationTool.allCases, id: \.rawValue) { t in
                        Button {
                            model.tool = t
                        } label: {
                            Image(systemName: t.icon)
                                .font(.system(size: 11))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(model.tool == t ? appAccent.opacity(0.14) : Color.clear))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(model.tool == t ? appAccent : Color.secondary)
                        .help(toolHelp(t))
                    }
                }
                if model.tool == .highlight || model.tool == .underline {
                    Text(String(localized: "Select text to apply"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
                // 全文朗读（v0.8.20 基础件 3）：三态（播/暂停/停）。
                if model.isSpeaking {
                    Button {
                        model.toggleSpeech()
                    } label: {
                        Image(systemName: model.speakingPaused ? "play.circle" : "pause.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(appAccent)
                    Button {
                        model.stopSpeech()
                    } label: {
                        Image(systemName: "stop.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                } else {
                    Button {
                        model.toggleSpeech()
                    } label: {
                        Image(systemName: "speaker.wave.2")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(String(localized: "Read aloud from this page"))
                }
                Spacer(minLength: 8)
                Button {
                    model.undoPageOperation()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(!model.canUndoPage)
                .keyboardShortcut("z", modifiers: .command)
                .help(String(localized: "Undo page change (⌘Z)"))
                Button {
                    sendSelectionToWhiteboard(model)
                } label: {
                    Image(systemName: "square.and.arrow.up.on.square")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(String(localized: "Send the selected text to the whiteboard"))
            } else {
                Spacer(minLength: 8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }

    private func sidebarTabButton(_ icon: String, tab: SidebarTab, help: String) -> some View {
        Button {
            sidebar = sidebar == tab ? nil : tab
        } label: {
            Image(systemName: icon)
                .font(.system(size: 11))
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(sidebar == tab ? appAccent.opacity(0.14) : Color.clear))
        }
        .buttonStyle(.plain)
        .foregroundStyle(sidebar == tab ? appAccent : Color.secondary)
        .help(help)
    }

    private func toolHelp(_ t: PDFWorkbenchModel.AnnotationTool) -> String {
        switch t {
        case .none: return String(localized: "Select & scroll")
        case .highlight: return String(localized: "Highlight selection")
        case .underline: return String(localized: "Underline selection")
        case .note: return String(localized: "Click to place a text note")
        case .arrow: return String(localized: "Drag to draw an arrow")
        case .rectangle: return String(localized: "Drag to draw a rectangle")
        case .ink: return String(localized: "Drag to draw freehand")
        }
    }

    // MARK: - 侧栏三态

    @ViewBuilder
    private func sidebarPane(_ model: PDFWorkbenchModel, tab: SidebarTab) -> some View {
        switch tab {
        case .outline:
            outlinePane(model)
        case .thumbnails:
            thumbnailsPane(model)
        case .annotations:
            annotationsPane(model)
        case .forms:
            formsPane(model)
        }
    }

    /// AcroForm 字段面板（v0.8.16；v0.9.6 勾选/单选/下拉）：提交即写、⌘S 落盘；
    /// 签名/按钮只读展示。
    private func formsPane(_ model: PDFWorkbenchModel) -> some View {
        let fields = model.formFields()
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Button(String(localized: "Import Values…")) { importFormValues(model) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(fields.isEmpty)
                    Button(String(localized: "Export Values…")) { exportFormValues(model) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(fields.isEmpty)
                    Button(String(localized: "Flatten Copy…")) { flattenFormCopy(model) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(fields.isEmpty)
                        .help(String(localized: "Bake the current values into a new PDF and remove the form widgets. Text will no longer be searchable."))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                if fields.isEmpty {
                    Text(String(localized: "No form fields in this PDF"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .padding(12)
                }
                ForEach(fields) { field in
                    VStack(alignment: .leading, spacing: 3) {
                        switch field.kind {
                        case .text:
                            TextField(field.name, text: Binding(
                                get: { field.annotation.widgetStringValue ?? "" },
                                set: { model.setFormValue(field.annotation, value: $0) }))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11))
                        case .checkbox, .radio:
                            Toggle(field.name, isOn: Binding(
                                get: { field.annotation.buttonWidgetState == .onState },
                                set: { model.setFormButton(field.annotation, on: $0) }))
                                .toggleStyle(.checkbox)
                                .font(.system(size: 10.5))
                                .disabled(field.isReadOnly)
                        case .choice:
                            if field.isReadOnly || field.options.isEmpty {
                                Text(field.value.isEmpty ? field.name : field.value)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            } else {
                                Picker(field.name, selection: Binding(
                                    get: { field.annotation.widgetStringValue ?? field.options[0] },
                                    set: { model.setFormChoice(field.annotation, value: $0) })) {
                                    ForEach(field.options, id: \.self) { option in
                                        Text(option).tag(option)
                                    }
                                }
                                .labelsHidden()
                                .font(.system(size: 10.5))
                            }
                        case .signature, .button:
                            Text(field.value)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        Text("p\(field.pageIndex + 1) · \(field.name)")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.requestGoToPage(field.pageIndex)
                    }
                }
            }
            .padding(.vertical, 6)
        }
        .alert(String(localized: "PDF Form Values"), isPresented: Binding(
            get: { formBulkMessage != nil },
            set: { if !$0 { formBulkMessage = nil } })) {
            Button(String(localized: "OK"), role: .cancel) { formBulkMessage = nil }
        } message: {
            Text(formBulkMessage ?? "")
        }
    }

    private func importFormValues(_ model: PDFWorkbenchModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .commaSeparatedText, .plainText]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let raw = try? String(contentsOf: url, encoding: .utf8) else { return }
        do {
            let values: [String: String]
            if url.pathExtension.lowercased() == "csv" {
                values = try PDFFormBulkCore.parseCSV(raw)
            } else {
                values = try PDFFormBulkCore.parseJSON(raw)
            }
            let plan = PDFFormBulkCore.plan(values: values, fields: model.bulkFields())
            guard plan.isValid else {
                formBulkMessage = plan.errors.joined(separator: "\n")
                return
            }
            let applied = model.applyBulk(plan)
            formBulkMessage = String(localized: "Filled \(applied) field(s). Save to write the PDF.")
        } catch {
            formBulkMessage = error.localizedDescription
        }
    }

    private func exportFormValues(_ model: PDFWorkbenchModel) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "pdf-form-values.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try PDFFormBulkCore.exportJSON(model.formValues()).write(
                to: url, atomically: true, encoding: .utf8)
            formBulkMessage = String(localized: "Exported to \(url.path)")
        } catch {
            formBulkMessage = error.localizedDescription
        }
    }

    private func outlinePane(_ model: PDFWorkbenchModel) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if model.outlineItems.isEmpty {
                    Text(String(localized: "No outline in this PDF"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .padding(12)
                }
                ForEach(model.outlineItems) { item in
                    Button {
                        if let dest = item.destination {
                            model.requestGoToDestination(dest)
                        }
                    } label: {
                        Text(item.label)
                            .font(.system(size: 10.5))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 10 + CGFloat(item.indent) * 12)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.primary)
                }
            }
            .padding(.vertical, 6)
        }
    }

    private func thumbnailsPane(_ model: PDFWorkbenchModel) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(0..<model.pageCount, id: \.self) { index in
                        thumbnailCell(model, index: index)
                            .id(index)
                    }
                }
                .padding(.vertical, 8)
            }
            .onChange(of: model.pageIndex) { _, new in
                proxy.scrollTo(new, anchor: .center)
            }
        }
    }

    private func thumbnailCell(_ model: PDFWorkbenchModel, index: Int) -> some View {
        let image = model.thumbnail(for: index, width: 150) { thumbnailTick += 1 }
        return VStack(spacing: 3) {
            Group {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.secondary.opacity(0.1))
                        .aspectRatio(3 / 4, contentMode: .fit)
                }
            }
            .frame(width: 150)
            .overlay(
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(model.pageIndex == index ? appAccent : Color.clear, lineWidth: 2))
            .contextMenu { pageMenu(model, index: index) }
            Text("\(index + 1)")
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(model.pageIndex == index ? AnyShapeStyle(appAccent) : AnyShapeStyle(.tertiary))
        }
        .contentShape(Rectangle())
        .onTapGesture {
            model.requestGoToPage(index)
        }
    }

    /// 缩略图右键：旋转 / 提取本页 / 插入其他 PDF 页面 / 上下移动 / 删除。
    private func pageMenu(_ model: PDFWorkbenchModel, index: Int) -> some View {
        Group {
            Button(String(localized: "Rotate 90°")) { model.rotatePage(index) }
            Button(String(localized: "Extract page as PDF…")) { extractPage(model, index: index) }
            Divider()
            Button(String(localized: "Insert Pages from PDF…")) {
                pickInsertPDF(model, index: index)
            }
            .accessibilityIdentifier("pdf.page.insert")
            Button(String(localized: "Move up")) {
                if index > 0 { model.movePage(from: index, to: index - 1) }
            }
            .disabled(index == 0)
            Button(String(localized: "Move down")) {
                if index < model.pageCount - 1 { model.movePage(from: index, to: index + 1) }
            }
            .disabled(index == model.pageCount - 1)
            Divider()
            Button(String(localized: "Delete page"), role: .destructive) { model.deletePage(index) }
                .disabled(model.pageCount <= 1)
        }
    }

    /// 选另一份本地 PDF 后打开插入 Sheet（v0.9.45 O-18）；不直接改文件。
    private func pickInsertPDF(_ model: PDFWorkbenchModel, index: Int) {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Insert Pages from PDF…")
        panel.allowedContentTypes = [.pdf]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            insertRequest = PDFPageInsertRequest(model: model,
                                                 sourceURL: url,
                                                 clickedPageIndex: index)
        }
    }

    private func flattenFormCopy(_ model: PDFWorkbenchModel) {
        if let refusal = model.formFlattenRefusal {
            formBulkMessage = refusal.message
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = PDFFormFlattenCore.outputName(model.suggestedName)
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        if model.flattenForm(to: dest) != nil {
            formBulkMessage = String(localized: "Form-flattened copy → \(dest.lastPathComponent). Widgets are removed and text is no longer searchable.")
        } else {
            formBulkMessage = String(localized: "Could not export a form-flattened copy")
        }
    }

    /// 涂黑副本（v0.9.21 ⑦-1b）：矩形工具画的框 = 涂黑区域；一个框都没有时提示先画。
    /// 头部导出菜单的菜单项（v0.9.21 ⑦-1b 起含涂黑 / 水印 / 密码）；也是它的无障碍子元素。
    @ViewBuilder
    private func exportActions(_ model: PDFWorkbenchModel) -> some View {
        Button(String(localized: "Export Redacted Copy…")) {
            requestRedactedCopy(model)
        }
        .accessibilityIdentifier("pdf-export-redacted")
        Button(String(localized: "Export Flattened Copy…")) {
            exportFlattened(model)
        }
        .accessibilityIdentifier("pdf-export-flattened")
        Button(String(localized: "Make Searchable Copy…")) {
            exportSearchable(model)
        }
        .accessibilityIdentifier("pdf-export-searchable")
        Button(String(localized: "Compress…")) { securitySheet = .compress }
            .accessibilityIdentifier("pdf-export-compress")
        Button(String(localized: "Export Clean Copy…")) {
            guard model.fileURL != nil else {
                model.statusNote = String(localized: "This PDF has no file on disk")
                return
            }
            showCleanup = true
        }
        .accessibilityIdentifier("pdf-export-clean")
        Divider()
        Button(String(localized: "Compare with PDF…")) { pickComparePDF() }
            .accessibilityIdentifier("pdf-export-compare")
        Divider()
        Button(String(localized: "Add Watermark…")) { securitySheet = .watermark }
            .accessibilityIdentifier("pdf-export-watermark")
        Button(String(localized: "Set Open Password…")) { securitySheet = .password }
            .accessibilityIdentifier("pdf-export-password")
    }

    private func pickComparePDF() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Compare with PDF")
        panel.allowedContentTypes = [.pdf]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            compareRequest = PDFCompareRequest(url: url)
        }
    }

    /// 压缩到新文件（v0.9.23 ⑦-2）：不覆盖源；报告省下多少。
    private func compressPDF(_ model: PDFWorkbenchModel, presetID: String) -> String? {
        guard let source = model.fileURL else {
            return String(localized: "This PDF has no file on disk.")
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = source.deletingPathExtension().lastPathComponent
            + "-compressed.pdf"
        guard panel.runModal() == .OK, let destination = panel.url else { return nil }
        do {
            let report = try PDFCompressor.compress(input: source, output: destination,
                                                    presetID: presetID)
            let saved = Int(report.savedPercent.rounded())
            model.statusNote = String(localized: "Compressed copy saved")
                + ": \(destination.lastPathComponent) (saved \(saved)%)"
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func requestRedactedCopy(_ model: PDFWorkbenchModel) {
        if let refusal = model.formFlattenRefusal {
            model.statusNote = refusal.message
            return
        }
        guard model.redactionCandidates().rects > 0 else {
            model.statusNote = String(localized: "Draw rectangles over what to black out, then export again")
            return
        }
        pendingRedact = true
    }

    private func exportFlattened(_ model: PDFWorkbenchModel) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "\(model.suggestedName)-flattened.pdf"
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        if model.flattenAnnotations(to: dest) != nil {
            model.statusNote = String(localized: "Flattened copy → \(dest.lastPathComponent)")
        } else {
            model.statusNote = String(localized: "Could not export a flattened copy")
        }
    }

    private func exportSearchable(_ model: PDFWorkbenchModel) {
        // 用这个视图自己的文件（v0.9.19 F13）：全局登记的是最后打开的那份，
        // 多窗口/多标签时会 OCR 到别的 PDF。
        guard let source = model.fileURL else {
            model.statusNote = String(localized: "This PDF has no file on disk")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "\(model.suggestedName)-searchable.pdf"
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        model.statusNote = String(localized: "Running OCR…")
        Task { @MainActor in
            let outcome = await Task.detached {
                Result { try SearchablePDFWriter.makeSearchable(
                    from: source, to: dest) }
            }.value
            switch outcome {
            case .success(let result):
                model.statusNote = String(localized:
                    "Searchable copy → \(dest.lastPathComponent) (\(result.pages) pages)")
            case .failure(let error):
                model.statusNote = error.localizedDescription
            }
        }
    }

    private func extractPage(_ model: PDFWorkbenchModel, index: Int) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(model.suggestedName)-p\(index + 1).pdf"
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        if model.extractPage(index, to: dest) {
            model.statusNote = String(localized: "Page exported → \(dest.lastPathComponent)")
        }
    }

    private func annotationsPane(_ model: PDFWorkbenchModel) -> some View {
        let items = model.allAnnotations()
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if items.isEmpty {
                    Text(String(localized: "No annotations yet — pick a tool above"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .padding(12)
                }
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(annotionPreview(item.annotation))
                            .font(.system(size: 10.5))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("p\(item.pageIndex + 1) · \(kindName(item.annotation))")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button(String(localized: "Save to Excerpts")) {
                            saveAnnotationToExcerpts(model, item: item)
                        }
                        Divider()
                        Button(String(localized: "Delete annotation"), role: .destructive) {
                            model.removeAnnotation(item.annotation, pageIndex: item.pageIndex)
                        }
                    }
                    .onTapGesture {
                        model.requestGoToPage(item.pageIndex)
                    }
                }
            }
            .padding(.vertical, 6)
        }
    }

    /// 批注收进摘录库（v0.8.17）：文本内容 + 页码引用；空内容批注跳过。
    private func saveAnnotationToExcerpts(_ model: PDFWorkbenchModel,
                                          item: (annotation: PDFAnnotation, pageIndex: Int)) {
        let text = (item.annotation.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            model.statusNote = String(localized: "Nothing to save (shape annotations carry no text)")
            return
        }
        ExcerptStore.shared.add(
            kind: .pdfAnnotation,
            title: "\(fileName) · p\(item.pageIndex + 1)",
            source: fileURL.path,
            content: text)
        model.statusNote = String(localized: "Saved to Excerpts")
    }

    private func annotionPreview(_ a: PDFAnnotation) -> String {
        let text = (a.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "…" : text
    }

    private func kindName(_ a: PDFAnnotation) -> String {
        switch a.type ?? "" {
        case "Highlight": return String(localized: "Highlight")
        case "Underline": return String(localized: "Underline")
        case "FreeText": return String(localized: "Note")
        case "Line": return String(localized: "Arrow")
        case "Square": return String(localized: "Rectangle")
        default: return a.type ?? "Unknown"
        }
    }

    // MARK: - 查找条

    private func searchBar(_ model: PDFWorkbenchModel) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            TextField(String(localized: "Find in PDF"), text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .frame(width: 180)
                .onSubmit {
                    model.runSearch(searchQuery)
                    submitSearch(model, offset: model.search.matches.isEmpty ? 0 : 1)
                }
                .onChange(of: searchQuery) { _, q in
                    // 防抖（v0.8.21 查缺补漏）：findString 全文档扫描，
                    // 逐键跑在大 PDF 上会卡手——250ms 静默后才查。
                    searchDebounceTask?.cancel()
                    searchDebounceTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(250))
                        guard !Task.isCancelled else { return }
                        model.runSearch(q)
                    }
                }
            if !model.search.matches.isEmpty {
                Text("\(model.search.current + 1)/\(model.search.matches.count)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                Button {
                    submitSearch(model, offset: -1)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.plain)
                Button {
                    submitSearch(model, offset: 1)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.plain)
            } else if !model.search.query.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(String(localized: "No matches"))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            Button {
                searchVisible = false
                searchQuery = ""
                model.runSearch("")
                model.clearSearchSelection()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(.regularMaterial).shadow(radius: 3))
        .padding(.top, 8)
    }

    private func submitSearch(_ model: PDFWorkbenchModel, offset: Int) {
        if let sel = model.selectMatch(at: model.search.current + offset) {
            model.requestSelect(sel)
        }
    }

    // MARK: - 便签输入层

    private func noteInputSheet(_ model: PDFWorkbenchModel, pending: PDFWorkbenchModel.PendingNote) -> some View {
        VStack(spacing: 8) {
            Text(String(localized: "Text note — page \(pending.pageIndex + 1)"))
                .font(.system(size: 11, weight: .medium))
            TextField(String(localized: "Note text"), text: $noteText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .frame(width: 240)
                .onSubmit { commitNote(model, pending: pending) }
            HStack(spacing: 8) {
                Button(String(localized: "Cancel")) {
                    noteText = ""
                    model.pendingNote = nil
                }
                .keyboardShortcut(.cancelAction)
                Button(String(localized: "Add")) { commitNote(model, pending: pending) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(.regularMaterial).shadow(radius: 6))
    }

    /// 选区上白板（v0.8.15 融合）：文本块带页码引用（from:"pdf-selection"
    /// 语义），与网页选区/截图上板同管线。
    private func sendSelectionToWhiteboard(_ model: PDFWorkbenchModel) {
        guard let selection = model.currentSelectionWithPage() else {
            model.statusNote = String(localized: "Select text first")
            return
        }
        let block = WhiteboardBlock(
            type: WhiteboardBlock.Kind.note,
            title: String(localized: "\(fileName) · p\(selection.pageIndex + 1)"),
            content: selection.text)
        WhiteboardStore.shared.append(
            [block],
            title: String(localized: "PDF selection"),
            conversationID: AgentScheduler.shared.deliveryTarget?.conversationId?.uuidString)
        model.statusNote = String(localized: "Sent to the whiteboard")
    }

    private func commitNote(_ model: PDFWorkbenchModel, pending: PDFWorkbenchModel.PendingNote) {
        let text = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, let page = model.document.page(at: pending.pageIndex) {
            model.addNote(text, page: page, point: pending.point)
        }
        noteText = ""
        model.pendingNote = nil
    }
}

/// 底部状态提示浮层（v0.9.21 ⑦-1b 抽出）。查看器用 `@State` 持有模型，SwiftUI 不订阅它的
/// `@Published`——只改 `statusNote` 的操作（涂黑前置检查、加密 / 锁定的拒绝原因）界面不重绘，
/// 提示要等别的状态变化才冒出来，自动消失同样不重绘。这里直接观察模型，浮层自己跟着变。
private struct PDFStatusNoteOverlay: View {
    @ObservedObject var model: PDFWorkbenchModel

    var body: some View {
        if let note = model.statusNote {
            Text(note)
                .font(.system(size: 10.5))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(.regularMaterial))
                .padding(.bottom, 10)
                .transition(.opacity)
        }
    }
}

// MARK: - PDFKit 包装（含批注绘制的鼠标拦截）

/// PDFView 子类：按当前工具拦截鼠标——arrow/rectangle 拖拽绘制、note 点击落点、
/// highlight/underline 在 mouseUp 后把选区交给模型。其余情况走默认选择/滚动。
final class PDFWorkbenchMouseView: PDFView {
    var annotationTool: PDFWorkbenchModel.AnnotationTool = .none
    var onNoteTapped: ((PDFPage, CGPoint, Int) -> Void)?
    var onSelectionSettled: (() -> Void)?
    var onScaleChanged: (() -> Void)?
    var onPageChanged: (() -> Void)?
    var onShapeDrawn: ((PDFPage, CGPoint, CGPoint) -> Void)?
    var onInkDrawn: ((PDFPage, [CGPoint]) -> Void)?

    private var dragStart: (page: PDFPage, point: CGPoint)?
    private var inkPage: PDFPage?
    private var inkPoints: [CGPoint] = []
    private var didDrag = false

    /// ⌘C 段落化复制（v0.8.18）：PDF 文本层按视觉行断行，原样复制满行
    /// 硬换行——重排后进剪贴板；原样复制走 ⇧⌘C（视图层的隐藏按钮）。
    override func copy(_ sender: Any?) {
        guard let text = currentSelection?.string, !text.isEmpty else {
            super.copy(sender)
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(TextParagraphize.paragraphized(text), forType: .string)
    }

    override func mouseDown(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        switch annotationTool {
        case .note:
            if let page = page(for: location, nearest: true) {
                let pagePoint = convert(location, to: page)
                onNoteTapped?(page, pagePoint, document?.index(for: page) ?? 0)
            }
            return
        case .arrow, .rectangle:
            if let page = page(for: location, nearest: true) {
                dragStart = (page, convert(location, to: page))
                didDrag = false
            }
            return
        case .ink:
            if let page = page(for: location, nearest: true) {
                inkPage = page
                inkPoints = [convert(location, to: page)]
                didDrag = false
            }
            return
        case .none, .highlight, .underline:
            super.mouseDown(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if dragStart != nil {
            didDrag = true
            return   // 绘制中不给 PDFView 做滚动
        }
        if let page = inkPage {
            didDrag = true
            let location = convert(event.locationInWindow, from: nil)
            inkPoints.append(convert(location, to: page))
            return
        }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if let page = inkPage {
            inkPage = nil
            let points = inkPoints
            inkPoints = []
            if didDrag, points.count >= 2 {
                onInkDrawn?(page, points)
            }
            return
        }
        if let start = dragStart {
            dragStart = nil
            let location = convert(event.locationInWindow, from: nil)
            // 几乎没拖动视为误触，忽略（防小点）；真拖了才落形状。
            if didDrag, let page = page(for: location, nearest: true) {
                let end = convert(location, to: page)
                onShapeDrawn?(page, start.point, end)
            }
            return
        }
        super.mouseUp(with: event)
        if annotationTool == .highlight || annotationTool == .underline {
            onSelectionSettled?()
        }
    }
}

private struct PDFKitRepresentedView: NSViewRepresentable {
    let model: PDFWorkbenchModel
    @Binding var zoom: CGFloat
    var twoUp = false

    func makeNSView(context: Context) -> PDFWorkbenchMouseView {
        let view = PDFWorkbenchMouseView()
        view.autoScales = true
        view.displayMode = twoUp ? .twoUpContinuous : .singlePageContinuous
        view.document = model.document
        context.coordinator.view = view
        model.attachedView = view

        // 闭包在 make 时捕获 model（@State 常驻实例）与 zoom binding（引用语义）；
        // 回调全部发自主线程（鼠标事件 / 主线程通知），直接读写即可。
        view.onScaleChanged = { [weak view] in
            guard let view else { return }
            zoom = view.scaleFactor
        }
        view.onPageChanged = { [weak view] in
            guard let view, let page = view.currentPage,
                  let idx = view.document?.index(for: page) else { return }
            model.updatePageIndex(idx)
        }
        view.onSelectionSettled = { [weak view] in
            view?.window?.makeFirstResponder(view)
            model.annotateSelection(view?.currentSelection)
        }
        view.onNoteTapped = { [weak view] _, point, index in
            guard view != nil else { return }
            model.pendingNote = .init(pageIndex: index, point: point)
        }
        view.onShapeDrawn = { page, from, to in
            model.addShape(model.tool, page: page, from: from, to: to)
        }
        view.onInkDrawn = { page, points in
            model.addInk(page: page, points: points)
        }

        // 缩放**双向**：按钮/代码写 scaleFactor；捏合/⌘滚轮经通知回写 @State。
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.scaleChanged),
            name: .PDFViewScaleChanged, object: view)
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.pageChanged),
            name: .PDFViewPageChanged, object: view)
        return view
    }

    func updateNSView(_ view: PDFWorkbenchMouseView, context: Context) {
        if view.document !== model.document { view.document = model.document }
        view.annotationTool = model.tool
        let mode: PDFDisplayMode = twoUp ? .twoUpContinuous : .singlePageContinuous
        if view.displayMode != mode { view.displayMode = mode }
        if abs(view.scaleFactor - zoom) > 0.01 {
            view.scaleFactor = zoom
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject {
        weak var view: PDFWorkbenchMouseView?
        @objc func scaleChanged() { view?.onScaleChanged?() }
        @objc func pageChanged() { view?.onPageChanged?() }
    }
}

extension PDFView {
    /// go(to:) 只接 PDFDestination——按页号跳转补一个便捷方法（跳到页面顶部）。
    func goToPageInDocument(_ index: Int) {
        guard let page = document?.page(at: index) else { return }
        let dest = PDFDestination(page: page, at: CGPoint(x: 0, y: page.bounds(for: .mediaBox).height))
        go(to: dest)
    }
}
