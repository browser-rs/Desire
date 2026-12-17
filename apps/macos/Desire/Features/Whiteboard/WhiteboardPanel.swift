import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// 白板窗口（一期）：承载**当前活跃 AI 会话**的白板（按 conversationId 取板）。
/// 单例（AgentScheduler.deliveryTarget 决定显示哪个会话的板；无活跃会话时
/// 沿用最后一次持有的）。入口 = Agent 面板头部按钮 / CommandBus
/// `.toggleWhiteboard` / 桥 `POST /command toggleWhiteboard`。
@MainActor
final class WhiteboardPanel {
    static let shared = WhiteboardPanel()

    private var window: NSWindow?
    /// 最后持有的会话（deliveryTarget 是 weak——会话空闲时兜底）。
    private var lastSession: AgentSessionStore?
    /// ⌘Z/⇧⌘Z 本地键监听（窗口级，rename 输入框编辑中放行）。
    private var keyMonitor: Any?

    private var currentSession: AgentSessionStore? {
        if let target = AgentScheduler.shared.deliveryTarget {
            lastSession = target
        }
        return lastSession
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func toggle() {
        if isVisible { hide() }
        else { show() }
    }

    func show() {
        guard window == nil else {
            window?.makeKeyAndOrderFront(nil)
            return
        }
        guard let session = currentSession ?? {
            let fallback = AgentSessionStore(
                preference: AppState.live?.aiPreference ?? AgentPreferenceStore(),
                conversationStore: AppState.live?.conversationStore ?? ConversationStore())
            lastSession = fallback
            return fallback
        }() else { return }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "白板"
        window.minSize = NSSize(width: 480, height: 360)
        let hostingController = NSHostingController(
            rootView: WhiteboardPanelView(session: session)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // 独立窗口：ContentView 的强调色注入不跨窗口（见 AppAccent.swift）。
                .appAccent(Color(nsColor: .controlAccentColor))
        )
        window.contentViewController = hostingController
        // 封闭实例不写真实偏好的窗口位置（AppKit 自动保存绕过隔离域）。
        if !AppPrefs.isIsolated {
            window.setFrameAutosaveName("WhiteboardPanel")
        }
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window
        installKeyMonitor()
    }

    func hide() {
        window?.orderOut(nil)
    }

    func cleanup() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        window?.close()
        window = nil
    }

    /// ⌘Z / ⇧⌘Z 撤销重做（面板窗口为 key 时接管；重命名输入框等
    /// 字段编辑器活动中放行给系统 undo）。
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window,
                  event.window === window, window.isKeyWindow else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags == .command || flags == [.command, .shift],
                  event.charactersIgnoringModifiers?.lowercased() == "z" else { return event }
            if window.firstResponder is NSTextView { return event }
            let conversationID = self.lastSession?.conversationId?.uuidString
            if flags == [.command, .shift] {
                WhiteboardStore.shared.redo(conversationID: conversationID)
            } else {
                WhiteboardStore.shared.undo(conversationID: conversationID)
            }
            return nil
        }
    }
}

/// 白板窗口内容：当前会话的板 + 工具条（刷新 / 导出 PNG / 清空）。
struct WhiteboardPanelView: View {
    @ObservedObject var session: AgentSessionStore
    @ObservedObject private var store = WhiteboardStore.shared
    @Environment(\.appAccent) private var appAccent: Color
    @State private var exportStatus: String?
    /// 导入反馈（含失败原因——版本过新/文件无效，0.7.1）。
    @State private var importStatus: String?
    @State private var renamingTitle = false
    @State private var titleDraft = ""
    /// 演示模式（0.6.9 P1）：逐块步进放映，渲染复用同一 WhiteboardWebView
    ///（单块 spec）；Esc/退出按钮回编辑态。
    @State private var presenting = false
    @State private var presentIndex = 0
    /// 评论侧栏（v0.7.24）。
    @State private var showsComments = false
    @State private var commentDraft = ""
    @State private var commentTargetBlockID: UUID?
    /// 社区模板 sheet（v0.7.24）。
    @State private var showsGallery = false

