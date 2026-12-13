import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NewTabPage: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var store: QuickDialStore
    @Binding var urlString: String
    var onNavigate: (String) -> Void
    @ObservedObject var suggestionModel: AddressSuggestionsModel
    /// 地址栏正在编辑时，本页的候补下拉让位——两份列表同时出现是用户报的
    /// "这两块不应该同时触发"。
    var isUrlBarEditing: Bool = false
    @ObservedObject var bookmarkStore: BookmarkStore
    @ObservedObject var historyStore: HistoryStore
    @ObservedObject private var jobs = JobStore.shared
    /// Observed (v0.9.18)：引擎切换后本页的引擎名与建议必须立即更新，
    /// 此前是普通 var，视图不重绘，看起来像"要重启才生效"。
    @ObservedObject var settings: Settings
    @State private var searchText = ""
    @State private var editingDial: QuickDial?
    @State private var editTitle = ""
    @State private var editURL = ""
    @FocusState private var searchFocused: Bool
    /// 搜索框在 `space` 里的 frame：候选列表按它对齐（同宽、同起点、紧贴下沿）。
    /// 之前是写死的 `maxWidth: 520` + `.padding(.top, 102)`——框宽 560、列表 520，
    /// 居中后两边各内缩 20pt（用户截图："列表比输入框窄一圈"）；102 也会随书签栏
    /// 开关漂移。
    @State private var searchFieldFrame: CGRect = .zero
    /// 本页根视图的全局原点（差值用，见下）。
    @State private var rootGlobalX: CGFloat = 0
    @State private var rootGlobalY: CGFloat = 0

    private let columns = [GridItem(.adaptive(minimum: 130, maximum: 160), spacing: 20)]
    private let contentMaxWidth: CGFloat = 980

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 56)

            searchField
                .padding(.bottom, 36)

            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    if !isSectionHidden(.quickDials) {
                        quickDialsSection

                        // 内置工具箱入口（v0.8.27）：desire://tools
                        Button {
                            onNavigate("desire://tools")
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "wrench.and.screwdriver.fill")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(appAccent)
                                    .frame(width: 30)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("内置工具箱")
                                        .font(.system(size: 13, weight: .semibold))
                                    Text("房贷 · JSON · 时间戳 · 二维码 … 43 个，全在本机")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.6))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.secondary.opacity(0.18), lineWidth: 0.5)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if !isSectionHidden(.reading) {
                        NewTabReadingSection(onNavigate: onNavigate,
                                             onHide: { hideSection(.reading) })
                    }
                    if !isSectionHidden(.feeds) {
                        NewTabFeedsSection(onNavigate: onNavigate,
                                           onOpenArticle: onNavigate,
                                           onHide: { hideSection(.feeds) })
                    }
                    if !isSectionHidden(.background), !jobs.active.isEmpty {
                        backgroundSection
                    }
                    if !isSectionHidden(.localFiles) {
                        localFilesSection
                    }
                    if !isSectionHidden(.recent), !historyStore.entries.isEmpty {
                        recentSection
                    }
                    if hiddenSectionsRaw.split(separator: ",").count == NewTabSection.allCases.count {
                        Button {
                            hiddenSectionsRaw = ""
                        } label: {
                            Label(String(localized: "Show all sections"), systemImage: "eye")
                                .font(.system(size: 11))
                                .foregroundStyle(appAccent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 48)
                .frame(maxWidth: contentMaxWidth, alignment: .center)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(backgroundGradient)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            if frame.minX != rootGlobalX || frame.minY != rootGlobalY {
                rootGlobalX = frame.minX
                rootGlobalY = frame.minY
            }
        }
        .overlay(alignment: .topLeading) {
            if searchFocused, !isUrlBarEditing, !suggestionModel.isEmpty, searchFieldFrame.width > 1 {
                AddressSuggestionsView(
                    // `maxWidth: nil` 是关键：视图内部默认把卡片卡在 520，不给它去掉，
                    // 卡片就会在下面那个"搜索框宽"的容器里左对齐、右边短一截
                    // （用户截图："很奇怪啊 这个要跟输入栏等宽"）。
                    maxWidth: nil,
                    model: suggestionModel,
                    engineName: settings.effectiveEngineName
                ) { sug in
                    suggestionModel.reset()
                    searchText = ""
                    onNavigate(sug.url)
                }
                // 与搜索框**同宽同起点**、紧贴其下沿（frame 实测，和地址栏一致）
                // 两者都按全局坐标测、这里取差值：不受"命名空间是否解析"影响，
                // 不会多出/少掉一段偏移（地址栏那处同理）。
                .frame(width: searchFieldFrame.width, alignment: .leading)
                .padding(.top, max(0, searchFieldFrame.maxY - rootGlobalY))
                .padding(.leading, max(0, searchFieldFrame.minX - rootGlobalX))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .popover(item: $editingDial) { dial in
            editForm(dial: dial)
        }
    }

    // MARK: - Search

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("搜索或输入网址", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($searchFocused)
                .onSubmit { submitSearch() }
                // ↑/↓ 在候选列表里选、Esc 收起列表。此前**完全没有键盘处理**
                // （模型和列表都支持高亮，只是没人调用），用户报"不能用键盘上下选择"。
                // 注：`.onKeyPress` 的回调在 SwiftUI 更新事务里执行，直接改 model 会报
                // "Publishing changes from within view updates"（见 AGENTS.md），
                // 所以这里跳一帧再写。
                .onKeyPress(.upArrow) { moveSelection(-1) }
                .onKeyPress(.downArrow) { moveSelection(1) }
                .onKeyPress(.escape) {
                    guard !suggestionModel.isEmpty else { return .ignored }
                    Task { @MainActor in suggestionModel.reset() }
                    return .handled
                }
                .onChange(of: searchText) { _, newValue in
                    if newValue.isEmpty {
                        suggestionModel.reset()
                    } else {
                        suggestionModel.build(query: newValue, settings: settings, bookmarks: bookmarkStore, history: historyStore)
                    }
                }
                .onChange(of: settings.effectiveEngineName) { _, _ in
                    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !query.isEmpty else { return }
                    suggestionModel.build(query: query, settings: settings,
                                          bookmarks: bookmarkStore, history: historyStore)
                }
                .onChange(of: searchFocused) { _, focused in
                    if !focused { suggestionModel.reset() }
                }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 560)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            if frame != searchFieldFrame { searchFieldFrame = frame }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor).opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.secondary.opacity(0.18), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
    }

    // MARK: - Quick Dials

    private var quickDialsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(title: "常用网站", icon: "square.grid.2x2", section: .quickDials)

            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(Array(store.dials.enumerated()), id: \.element.id) { index, dial in
                    QuickDialCard(
                        dial: dial,
                        index: index,
                        onNavigate: {
                            urlString = dial.url
                            onNavigate(dial.url)
                        },
                        onEdit: {
                            editingDial = dial
                            editTitle = dial.title
                            editURL = dial.url
                        },
                        onDelete: { store.delete(id: dial.id) },
                        onDragProvider: { NSItemProvider(object: NSString(string: "\(index)")) },
                        onDropAt: { target in
                            DialDropDelegate(targetIndex: target, store: store)
                        }
                    )
                }

                addButton
            }
        }
    }

    private var addButton: some View {
        VStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .light))
            Text("添加")
                .font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(.secondary)
        .frame(width: 130, height: 124)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(
                    Color.secondary.opacity(0.28),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture {
            editingDial = QuickDial(title: "", url: "")
            editTitle = ""
            editURL = ""
        }
    }

    // MARK: - Recent

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(title: "最近访问", icon: "clock", section: .recent)

            VStack(spacing: 6) {
                ForEach(recentEntries) { entry in
                    RecentVisitedCard(entry: entry) {
                        onNavigate(entry.url)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func localFileCard(_ entry: RecentLocalFiles.Entry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "doc")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(entry.filename)
                .font(.system(size: 12))
                .lineLimit(1)
            Spacer()
            Text(entry.kind)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
        .contentShape(Rectangle())
        .contextMenu {
            Button(String(localized: "Open")) { onNavigate(entry.url) }
            // 重命名（v0.8.18 基础件 5）：同名冲突/存在性校验，
            // 改名后台账换 URL（对应磁盘 .bak 一并跟名）。
            Button(String(localized: "Rename…")) { renameEntry(entry) }
            // 转换为…（v0.8.15 融合）：DocumentConvert 管道（与 Agent
            // convertDocument 工具共用），产物落源目录旁并入账。
            convertMenu(entry)
            // PDF 合并/拆分（v0.8.16）：PDFWorkbenchModel 静态管道。
            if entry.filename.lowercased().hasSuffix(".pdf") {
                Button(String(localized: "Merge with other PDFs…")) { mergePDF(entry) }
                Button(String(localized: "Split / extract pages…")) { splitPDF(entry) }
            }
            // 压缩为 zip（v0.8.14 基础件 5）：UI 侧补齐（Agent 侧 zipFiles 已通）。
            if entry.kind != "archive" {
                Button(String(localized: "Compress to zip…")) { compressToZip(entry) }
            }
            Divider()
            Button(String(localized: "Remove from list"), role: .destructive) {
                RecentLocalFiles.remove(urlString: entry.url)
            }
        }
    }

    /// 「转换为…」子菜单（v0.8.15）：按源类型列目标格式。
    private func convertTargets(for ext: String) -> [String] {
        switch ext {
        case "pdf": return ["md", "txt", "docx", "rtf", "html"]
        case "docx", "doc", "rtf", "rtfd", "odt", "html", "htm": return ["pdf"]
        case "png", "jpg", "jpeg", "heic", "tiff", "gif", "webp": return ["pdf"]
        case "csv": return ["md", "tsv", "xlsx"]
        case "tsv": return ["md", "csv", "xlsx"]
        case "xlsx": return ["md", "csv", "tsv"]
        case "pptx": return ["md", "txt", "html", "docx", "rtf", "pdf"]
        case "json", "jsonl", "ndjson": return ["md", "txt", "csv", "xlsx"]
        default: return []
        }
    }

    @ViewBuilder
    private func convertMenu(_ entry: RecentLocalFiles.Entry) -> some View {
        let targets = convertTargets(for: (entry.filename as NSString).pathExtension.lowercased())
        if !targets.isEmpty {
            Menu(String(localized: "Convert to…")) {
                ForEach(targets, id: \.self) { target in
                    Button("\(target.uppercased())…") { convertEntry(entry, format: target) }
                }
            }
        }
    }

    /// 重命名（v0.8.18 基础件 5）：同名冲突/目标存在性校验 → 磁盘
    /// moveItem（.bak 跟名）→ 台账换 URL → 视图自动刷新。
    private func renameEntry(_ entry: RecentLocalFiles.Entry) {
        guard let src = URL(string: entry.url),
              FileManager.default.fileExists(atPath: src.path) else { return }
        let oldName = src.lastPathComponent
        let alert = NSAlert()
        alert.messageText = String(localized: "Rename \(oldName)")
        alert.informativeText = String(localized: "New file name (extension kept on .bak too)")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        input.stringValue = oldName
        alert.accessoryView = input
        alert.addButton(withTitle: String(localized: "Rename"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let newName = input.stringValue.trimmingCharacters(in: .whitespaces)
        guard !newName.isEmpty, newName != oldName else { return }
        guard newName != oldName, !newName.contains("/") else {
            let bad = NSAlert()
            bad.messageText = String(localized: "Invalid name")
            bad.runModal()
            return
        }
        let dest = src.deletingLastPathComponent().appendingPathComponent(newName)
        guard !FileManager.default.fileExists(atPath: dest.path) else {
            let clash = NSAlert()
            clash.messageText = String(localized: "A file named \(newName) already exists")
            clash.runModal()
            return
        }
        do {
            try FileManager.default.moveItem(at: src, to: dest)
            // .bak 备份跟名（视图保存口径的伴生件）。
            let bakExt = (oldName as NSString).pathExtension + ".bak"
            let oldBak = src.deletingLastPathComponent()
                .appendingPathComponent((oldName as NSString).deletingPathExtension)
                .appendingPathExtension(bakExt)
            if FileManager.default.fileExists(atPath: oldBak.path) {
                let newBak = dest.deletingLastPathComponent()
                    .appendingPathComponent((newName as NSString).deletingPathExtension)
                    .appendingPathExtension(bakExt)
                try? FileManager.default.moveItem(at: oldBak, to: newBak)
            }
            RecentLocalFiles.remove(urlString: entry.url)
            RecentLocalFiles.record(url: dest)
        } catch {
            let fail = NSAlert()
            fail.messageText = String(localized: "Rename failed")
            fail.informativeText = error.localizedDescription
            fail.runModal()
        }
    }

    /// 合并 PDF（v0.8.16）：本文件在前，选中的其他 PDF 按选择顺序接在后面。
    private func mergePDF(_ entry: RecentLocalFiles.Entry) {
        guard let first = URL(string: entry.url) else { return }
        let open = NSOpenPanel()
        open.allowedContentTypes = [.pdf]
        open.allowsMultipleSelection = true
        open.canChooseDirectories = false
        open.message = String(localized: "Pick PDFs to append after \(entry.filename) (in selection order)")
        guard open.runModal() == .OK, !open.urls.isEmpty else { return }
        let save = NSSavePanel()
        save.nameFieldStringValue = "merged.pdf"
        save.allowedContentTypes = [.pdf]
        guard save.runModal() == .OK, let dest = save.url else { return }
        if let pages = PDFWorkbenchModel.merge(files: [first] + open.urls, to: dest) {
            RecentLocalFiles.record(url: dest)
            NSWorkspace.shared.activateFileViewerSelecting([dest])
            let alert = NSAlert()
            alert.messageText = String(localized: "Merged \(pages) page(s) → \(dest.lastPathComponent)")
            alert.runModal()
        } else {
            let alert = NSAlert()
            alert.messageText = String(localized: "Merge failed")
            alert.informativeText = String(localized: "One of the files may be unreadable or password-protected.")
            alert.runModal()
        }
    }

    /// 拆分/提取页码范围（v0.8.16）："1-3,5" → 新 PDF（PageRangeParser 1-based）。
    private func splitPDF(_ entry: RecentLocalFiles.Entry) {
        guard let src = URL(string: entry.url) else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Extract pages from \(entry.filename)")
        alert.informativeText = String(localized: "1-based page ranges, e.g. 1-3,7 (comma separated)")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        input.placeholderString = "1-3,7"
        alert.accessoryView = input
        alert.addButton(withTitle: String(localized: "Extract"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let spec = input.stringValue.trimmingCharacters(in: .whitespaces)
        guard !spec.isEmpty else { return }
        let base = (entry.filename as NSString).deletingPathExtension
        let save = NSSavePanel()
        save.nameFieldStringValue = "\(base)-pages.pdf"
        save.allowedContentTypes = [.pdf]
        guard save.runModal() == .OK, let dest = save.url else { return }
        if let pages = PDFWorkbenchModel.extractPages(from: src, spec: spec, to: dest) {
            RecentLocalFiles.record(url: dest)
            NSWorkspace.shared.activateFileViewerSelecting([dest])
            let done = NSAlert()
            done.messageText = String(localized: "Extracted \(pages) page(s) → \(dest.lastPathComponent)")
            done.runModal()
        } else {
            let fail = NSAlert()
            fail.messageText = String(localized: "Extraction failed")
            fail.informativeText = String(localized: "Check the page range (the file may also be password-protected).")
            fail.runModal()
        }
    }

    /// 转换在后台跑（文档→PDF 离屏渲染需数秒），成功入账并在 Finder 选中。
    private func convertEntry(_ entry: RecentLocalFiles.Entry, format: String) {
        guard let src = URL(string: entry.url) else { return }
        let dest = src.deletingPathExtension().appendingPathExtension(format)
        Task { @MainActor in
            let outcome = await DocumentConvert.convert(sources: [src], format: format, to: dest)
            if outcome.ok {
                RecentLocalFiles.record(url: dest)
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            } else {
                let alert = NSAlert()
                alert.messageText = String(localized: "Conversion failed")
                alert.informativeText = outcome.message
                alert.runModal()
            }
        }
    }

    /// 压缩为 zip（v0.8.14 基础件 5）：ditto -c -k 同目录落同名 zip。
    /// 后台执行 + 有界等待（v0.9.21 ⑧-1）：此前 ditto + waitUntilExit() 同步等在主线程上，
    /// 压缩大目录时新标签页整块卡住，卡住的挂载则永久挂起。
    private func compressToZip(_ entry: RecentLocalFiles.Entry) {
        let src = URL(string: entry.url)?.path ?? ""
        guard FileManager.default.fileExists(atPath: src) else { return }
        let dest = (src as NSString).deletingPathExtension + ".zip"
        let arguments = ["-c", "-k", src, dest]
        Task {
            let zipped = try? await Task.detached(priority: .utility) {
                try ProcessTimeout.run(executable: URL(fileURLWithPath: "/usr/bin/ditto"),
                                       arguments: arguments, timeout: 300)
            }.value
            guard zipped?.status == 0 else { return }
            onNavigate(URL(fileURLWithPath: dest).absoluteString)
        }
    }

    private var recentEntries: [RecentEntry] {
        historyStore.entries.prefix(8).map { entry in
            RecentEntry(
                id: entry.id,
                title: entry.title.isEmpty ? (URL(string: entry.url)?.host ?? entry.url) : entry.title,
                url: entry.url,
                host: URL(string: entry.url)?.host ?? entry.url
            )
        }
    }

    // MARK: - 最近本地文件（v0.8.12 基础件 10）

    /// 最近文件过滤（v0.8.17 基础件 5）：仅当文件多于 3 个才显示输入框。
    @State private var localFileFilter = ""
    /// 组件开关（v0.8.19 基础件 1）：隐藏的区块键集（UserDefaults 持久化）。
    @AppStorage("newtab.hiddenSections", store: AppPrefs.defaults) private var hiddenSectionsRaw = ""

    /// 后台任务（v0.8.39）：运行中最多 3 条，点开统一 Jobs 面板。
    private var backgroundSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(title: String(localized: "Running in Background"),
                          icon: "square.stack.3d.up", section: .background)
            VStack(spacing: 0) {
                ForEach(Array(jobs.active.prefix(3))) { job in
                    Button {
                        NotificationCenter.default.post(name: .openJobsPanel, object: nil)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: job.kind.icon)
                                .font(.system(size: 12))
                                .foregroundStyle(appAccent)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(job.title)
                                    .font(.system(size: 12))
                                    .lineLimit(1)
                                if let progress = job.progress {
                                    ProgressView(value: progress)
                                        .progressViewStyle(.linear)
                                        .frame(maxWidth: 280)
                                } else {
                                    Text(job.detail.isEmpty ? job.state.label : job.detail)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Text(job.state.label)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if job.id != jobs.active.prefix(3).last?.id {
                        Divider().opacity(0.3)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.6))
            )
        }
    }

    private var localFilesSection: some View {
        let all = RecentLocalFiles.load()
        let entries = all.prefix(8).filter { entry in
            let q = localFileFilter.trimmingCharacters(in: .whitespaces)
            return q.isEmpty || entry.filename.localizedCaseInsensitiveContains(q)
        }
        return Group {
            if all.count > 3 {
                VStack(alignment: .leading, spacing: 14) {
                    sectionHeader(title: "最近本地文件", icon: "doc.on.doc", section: .localFiles)
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                        TextField(String(localized: "Filter files…"), text: $localFileFilter)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11))
                        if !localFileFilter.isEmpty {
                            Button { localFileFilter = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
                    if entries.isEmpty {
                        Text(String(localized: "No files match"))
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                            .padding(.vertical, 6)
                    }
                    VStack(spacing: 6) {
                        ForEach(entries) { entry in
                            localFileCard(entry)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if !all.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    sectionHeader(title: "最近本地文件", icon: "doc.on.doc", section: .localFiles)
                    VStack(spacing: 6) {
                        ForEach(all.prefix(8)) { entry in
                            localFileCard(entry)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - 今日阅读（订阅，v0.8.45）

    /// 新标签页"今日阅读"卡：最新未读文章 top 5；点开 = 当前标签阅读模式。
    /// 无订阅或全读时整卡隐藏（不占位）。
    private struct NewTabFeedsSection: View {
        @Environment(\.appAccent) private var appAccent
        @ObservedObject private var store = FeedStore.shared

        let onNavigate: (String) -> Void
        let onOpenArticle: (String) -> Void
        let onHide: () -> Void

        private var latest: [FeedItem] {
            store.articles(for: nil, unreadOnly: true).prefix(5).map { $0 }
        }

        var body: some View {
            if latest.isEmpty == false {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 6) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(String(localized: "Today's Reading"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                        Text(verbatim: "\(store.unreadCount())")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(appAccent)
                        Spacer()
                    }
                    .contextMenu {
                        Button(String(localized: "Hide this section")) { onHide() }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(latest) { article in
                            Button {
                                store.markRead(article.id)
                                if let link = article.link {
                                    onOpenArticle(link)
                                }
                            } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    Circle()
                                        .fill(appAccent)
                                        .frame(width: 6, height: 6)
                                        .padding(.top, 4)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(article.title)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        HStack(spacing: 5) {
                                            Text(store.feed(url: article.feedURL)?.title ?? "")
                                                .foregroundStyle(appAccent.opacity(0.8))
                                            Text(article.displayDate.formatted(date: .abbreviated,
                                                                               time: .shortened))
                                                .foregroundStyle(.tertiary)
                                        }
                                        .font(.system(size: 9.5))
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8)
                        .fill(Color.secondary.opacity(0.06)))
                }
            }
        }
    }

    // MARK: - Section Header

    /// 可隐藏区块（v0.8.19 基础件 1）。
    enum NewTabSection: String, CaseIterable {
        case quickDials, reading, feeds, background, localFiles, recent

        var title: String {
            switch self {
            case .quickDials: String(localized: "Quick Sites")
            case .reading: String(localized: "Continue Reading")
            case .feeds: String(localized: "Today's Reading")
            case .background: String(localized: "Running in Background")
            case .localFiles: String(localized: "Recent Files")
            case .recent: String(localized: "Recent Visits")
            }
        }
    }

    private func isSectionHidden(_ section: NewTabSection) -> Bool {
        hiddenSectionsRaw.split(separator: ",").contains(Substring(section.rawValue))
    }

    private func hideSection(_ section: NewTabSection) {
        var keys = hiddenSectionsRaw.split(separator: ",").map(String.init)
        if !keys.contains(section.rawValue) { keys.append(section.rawValue) }
        hiddenSectionsRaw = keys.joined(separator: ",")
    }

    private func sectionHeader(title: String, icon: String, section: NewTabSection? = nil) -> some View {
        Group {

        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
        }
        .contextMenu {
            if let section {
                Button(String(localized: "Hide this section")) { hideSection(section) }
            }
        }
    }

    }

    // MARK: - Background

    private var backgroundGradient: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [
                    appAccent.opacity(0.06),
                    .clear
                ],
                startPoint: .top,
                endPoint: .center
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - Actions

    /// 候选列表内的键盘选择。返回 `.handled` 才不让方向键去动光标；
    /// 列表为空时交还给文本域（跟地址栏那边的约定一致）。
    private func moveSelection(_ delta: Int) -> KeyPress.Result {
        guard !suggestionModel.isEmpty else { return .ignored }
        Task { @MainActor in suggestionModel.moveSelection(by: delta) }
        return .handled
    }

    private func submitSearch() {
        // 回车优先打开**键盘高亮的候选**。第 0 行就是"搜索 / 前往 输入的内容"，
        // 所以没动过高亮时（刚输入完直接回车）行为与以前完全一致；
        // 用 ↑/↓ 选到书签、历史、其它建议时，回车就打开那一条。
        if suggestionModel.ownsCurrentInput(from: searchText),
           let selected = suggestionModel.selected() {
            suggestionModel.reset()
            searchText = ""
            onNavigate(selected.url)
            return
        }
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        suggestionModel.reset()
        onNavigate(trimmed)
    }

    // MARK: - Edit Form

    private func editForm(dial: QuickDial) -> some View {
        VStack(spacing: 12) {
            TextField("标题", text: $editTitle)
                .textFieldStyle(.roundedBorder)
                .frame(width: 240)

            TextField("网址", text: $editURL)
                .textFieldStyle(.roundedBorder)
                .frame(width: 240)

            HStack(spacing: 12) {
                Button("取消") {
                    editingDial = nil
                }
                .keyboardShortcut(.escape)

                Button("保存") {
                    let trimmedTitle = editTitle.trimmingCharacters(in: .whitespaces)
                    let trimmedURL = editURL.trimmingCharacters(in: .whitespaces)
                    guard !trimmedTitle.isEmpty, !trimmedURL.isEmpty else { return }

                    if store.dials.contains(where: { $0.id == dial.id }) {
                        store.update(id: dial.id, title: trimmedTitle, url: trimmedURL)
                    } else {
                        store.add(title: trimmedTitle, url: trimmedURL)
                    }
                    editingDial = nil
                }
                .keyboardShortcut(.return)
                .disabled(editTitle.trimmingCharacters(in: .whitespaces).isEmpty
                          || editURL.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding()
        .frame(width: 280)
    }
}


/// 新标签页的「继续阅读」（v0.8.37）：显示最近未读完的书与跨设备同步进度。
private struct NewTabReadingSection: View {
    @Environment(\.appAccent) private var appAccent
    @ObservedObject private var library = EbookLibraryStore.shared

    let onNavigate: (String) -> Void
    let onHide: () -> Void

    private var book: Ebook? {
        library.books
            .filter { $0.progress > 0.01 && $0.progress < 0.99 }
            .sorted {
                ($0.lastOpenedAt ?? $0.addedAt) > ($1.lastOpenedAt ?? $1.addedAt)
            }
            .first
    }

    var body: some View {
        if let book {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: "book.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(String(localized: "Continue Reading"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Spacer()
                }
                .contextMenu {
                    Button(String(localized: "Hide this section")) { onHide() }
                }
                Button {
                    onNavigate("desire://books/\(book.id.uuidString)")
                } label: {
                    HStack(spacing: 12) {
                        NewTabBookCover(book: book)
                            .frame(width: 46, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(book.title)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                            Text(book.authorOrUnknown)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            ProgressView(value: book.progress)
                                .controlSize(.small)
                                .tint(appAccent)
                                .frame(maxWidth: 260)
                            if let synced = book.syncedProgressAt,
                               Date().timeIntervalSince(synced) < 7 * 86_400 {
                                Label(String(localized: "Progress synced from another device"),
                                      systemImage: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(appAccent)
                            }
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor).opacity(0.6))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.secondary.opacity(0.18), lineWidth: 0.5)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct NewTabBookCover: View {
    @Environment(\.appAccent) private var appAccent
    let book: Ebook
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(colors: [appAccent.opacity(0.35),
                                        appAccent.opacity(0.12)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(String(book.title.prefix(1)))
                    .font(.system(size: 20, weight: .bold, design: .serif))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
        .task(id: book.id) {
            guard let url = EbookLibraryStore.shared.coverURL(for: book) else { return }
            image = NSImage(contentsOf: url)
        }
    }
}