    private var conversationKey: String? { session.conversationId?.uuidString }
    private var liveBoard: WhiteboardSpec { store.board(for: conversationKey) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if presenting {
                    presentToolbar
                    Divider().opacity(0.6)
                    WhiteboardWebView(spec: presentSpec, onEdit: { _, _, _, _ in })
                    presentControls
                } else {
                    toolbar
                    Divider().opacity(0.6)
                    WhiteboardWebView(
                        spec: liveBoard,
                        onEdit: { kind, index, delta, content in
                            // 面板块工具条/拖拽的唯一落点——此前 onEdit 无人消费，
                            // 工具条在真实 app 里从未生效过（只有 JS 层探针验过）。
                            switch kind {
                            case "move":
                                store.apply({ $0 = $0.movingBlock(index, delta: delta) }, conversationID: conversationKey)
                            case "delete":
                                store.apply({ $0 = $0.deletingBlock(index) }, conversationID: conversationKey)
                            case "reorder":
                                store.apply({ $0 = $0.reorderingBlock(from: index, to: delta) }, conversationID: conversationKey)
                            case "edit":
                                store.apply({ $0 = $0.editingBlock(index, content: content) }, conversationID: conversationKey)
                            default:
                                break
                            }
                        }
                    )
                }
            }
            if showsComments && !presenting {
                Divider().opacity(0.6)
                commentSidebar
                    .frame(width: 250)
            }
        }
        .sheet(isPresented: $showsGallery) {
            BoardGallerySheet(store: store, conversationID: conversationKey, onClose: { showsGallery = false })
        }
    }

    // MARK: - 评论侧栏（v0.7.24）

    private static let commentRelative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    private func commentTargetLabel(_ blockID: UUID?) -> String {
        guard let blockID else { return "整板" }
        guard let number = liveBoard.blockNumber(of: blockID) else { return "已删除的块" }
        let block = liveBoard.blocks[number - 1]
        let name = (block.title?.isEmpty == false) ? block.title! : block.type
        return "块 \(number) · \(name)"
    }

    private var commentSidebar: some View {
        let comments = liveBoard.comments ?? []
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "text.bubble")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(appAccent)
                Text("评论")
                    .font(.system(size: 12, weight: .semibold))
                if liveBoard.openCommentCount > 0 {
                    Text("\(liveBoard.openCommentCount)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(.red))
                }
                Spacer()
                CapsuleButton(systemName: "xmark") { showsComments = false }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            Divider().opacity(0.6)
            if comments.isEmpty {
                Text("选中目标块后写下批注。评论随白板一起同步到其他设备（白板同步类目开启时）。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(WhiteboardComment.ordered(comments)) { comment in
                            commentRow(comment)
                        }
                    }
                    .padding(10)
                }
            }
            Divider().opacity(0.6)
            commentComposer
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func commentRow(_ comment: WhiteboardComment) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(comment.text)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Text(commentTargetLabel(comment.blockID))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(appAccent)
                Text("· \(comment.author) · \(Self.commentRelative.localizedString(for: comment.createdAt, relativeTo: Date()))")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    store.toggleCommentResolved(comment.id, conversationID: conversationKey)
                } label: {
                    Image(systemName: comment.isOpen ? "checkmark.circle" : "arrow.uturn.backward.circle")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(comment.isOpen ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
                .help(comment.isOpen ? "标记已解决" : "重新打开")
                Button {
                    store.deleteComment(comment.id, conversationID: conversationKey)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
                .help("删除评论")
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
        .opacity(comment.isOpen ? 1 : 0.55)
    }

    private var commentComposer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                Button("整板") { commentTargetBlockID = nil }
                if !liveBoard.blocks.isEmpty {
                    Divider()
                    ForEach(Array(liveBoard.blocks.enumerated()), id: \.element.id) { index, block in
                        Button("块 \(index + 1) · \((block.title?.isEmpty == false) ? block.title! : block.type)") {
                            commentTargetBlockID = block.id
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "scope")
                        .font(.system(size: 10))
                    Text(commentTargetLabel(commentTargetBlockID))
                        .font(.system(size: 11))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8))
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            HStack(spacing: 6) {
                TextField("写批注…", text: $commentDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .onSubmit { submitComment() }
                CapsuleButton(systemName: "paperplane.fill", action: { submitComment() })
                    .disabled(commentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(10)
    }

    private func submitComment() {
        // 目标块可能属于另一块板（切过会话）——提交时校验，悬空回退整板。
        let target = liveBoard.blocks.contains { $0.id == commentTargetBlockID } ? commentTargetBlockID : nil
        guard store.addComment(text: commentDraft, blockID: target, conversationID: conversationKey) != nil else { return }
        commentDraft = ""
    }

    // MARK: - 演示模式（逐块步进）

    private var presentSpec: WhiteboardSpec {
        let blocks = liveBoard.blocks
        guard blocks.indices.contains(presentIndex) else { return WhiteboardSpec() }
        let block = blocks[presentIndex]
        return WhiteboardSpec(title: block.title ?? "第 \(presentIndex + 1) 块", blocks: [block])
    }

    private var presentToolbar: some View {
        HStack(spacing: 10) {
            Image(systemName: "play.rectangle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(appAccent)
            Text("演示中 — \(liveBoard.title)")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            Spacer()
            CapsuleButton(systemName: "xmark", action: { presenting = false })
                .help("退出放映（块仍保留）")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var presentControls: some View {
        let count = liveBoard.blocks.count
        return HStack(spacing: 14) {
            CapsuleButton(systemName: "chevron.left") { presentIndex = max(0, presentIndex - 1) }
                .disabled(presentIndex == 0)
                .help("上一块（←）")
            Text(count == 0 ? "空板" : "第 \(min(presentIndex + 1, count)) / \(count) 块")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
            CapsuleButton(systemName: "chevron.right") { presentIndex = min(count - 1, presentIndex + 1) }
                .disabled(presentIndex >= count - 1)
                .help("下一块（→）")
            Spacer()
            Text("←/→ 键步进，Esc 退出")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
        // 步进键：放映态把左右方向键接管过来（面板窗口无输入框抢键）。
        .onKeyPress(.leftArrow) { presentIndex = max(0, presentIndex - 1); return .handled }
        .onKeyPress(.rightArrow) { presentIndex = min(count - 1, presentIndex + 1); return .handled }
        .onKeyPress(.escape) { presenting = false; return .handled }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            if renamingTitle {
                TextField("", text: $titleDraft)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 200)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        let draft = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !draft.isEmpty {
                            store.apply({ $0.title = draft }, conversationID: session.conversationId?.uuidString)
                        }
                        renamingTitle = false
                    }
            } else {
                Text(store.board(for: session.conversationId?.uuidString).title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .onTapGesture {
                        titleDraft = store.board(for: session.conversationId?.uuidString).title
                        renamingTitle = true
                    }
                    .help("点击重命名")
            }
            Spacer()
            if let importStatus {
                Text(importStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let exportStatus {
                Text(exportStatus)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            CapsuleButton(systemName: liveBoard.openCommentCount > 0 ? "text.bubble.fill" : "text.bubble", action: {
                showsComments.toggle()
            })
            .help("评论侧栏（未解决 \(liveBoard.openCommentCount) 条）")
            CapsuleButton(systemName: "play.rectangle", action: {
                presentIndex = 0
                presenting = liveBoard.blocks.count > 0
            })
            .help("演示模式（逐块放映）")
            CapsuleButton(systemName: "arrow.uturn.backward", action: {
                store.undo(conversationID: session.conversationId?.uuidString)
            })
            .disabled(!store.canUndo(session.conversationId?.uuidString))
            .help("撤销（⌘Z）——面板编辑与 Agent 写入都可撤")
            CapsuleButton(systemName: "arrow.uturn.forward", action: {
                store.redo(conversationID: session.conversationId?.uuidString)
            })
            .disabled(!store.canRedo(session.conversationId?.uuidString))
            .help("重做（⇧⌘Z）")
            CapsuleButton(systemName: "square.and.arrow.down", action: { exportPNG() })
                .help("导出 PNG 到下载目录")
            // 去向（v0.8.91 件 10）：编辑器 / VideoPro（整板一张，或逐块一张排成幻灯片）/
            // 贴到屏幕 / 另存。条目来自 CreativeHandoff 的去向表。
            Menu {
                ForEach(CreativeHandoff.menu(for: .whiteboardBoard)) { destination in
                    Button(CreativeHandoff.title(for: destination)) { handOff(destination, mode: .whole) }
                    if destination == .videoPro {
                        Button(String(localized: "Add to VideoPro (One Clip per Block)")) {
                            handOff(.videoPro, mode: .perBlock)
                        }
                    }
                }
            } label: {
                Image(systemName: "arrow.turn.down.right")
                    .font(.system(size: 13))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("去向：图片编辑器 / VideoPro / 贴到屏幕 / 另存…")
            CapsuleButton(systemName: "doc.richtext", action: { exportPDF() })
                .help("导出 PDF（A4 分页，适合打印/归档）")
            CapsuleButton(systemName: "rectangle.on.rectangle", action: { exportPPTX() })
                .help("导出 PPTX（逐块成页，可编辑演示稿）")
            Menu {
                Button("便签") { addBlock(WhiteboardBlock.Kind.note, "## 新便签\n- ") }
                Button("Mermaid 导图/流程图") { addBlock(WhiteboardBlock.Kind.mermaid, "graph TD\n    A[节点] --> B[节点]") }
                Button("图表（ECharts）") { addBlock(WhiteboardBlock.Kind.chart, "{\"xAxis\":{\"data\":[\"A\",\"B\"]},\"yAxis\":{},\"series\":[{\"type\":\"bar\",\"data\":[1,2]}]}") }
                Button("表格") { addBlock(WhiteboardBlock.Kind.table, "| 列一 | 列二 |\n| --- | --- |\n| a | b |") }
                Divider()
                Menu("从模板创建") {
                    ForEach(WhiteboardTemplates.builtIn) { template in
                        Button("\(template.name)") { applyTemplate(template) }
                    }
                    Divider()
                    Button("从社区获取…") { showsGallery = true }
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("手动添加块（进入源码编辑）/ 从模板创建")
            CapsuleButton(systemName: "square.and.arrow.up.on.square", action: { exportBoardFile() })
                .help("导出 .board（JSON）——模板也能这样分享")
            CapsuleButton(systemName: "globe", action: { exportHTMLViewer() })
                .help("导出单文件 HTML（离线可读的分享页）")
            CapsuleButton(systemName: "doc.plaintext", action: { exportMarkdown() })
                .help("导出 Markdown")
            CapsuleButton(systemName: "square.and.arrow.down.on.square", action: { importBoardFile() })
                .help("导入 .board（追加块）")
            CapsuleButton(systemName: "trash", action: { store.clear(conversationID: session.conversationId?.uuidString) })
                .help("清空白板")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// 手动加块：追加模板块并进入源码编辑（面板编辑态由渲染层按 index 恢复——
    /// 这里直接把新块置为编辑源码的初始内容，用户改完保存即落库）。
    private func addBlock(_ type: String, _ template: String) {
        let id = session.conversationId?.uuidString
        store.append([WhiteboardBlock(type: type, title: nil, content: template)],
                     title: nil, conversationID: id)
    }

    /// 模板一键成板（0.6.9）：整组块追加到当前板（maxBlocks 护栏由 store 侧管）。
    private func applyTemplate(_ template: WhiteboardTemplate) {
        store.append(template.blocks, title: template.name,
                     conversationID: session.conversationId?.uuidString)
    }

    /// 导出单文件 HTML viewer（0.6.7）：零依赖静态页——无 Desire 机器
    /// 双击可读；mermaid/chart 呈现源码，image 内联显示。
    private func exportHTMLViewer() {
        let spec = store.board(for: session.conversationId?.uuidString)
        let html = WhiteboardHTMLExport.document(for: spec)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = "(\(spec.title)).html".replacingOccurrences(of: "/", with: "-")
        if panel.runModal() == .OK, let url = panel.url {
            do { try html.write(to: url, atomically: true, encoding: .utf8); exportStatus = "已导出 ✓" }
            catch { exportStatus = "写入失败" }
        }
    }

    /// 导出 Markdown（白板内容可贴进任何 Markdown 工具）。
    private func exportMarkdown() {
        let spec = store.board(for: session.conversationId?.uuidString)
        let text = spec.markdownExport()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.text]
        panel.nameFieldStringValue = "(\(spec.title)).md".replacingOccurrences(of: "/", with: "-")
        if panel.runModal() == .OK, let url = panel.url {
            do { try text.write(to: url, atomically: true, encoding: .utf8); exportStatus = "已导出 ✓" }
            catch { exportStatus = "写入失败" }
        }
    }

    /// 导出 .board（JSON 文本，含全部块）。
    private func exportBoardFile() {
        let spec = store.board(for: session.conversationId?.uuidString).shareable
        guard let data = try? JSONEncoder().encode(spec) else {
            exportStatus = "编码失败"
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "(\(spec.title)).board".replacingOccurrences(of: "/", with: "-")
        if panel.runModal() == .OK, let url = panel.url {
            do { try data.write(to: url); exportStatus = "已导出 ✓" }
            catch { exportStatus = "写入失败" }
        }
    }

    /// 导入 .board（0.7.1 社区分享）：信任摘要常显（标题/块数/类型明细 +
    /// 纯数据声明），schema 未知版本明确拒绝；当前板非空时追加/替换/取消。
    private func importBoardFile() {
        let panel = NSOpenPanel()
        // .board 的 UTType（Info.plist 已声明，conforms to public.json）优先——
        // 之前只放 .json 会把 .board 扩展名的文件灰掉。
        panel.allowedContentTypes = [UTType("me.siwi.Desire.board") ?? .json]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url) else { return }

        let spec: WhiteboardSpec
        do {
            spec = try JSONDecoder().decode(WhiteboardSpec.self, from: data)
        } catch {
            // 解码失败时区分「版本过新」与「文件无效」——前者给升级指引。
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let v = obj["schemaVersion"] as? String, v != WhiteboardSpec.boardSchemaVersion {
                importStatus = "schema \(v) 过新——请升级 Desire 后重试"
            } else {
                importStatus = "不是有效的 .board 文件"
            }
            return
        }
        if let v = spec.schemaVersion, v != WhiteboardSpec.boardSchemaVersion {
            importStatus = "schema \(v) 过新——请升级 Desire 后重试"
            return
        }

        let id = session.conversationId?.uuidString
        let current = store.board(for: id)
        let alert = NSAlert()
        alert.messageText = "导入白板"
        alert.informativeText = spec.importSummary
            + (current.blocks.isEmpty ? "" : "\n\n当前白板已有 \(current.blocks.count) 块。")
        if current.blocks.isEmpty {
            alert.addButton(withTitle: "导入")
            alert.addButton(withTitle: "取消")
            if alert.runModal() != .alertFirstButtonReturn { return }
            store.set(WhiteboardSpec(title: spec.title, blocks: spec.blocks,
                                     schemaVersion: spec.schemaVersion, comments: spec.comments),
                      conversationID: id)
        } else {
            alert.addButton(withTitle: "追加")
            alert.addButton(withTitle: "替换")
            alert.addButton(withTitle: "取消")
            let response = alert.runModal()
            if response == .alertThirdButtonReturn { return }
            if response == .alertSecondButtonReturn {
                store.set(WhiteboardSpec(title: spec.title, blocks: spec.blocks,
                                         schemaVersion: spec.schemaVersion, comments: spec.comments),
                          conversationID: id)
            } else {
                // v0.9.34 O-06：追加保留原有块/评论，并带走导入块绑定的评论与整板评论。
                let addedIDs = Set(spec.blocks.map(\.id))
                let incomingComments = (spec.comments ?? []).filter { comment in
                    guard let blockID = comment.blockID else { return true }
                    return addedIDs.contains(blockID)
                }
                var merged = current
                if !spec.title.isEmpty { merged.title = spec.title }
                merged.blocks.append(contentsOf: spec.blocks.filter(\.isValid))
                let existingIDs = Set((merged.comments ?? []).map(\.id))
                merged.comments = (merged.comments ?? []) + incomingComments.filter { !existingIDs.contains($0.id) }
                store.set(merged, conversationID: id)
            }
        }
        importStatus = "已导入 \(spec.blocks.count) 块 ✓"
    }

    /// 把当前白板窗口内容快照成 PNG 存到下载目录。
    /// cacheDisplay 对 WKWebView 的合成层不可靠（常拍出空白/缺内容）——
    /// 优先 takeSnapshot：先量出全内容高，rect 取整个文档区域（可超出
    /// 可视视口，WebKit 会渲染该区域），失败再回退 cacheDisplay。
    private func exportPDF() {
        exportStatus = "正在导出 PDF…"
        Task { @MainActor in
            do {
                let result = try await WhiteboardPDFExport.pdfResult(
                    board: store.board(for: session.conversationId?.uuidString))
                let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
                let url = StorageRoot.requiredDownloadsDirectory
                    .appendingPathComponent("白板-\(stamp).pdf")
                try result.data.write(to: url)
                if result.complete {
                    exportStatus = "已存到下载目录 ✓（\(result.pages) 页）"
                } else {
                    var notes: [String] = []
                    if result.truncated { notes.append("内容超长已截断（12,000pt 上限）") }
                    if !result.warnings.isEmpty { notes.append("\(result.warnings.count) 个块渲染失败") }
                    exportStatus = "已导出但可能不完整（\(result.pages) 页）：" + notes.joined(separator: "；")
                }
            } catch {
                exportStatus = "导出失败：\(error.localizedDescription)"
            }
        }
    }

    /// 白板 → 可编辑演示稿（v0.9.3 件 7-2）：文本块成文本页，图表/导图逐块
    /// 离屏渲染成图片页，写出走最小 OOXML（PresentationWriter）。
    private func exportPPTX() {
        let spec = store.board(for: session.conversationId?.uuidString)
        guard !spec.blocks.isEmpty else {
            exportStatus = "白板是空的"
            return
        }
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: "pptx") { panel.allowedContentTypes = [type] }
        panel.nameFieldStringValue = "\(spec.title).pptx"
            .replacingOccurrences(of: "/", with: "-")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exportStatus = "正在导出 PPTX…"
        Task { @MainActor in
            let deck = await WhiteboardPPTXExport.deck(board: spec)
            if PresentationWriter.write(deck, to: url) {
                exportStatus = "已导出 ✓（\(deck.slides.count) 页）"
            } else {
                exportStatus = "写入失败"
            }
        }
    }

    private func exportPNG() {
        exportStatus = "正在导出…"
        Task { @MainActor in
            do {
                // v8：BoardRenderService 离屏渲染 + 分享卡头部——不再依赖面板
                // 窗口开着（此前 takeSnapshot 面板路径）。
                let image = try await BoardRenderService.shareCardImage(
                    board: store.board(for: session.conversationId?.uuidString))
                guard let tiff = image.tiffRepresentation,
                      let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) else {
                    exportStatus = "图片编码失败"
                    return
                }
                let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
                let url = StorageRoot.requiredDownloadsDirectory
                    .appendingPathComponent("白板-\(stamp).png")
                try png.write(to: url)
                exportStatus = "已存到下载目录 ✓"
            } catch {
                exportStatus = "导出失败：\(error.localizedDescription)"
            }
        }
    }

    /// 去向菜单（v0.8.91 件 10）：整板交给素材互通；VideoPro 可选"整板一张"或
    /// "逐块一张"（每块一个图片片段，排成幻灯片）。
    private func handOff(_ destination: CreativeHandoff.Destination, mode: CreativeHandoff.BoardMode) {
        let board = store.board(for: session.conversationId?.uuidString)
        exportStatus = destination == .videoPro ? "正在加入 VideoPro…" : "正在导出…"
        Task { @MainActor in
            do {
                let receipt = try await CreativeHandoffActions.sendBoard(destination, board: board, mode: mode)
                exportStatus = receipt.message.isEmpty ? nil : "\(receipt.message) ✓"
            } catch {
                exportStatus = "导出失败：\(error.localizedDescription)"
            }
        }
    }

    /// 成图：takeSnapshot 拍全内容高（超出视口的部分 WebKit 会渲染出来）。
    private static func captureBoardPNG(from contentView: NSView) async -> Data? {
        if let webview = findBoardWebView(in: contentView) {
            let height = (try? await webview.evaluateJavaScript("document.body.scrollHeight")) as? Double ?? 0
            if height > 10 {
                let config = WKSnapshotConfiguration()
                // 上限防病态巨板（12000pt ≈ 16 屏）。
                config.rect = NSRect(x: 0, y: 0, width: webview.bounds.width, height: min(height, 12_000))
                let image: NSImage? = await withCheckedContinuation { cont in
                    webview.takeSnapshot(with: config) { img, _ in cont.resume(returning: img) }
                }
                if let image,
                   let tiff = image.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff) {
                    return rep.representation(using: .png, properties: [:])
                }
            }
        }
        let bounds = contentView.bounds
        guard let rep = contentView.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        contentView.cacheDisplay(in: bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    private static func findBoardWebView(in view: NSView) -> WhiteboardWebView.WhiteboardWKWebView? {
        if let webview = view as? WhiteboardWebView.WhiteboardWKWebView { return webview }
        for sub in view.subviews {
            if let found = findBoardWebView(in: sub) { return found }
        }
        return nil
    }
}
