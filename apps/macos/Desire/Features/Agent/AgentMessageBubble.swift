import AppKit
import SwiftUI

/// Renders a single message in the AI conversation, dispatching to a
/// role-specific bubble (user / assistant / tool).
struct AgentMessageBubble: View {

    /// 引用来源（v0.8.13 基础件 6）：本回合各工具结果里的 URL/文件路径
    ///（按 toolCallId 顺序去重）。纯函数供气泡与预览共用。
    nonisolated static func citationSources(for message: AgentMessage,
                                            toolResults: [String: String]) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for call in message.toolCalls ?? [] {
            guard let result = toolResults[call.id] else { continue }
            if let link = ToolBubble.sourceLink(String(result.prefix(600))),
               seen.insert(link).inserted {
                out.append(link)
            }
            // 产物路径全文扫描（v0.8.16 基础件 10）：转换/导出/crew 报告
            // 等回执里的落盘文件识别成可点 chip。
            for path in ArtifactPaths.paths(in: result) where out.count < 8 {
                if seen.insert(path).inserted {
                    out.append(path)
                }
            }
        }
        return out
    }

    let message: AgentMessage
    /// toolCallId -> result content, for showing what a call returned.
    var toolResults: [String: String] = [:]
    /// Whether this is the most recent assistant message that is still
    /// being streamed. Controls the trailing typing indicator.
    var isStreamingTail: Bool = false
    /// 评价回调（👍/👎）。用回调下传而不是 `@EnvironmentObject`：面板是显式传参持有
    /// store 的，环境里并没有它——用 EnvironmentObject 会直接崩。
    var onFeedback: ((String?) -> Void)? = nil
    /// 编辑重发（v0.8.31）：仅最后一条用户消息显示（面板侧判定传入）。
    var onEdit: (() -> Void)? = nil
    /// 消息引用（v0.9.22 ②-2）：把某条消息带回输入框。
    var onQuote: ((UUID) -> Void)? = nil
    /// 点踩可选原因 → 记忆沉淀（外层转发给 AssistantBubble）。
    var onLearnReason: ((String) -> Void)? = nil
    /// toolCallId → 耗时（毫秒）：工具卡片上直接显示"哪个工具慢"。
    var toolDurations: [String: Double] = [:]
    /// 当前会话 id（白板内嵌卡读对应会话的板；与面板同口径）。
    var conversationID: String? = nil
    /// 会话分支（v0.8.20）：从这条消息 fork——仅 assistant 气泡挂菜单。
    var onFork: ((UUID) -> Void)? = nil
    /// 撤销自评修订（v0.8.81 批 3）：恢复 originalAnswer 并清标记。
    var onUndoRevision: ((UUID) -> Void)? = nil
    /// 是否为会话里最新一张白板卡：最新卡默认展开实时预览，旧卡折叠成一行
    /// （每张卡各挂一个 WKWebView，全展开既重复显示同一块板又费内存）。
    var isLatestBoardCard: Bool = true
    /// 回复多候选（v0.9.23 ②-1）：当前是第几版 / 共几版（1 起）；count > 1 时
    /// 气泡下方出现「‹ 2/3 › 对比…」切换条。数据由面板算好传入（视图零业务逻辑）。
    var variantIndex: Int? = nil
    var variantCount: Int? = nil
    /// delta = -1 上一版 / +1 下一版（循环）。
    var onVariantStep: ((Int) -> Void)? = nil
    var onVariantCompare: (() -> Void)? = nil

    private var quoteAction: (() -> Void)? {
        guard let onQuote else { return nil }
        return { onQuote(message.id) }
    }

    var body: some View {
        switch message.role {
        case .user:
            UserBubble(
                text: message.content ?? "",
                imageDataURIs: message.imageDataURIs ?? [],
                onEdit: onEdit,
                onQuote: quoteAction
            )
        case .assistant:
            AssistantBubble(
                message: message,
                isStreamingTail: isStreamingTail,
                toolResults: toolResults,
                onFeedback: onFeedback,
                onLearnReason: onLearnReason,
                toolDurations: toolDurations,
                citationSources: Self.citationSources(for: message, toolResults: toolResults),
                onFork: onFork,
                onUndoRevision: onUndoRevision,
                conversationID: conversationID,
                onQuote: quoteAction,
                variantIndex: variantIndex,
                variantCount: variantCount,
                onVariantStep: onVariantStep,
                onVariantCompare: onVariantCompare
            )
        case .tool:
            ToolBubble(
                content: message.content ?? "",
                toolName: message.toolName,
                conversationID: conversationID,
                isBoardCard: message.isWhiteboardToolResult,
                isLatestBoardCard: isLatestBoardCard
            )
        case .system:
            EmptyView()
        }
    }
}

extension AgentMessage {
    /// whiteboard 工具的可见结果消息（卡片显示与"最新卡"折叠判定同口径）。
    /// 判的是工具返回文本（历史会话里旧格式的返回也能识别）。
    var isWhiteboardToolResult: Bool {
        guard role == .tool, toolName == "whiteboard" else { return false }
        let content = self.content ?? ""
        if let range = content.range(of: "updated: ", options: .backwards) {
            let digits = content[range.upperBound...].prefix { $0.isNumber }
            if Int(digits) != nil, content.contains("block") { return true }
        }
        return content.contains("cleared") || content.contains("rendered inline")
    }
}

// MARK: - User bubble

/// whiteboard 工具卡片：**聊天内直接内嵌白板实时预览**（与面板同一
/// `WhiteboardWebView` 双引擎管线——Mermaid/ECharts/表格/便签全支持），
/// 生成图不再要求另开面板窗口（2026-10-04 用户定案）。头行 = 块数 +
/// 「打开白板」（编辑/导出仍走面板）。预览观察共享 store：append/clear
/// 实时跟随（同会话口径，与 MermaidInlineView 一致）。
/// 深化：**只有最新一张卡默认展开**——每张卡各挂一个 WKWebView（双引擎
/// JS），且都显示同一块当前板，长会话里全展开既重复又费内存；旧卡折叠成
/// 一行、箭头按需展开（展开看到的就是当前板）。预览高度按 webview 上报的
/// 内容自适应（上限 520）——固定 300 会把 320px 高的图表块裁出内部滚动条。
private struct WhiteboardToolCard: View {
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject private var store = WhiteboardStore.shared
    /// 工具执行时的语义（clear 卡在板已被后续调用重填时仍标注"已清空"）。
    let didClear: Bool
    let conversationID: String?
    var isLatest: Bool = true
    @State private var userExpanded = false
    @State private var contentHeight: CGFloat?

    private var board: WhiteboardSpec { store.board(for: conversationID) }
    private var showsPreview: Bool { !board.blocks.isEmpty && (isLatest || userExpanded) }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "paintpalette")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .frame(width: 22, alignment: .center)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "rectangle.dashed")
                        .font(.system(size: 11))
                    Text(headerText)
                        .font(.system(size: 11, weight: .medium))
                    Spacer(minLength: 8)
                    if !board.blocks.isEmpty, !isLatest {
                        Button {
                            userExpanded.toggle()
                        } label: {
                            Image(systemName: userExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .frame(width: 14)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(appAccent.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .help("展开或收起白板预览")
                    }
                    if !board.blocks.isEmpty {
                        Button {
                            WhiteboardPanel.shared.show()
                        } label: {
                            Label("打开白板", systemImage: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 10, weight: .medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(appAccent.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .help("在白板面板中编辑与导出")
                    }
                }
                .foregroundStyle(.secondary)
                if showsPreview {
                    WhiteboardWebView(spec: board, onContentHeight: { contentHeight = $0 })
                        .frame(height: previewHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5)
                        )
                }
            }
        }
        // 与 AssistantBubble/ToolBubble 同款水平边距——没有这条板会贴死面板右缘
        //（2026-10-04 用户实拍反馈）。
        .padding(.horizontal, 12)
    }

    private var headerText: LocalizedStringKey {
        if board.blocks.isEmpty { return didClear ? "白板已清空" : "白板" }
        return "白板 · \(board.blocks.count) 块"
    }

    /// 上报前（webview 还在加载）先用旧默认高度，避免从 0 起跳。
    private var previewHeight: CGFloat {
        min(max(180, contentHeight ?? 300), 520)
    }
}

private struct UserBubble: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    let text: String
    var imageDataURIs: [String] = []
    var onEdit: (() -> Void)? = nil
    var onQuote: (() -> Void)? = nil
    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            Spacer(minLength: 40)
            VStack(alignment: .trailing, spacing: 4) {
                if !imageDataURIs.isEmpty {
                    HStack(spacing: 5) {
                        // 用下标做 id，不用 `id: \.self`：同一张图贴两次就是两个
                        // 一模一样的 data URI → 重复 id，而且每次 diff 都要哈希
                        // 几十 KB 的字符串。
                        ForEach(Array(imageDataURIs.enumerated()), id: \.offset) { _, uri in
                            attachmentPreview(uri)
                        }
                    }
                }
                if !text.isEmpty {
                    Text(text)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            appAccent,
                                            appAccent.opacity(0.85),
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                        )
                        .shadow(color: appAccent.opacity(0.18), radius: 4, y: 1)
                }

                // 复制按钮必须在**同一个 hover 容器里**：曾放在气泡行外面的独立
                // HStack，onHover 只罩着气泡——鼠标移到按钮上就离开 hover 区，
                // 按钮随即消失且禁用点击，永远点不到（用户实测）。放进气泡的
                // VStack（trailing 对齐 = 贴气泡右缘）后 hover 区域包含按钮本身。
                CopyChip(text: text)
                    .opacity(isHovering ? 1 : 0)
                    .allowsHitTesting(isHovering)
                if let onQuote {
                    Button(action: onQuote) {
                        Image(systemName: "quote.bubble")
                            .font(.system(size: 10))
                            .frame(width: 18, height: 16)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Quote"))
                    .opacity(isHovering ? 1 : 0)
                    .allowsHitTesting(isHovering)
                }
                if let onEdit {
                    Button {
                        onEdit()
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 10))
                            .frame(width: 18, height: 16)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Edit & Resend"))
                    .opacity(isHovering ? 1 : 0)
                    .allowsHitTesting(isHovering)
                }
            }
        }
        .padding(.horizontal, 12)
        .onHover { isHovering = $0 }
        .animation(.hoverFast, value: isHovering)
    }

    /// Decodes a data URI back to a thumbnail (cached by URI hash —
    /// streaming re-renders used to re-decode the same image every 80ms).
    /// Old conversations persist without image data, so a missing payload
    /// renders nothing.
    @ViewBuilder
    private func attachmentPreview(_ uri: String) -> some View {
        if let image = ThumbnailCache.image(for: uri) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 96, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                )
        }
    }
}

// MARK: - Assistant bubble

private struct AssistantBubble: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    let message: AgentMessage
    let isStreamingTail: Bool
    var toolResults: [String: String] = [:]
    var onFeedback: ((String?) -> Void)?
    /// 点踩可选原因 → 记忆沉淀（面板侧判断 memoryLearning 开关）。
    var onLearnReason: ((String) -> Void)? = nil
    var toolDurations: [String: Double] = [:]
    /// 引用来源（v0.8.13）：本回合工具结果里的 URL/路径，气泡底部渲染角标条。
    var citationSources: [String] = []
    /// 会话分支（v0.8.20）：从这条消息 fork 新会话。
    var onFork: ((UUID) -> Void)? = nil
    /// 撤销自评修订（v0.8.81 批 3）。
    var onUndoRevision: ((UUID) -> Void)? = nil
    /// 工具结果分发到白板时用的会话键（v0.8.51）。
    var conversationID: String? = nil
    /// 消息引用（v0.9.22 ②-2）。
    var onQuote: (() -> Void)? = nil
    /// 回复多候选（v0.9.23 ②-1）：切换条 + 对比入口。
    var variantIndex: Int? = nil
    var variantCount: Int? = nil
    var onVariantStep: ((Int) -> Void)? = nil
    var onVariantCompare: (() -> Void)? = nil
    @State private var isHovering = false
    /// 回复朗读（v0.7.28）：复用端上 TTS，不产生网络/费用。
    @ObservedObject private var speech = ReaderSpeechService.shared

    private var isError: Bool {
        message.content?.hasPrefix("Error:") == true
    }

    private var hasVisibleContent: Bool {
        if let t = message.content, !t.isEmpty { return true }
        if let tcs = message.toolCalls, !tcs.isEmpty { return true }
        return false
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            roleAvatar
            // 气泡本体 + **下方**的操作行：操作按钮曾经叠在气泡的 topTrailing 上，
            // 短消息时正好压住正文第一行（用户实拍：这几个按钮应该放在消息下面，挡着字了）。
            VStack(alignment: .leading, spacing: 4) {
                if let onFork {
                    // 会话分支（v0.8.20）：非流式中的 assistant 消息一键 fork。
                    forkMenu(onFork)
                }
                VStack(alignment: .leading, spacing: 6) {
                    if let reasoning = message.reasoning, !reasoning.isEmpty {
                        ReasoningBlock(
                            text: reasoning,
                            // 只在"还在思考、正文尚未开始"时自动展开；正文一来就自动收起
                            // （用户手动点过之后不再自动切换）。
                            isLive: isStreamingTail && (message.content?.isEmpty ?? true)
                        )
                    }
                    if isError {
                        ErrorBlock(text: message.content ?? "")
                    } else if let text = message.content, !text.isEmpty {
                        // 流式中的那条把 isLive 传下去：超长回答会退化成纯文本渲染，
                        // 避免每次刷新重建上千个子视图把主线程卡住（见渲染器注释）。
                        MarkdownRendererView(text: text, isLive: isStreamingTail)
                    }

                    // whiteboard 调用不进 chip 列表——它的结果消息渲染成
                    // 白板卡（内嵌实时板），chip 行会跟卡片重复出现。
                    if let tcs = message.toolCalls?.filter({ $0.function.name != "whiteboard" }),
                       !tcs.isEmpty {
                        ToolCallList(toolCalls: tcs, results: toolResults,
                                     durations: toolDurations,
                                     conversationID: conversationID)
                    }

                    if let critique = message.critique, !critique.isEmpty {
                        CritiqueBlock(text: critique,
                                      wasRevised: message.wasRevised == true,
                                      originalAnswer: message.originalAnswer,
                                      currentAnswer: message.content,
                                      onUndo: onUndoRevision.map { undo in
                                          { undo(message.id) }
                                      })
                    }

                    // 引用来源条（v0.8.13 基础件 6）：本回合工具结果里的
                    // URL/路径渲染成 [n] 角标 chips，点击用浏览器/访达打开。
                    if !citationSources.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array(citationSources.enumerated()), id: \.offset) { idx, link in
                                    Button {
                                        if link.hasPrefix("http"), let url = URL(string: link) {
                                            NSWorkspace.shared.open(url)
                                        } else if link.hasPrefix("/") {
                                            // 产物/来源文件进应用内查看器（PDF/表格/
                                            // 图片/文档路由）；文件不存在退回 Finder。
                                            let fileURL = URL(fileURLWithPath: link)
                                            if FileManager.default.fileExists(atPath: link) {
                                                TabSessionCoordinator.shared.activeTabManager?.addTab(
                                                    url: fileURL.absoluteString,
                                                    javaScriptEnabled: true,
                                                    contentBlocker: AppState.live?.contentBlocker)
                                            } else {
                                                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                                            }
                                        } else {
                                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: link)])
                                        }
                                    } label: {
                                        HStack(spacing: 3) {
                                            Text("[\(idx + 1)]")
                                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                                .foregroundStyle(appAccent)
                                            Text((link as NSString).lastPathComponent)
                                                .font(.system(size: 10))
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(appAccent.opacity(0.10)))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .help(link)
                                }
                            }
                            .padding(.horizontal, 2)
                        }
                    }

                    if let note = message.verificationNote, !note.isEmpty {
                        // 机械核验结论：**不折叠**——警告被折叠起来就等于没有。
                        HStack(alignment: .top, spacing: 5) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.orange)
                            Text(note)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.orange.opacity(0.10))
                        )
                    }

                    // **只在流式尾部画等待点**：空正文的助手消息一旦不是
                    // 尾部（回合已被打断/结束），继续画点就是永久"思考中"
                    // 假象（用户多次实测：打断后思考动画还在）。非尾部且无
                    // 内容的消息安静地什么都不画。
                    if !hasVisibleContent && isStreamingTail {
                        AgentTypingIndicator()
                            .padding(.vertical, 4)
                    } else if isStreamingTail {
                        // Trailing caret pulse while the stream is still open
                        HStack(spacing: 4) {
                            Circle()
                                .fill(appAccent)
                                .frame(width: 5, height: 5)
                                .opacity(0.85)
                            Text("streaming")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.top, 2)
                    }

                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(bubbleFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(borderColor, lineWidth: 0.5)
                )
                .textSelection(.enabled)
                actionRow
            }

            Spacer(minLength: 40)
        }
        .padding(.horizontal, 12)
        .onHover { isHovering = $0 }
        .animation(.hoverFast, value: isHovering)
    }

    /// 消息操作行（👍/👎 + 复制）：**在气泡下方**，不再叠在正文上。
    ///
    /// 三处刻意：① **贴着气泡的左缘**（不是面板右缘——撑满行会让按钮和消息"分两侧"，
    /// 用户实拍反馈过）；② 显隐用 `opacity`、宽度一直占着——鼠标扫过时下面的消息不跳、
    /// 同排的复制按钮也不左右横移；③ 只在有正文且非报错时出现（报错气泡没有可复制/
    /// 可评价的答案）。
    @ViewBuilder
    private var actionRow: some View {
        if let text = message.content, !text.isEmpty, !isError {
            HStack(spacing: 4) {
                // 多候选切换条（v0.9.23 ②-1）：不随 hover 隐藏——只在多于一版时
                // 出现，本身就是"这轮可以换一版"的提示。
                if let position = variantIndex, let count = variantCount, count > 1 {
                    variantSwitcher(position: position, count: count)
                }
                if let onFeedback {
                    FeedbackChips(
                        feedback: message.feedback,
                        onVote: onFeedback,
                        onLearnReason: onLearnReason
                    )
                        .opacity(isHovering ? 1 : 0)
                        .allowsHitTesting(isHovering)
                }
                if let onQuote {
                    Button(action: onQuote) {
                        Image(systemName: "quote.bubble")
                            .font(.system(size: 10))
                            .frame(width: 18, height: 16)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Quote"))
                    .opacity(isHovering ? 1 : 0)
                    .allowsHitTesting(isHovering)
                }
                CopyChip(text: text)
                    .opacity(isHovering ? 1 : 0)
                    .allowsHitTesting(isHovering)
                Button {
                    if speech.isSpeaking {
                        speech.stop()
                    } else {
                        // 轻量去 Markdown 标记，避免念出 "星号星号"。
                        speech.speak(text
                            .replacingOccurrences(of: "**", with: "")
                            .replacingOccurrences(of: "`", with: ""))
                    }
                } label: {
                    Image(systemName: speech.isSpeaking ? "speaker.slash.fill" : "speaker.wave.2")
                        .font(.system(size: 10))
                        .frame(width: 18, height: 16)
                        .foregroundStyle(speech.isSpeaking
                                         ? AnyShapeStyle(appAccent)
                                         : AnyShapeStyle(.secondary))
                }
                .buttonStyle(.plain)
                .help(speech.isSpeaking ? "Stop Reading" : "Read Aloud")
                .opacity(isHovering || speech.isSpeaking ? 1 : 0)
                .allowsHitTesting(isHovering || speech.isSpeaking)
            }
            .frame(height: 18)
        }
    }

    /// 多候选切换条（v0.9.23 ②-1）：`‹ 2/3 ›` + 「对比…」。
    /// 与操作行同高同排，位置固定在气泡左缘；按钮用 plain，避免抢 hover 样式。
    @ViewBuilder
    private func variantSwitcher(position: Int, count: Int) -> some View {
        HStack(spacing: 1) {
            Button {
                onVariantStep?(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(String(localized: "Previous answer"))
            Text("\(position)/\(count)")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
            Button {
                onVariantStep?(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(String(localized: "Next answer"))
            if let onVariantCompare {
                Button(String(localized: "Compare…")) {
                    onVariantCompare()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10))
                .foregroundStyle(appAccent)
                .padding(.leading, 5)
                .help(String(localized: "Compare answer variants side by side"))
            }
        }
    }

    private var roleAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            appAccent,
                            appAccent.opacity(0.65),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 22, height: 22)
            Image(systemName: "sparkles")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
        }
        .padding(.top, 2)
    }

    private var bubbleFill: Color {
        if isError {
            return Color.red.opacity(0.08)
        }
        return Color(nsColor: .controlBackgroundColor).opacity(0.6)
    }

    private var borderColor: Color {
        if isError {
            return Color.red.opacity(0.3)
        }
        return Color(nsColor: .separatorColor).opacity(0.3)
    }
    @ViewBuilder
    private func forkMenu(_ action: @escaping (UUID) -> Void) -> some View {
        if !isStreamingTail {
            Button {
                action(message.id)
            } label: {
                Label(String(localized: "Fork from here"), systemImage: "arrow.triangle.branch")
            }
            .buttonStyle(.plain)
            .font(.system(size: 9.5))
            .foregroundStyle(.tertiary)
        }
    }

}

// MARK: - Tool bubble

/// 回答质量反馈（👍/👎）：**最便宜、最真实的评估信号**——投票随会话文件落盘，
/// 以后能直接导成评估集。默认只在 hover 时出现（与复制按钮同规格、同一排），
/// 投过票时按钮保持高亮，所以刷新/重启后仍看得出自己评过。
private struct FeedbackChips: View {
    @Environment(\.appAccent) private var appAccent: Color
    let feedback: String?
    var onVote: ((String?) -> Void)?
    /// 点踩可选原因（个性化反馈闭环）：非空则沉淀为一条 feedback 记忆。
    var onLearnReason: ((String) -> Void)?
    @State private var reasonDraft = ""
    @State private var showReasonSheet = false

    var body: some View {
        HStack(spacing: 2) {
            chip("hand.thumbsup", vote: "up", tint: appAccent)
            chip("hand.thumbsdown", vote: "down", tint: .orange)
        }
        .popover(isPresented: $showReasonSheet, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text(String(localized: "What went wrong? (optional)"))
                    .font(.system(size: 12, weight: .medium))
                TextField(String(localized: "e.g. Too verbose / wrong assumption"), text: $reasonDraft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .frame(width: 220)
                    .onSubmit { submitReason() }
                HStack {
                    Button(String(localized: "Save preference")) { submitReason() }
                        .buttonStyle(.borderedProminent)
                        .disabled(reasonDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button(String(localized: "Skip")) {
                        showReasonSheet = false
                        onVote?("down")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                .font(.system(size: 12))
            }
            .padding(12)
        }
    }

    private func submitReason() {
        let reason = reasonDraft.trimmingCharacters(in: .whitespaces)
        showReasonSheet = false
        onVote?("down")
        if !reason.isEmpty { onLearnReason?(reason) }
        reasonDraft = ""
    }

    private func chip(_ symbol: String, vote: String, tint: Color) -> some View {
        let active = feedback == vote
        return Button {
            if vote == "down", feedback != "down" {
                // 点踩：先弹可选原因（沉淀偏好），确认时才落 vote。
                showReasonSheet = true
            } else {
                onVote?(active ? nil : vote)
            }
        } label: {
            Image(systemName: active ? "\(symbol).fill" : symbol)
                .font(.system(size: 10))
                .foregroundStyle(active ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary))
                .frame(width: 20, height: 18)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(active ? tint.opacity(0.15) : Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .help(vote == "up" ? String(localized: "Good answer") : String(localized: "Bad answer"))
    }
}

/// 回合自评（reflection）：默认折叠，避免给正常对话添加噪音。
/// 只在"多步/高风险"回合才会由 `runSelfReviewIfNeeded` 写入 `message.critique`。
private struct CritiqueBlock: View {
    @Environment(\.appAccent) private var appAccent: Color
    let text: String
    /// 自评后自动修订过（v0.8.80 批 3）：头行加一个小标记，用户知道正文已改。
    var wasRevised: Bool = false
    /// 修订前原文（v0.8.81 批 3）：有它才显示 diff / 撤销。
    var originalAnswer: String? = nil
    var currentAnswer: String? = nil
    var onUndo: (() -> Void)? = nil
    @State private var expanded = false
    @State private var showDiff = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.hoverFast) { expanded.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 10))
                        .foregroundStyle(AnyShapeStyle(appAccent))
                    Text("Self-review")
                        .font(.system(size: 11, weight: .medium))
                    if wasRevised {
                        Label("Revised", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 9.5, weight: .semibold))
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(appAccent)
                    }
                    Text("\(text.count)")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Self-review"))

            if expanded {
                Text(text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.secondary.opacity(0.07))
                    )

                // 修订对照（v0.8.81 批 3）：只对修订过的回答出现；原文随会话
                // 保存、不回传模型；撤销后控件消失。
                if wasRevised, let originalAnswer, let currentAnswer {
                    HStack(spacing: 8) {
                        Button {
                            withAnimation(.hoverFast) { showDiff.toggle() }
                        } label: {
                            Label(showDiff ? String(localized: "Hide changes") : String(localized: "View changes"),
                                  systemImage: "arrow.left.arrow.right")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        if let onUndo {
                            Button(String(localized: "Undo revision"), action: onUndo)
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                        Text(String(localized: "The original stays in this conversation only."))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                    if showDiff {
                        AnswerDiffView(before: originalAnswer, after: currentAnswer)
                    }
                }
            }
        }
    }
}

/// 修订前后行级对照：删除红、新增绿、未变灰；超长答案中间省略（AnswerDiff 定）。
private struct AnswerDiffView: View {
    let before: String
    let after: String
    @State private var diff: AnswerDiff.Result?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let diff {
                HStack(spacing: 10) {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                        Text(verbatim: "\(diff.added)")
                    }
                    .foregroundStyle(.green)
                    HStack(spacing: 3) {
                        Image(systemName: "minus")
                        Text(verbatim: "\(diff.removed)")
                    }
                    .foregroundStyle(.red)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 9.5, weight: .medium))
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(diff.rows.enumerated()), id: \.offset) { _, row in
                            HStack(alignment: .top, spacing: 6) {
                                Text(prefix(for: row.kind))
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(color(for: row.kind))
                                    .frame(width: 10, alignment: .trailing)
                                Text(row.kind == .omitted ? String(localized: "… (middle omitted)") : row.text)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(color(for: row.kind))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .background(color(for: row.kind).opacity(row.kind == .same ? 0 : 0.07))
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 240)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.secondary.opacity(0.05))
                )
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: "\(before.hashValue)-\(after.hashValue)") {
            diff = AnswerDiff.diff(before: before, after: after)
        }
    }

    private func prefix(for kind: AnswerDiff.Kind) -> String {
        switch kind {
        case .same: " "
        case .removed: "−"
        case .added: "+"
        case .omitted: "…"
        }
    }

    private func color(for kind: AnswerDiff.Kind) -> Color {
        switch kind {
        case .same: .secondary
        case .removed: .red
        case .added: .green
        case .omitted: .secondary
        }
    }
}

private struct ToolBubble: View {
    let content: String
    let toolName: String?
    var conversationID: String? = nil
    /// whiteboard 工具的可见结果（判定见 AgentMessage.isWhiteboardToolResult）。
    var isBoardCard: Bool = false
    var isLatestBoardCard: Bool = true

    private var isBase64Image: Bool {
        content.count > 100 && content.hasPrefix("iVBORw0KGgo")
    }

    private var decodedImage: NSImage? {
        guard isBase64Image,
              let data = Data(base64Encoded: content, options: .ignoreUnknownCharacters) else { return nil }
        return NSImage(data: data)
    }

    private var didClearBoard: Bool {
        content.contains("cleared")
    }

    @Environment(\.appAccent) private var appAccent: Color

    /// 结果首行/前 300 字里的来源：http(s) URL 或存在的文件路径。
    /// 每次调用现算（结果文本会变——NSRange/索引纪律）。
    nonisolated static func sourceLink(_ content: String) -> String? {
        let head = String(content.prefix(300))
        if let r = head.range(of: #"https?://[^\s)\"']+"#, options: .regularExpression) {
            return String(head[r])
        }
        if head.hasPrefix("/") || head.hasPrefix("~/") {
            let path = head.split(separator: "\n").first.map(String.init) ?? head
            if FileManager.default.fileExists(atPath: path) { return path }
        }
        return nil
    }

    var body: some View {
        if isBoardCard {
            WhiteboardToolCard(
                didClear: didClearBoard,
                conversationID: conversationID,
                isLatest: isLatestBoardCard
            )
        } else {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "wrench.adjustable")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .frame(width: 22, alignment: .center)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    // 引用回链（v0.8.11）：URL/路径来源可点击——readTab/readFile
                    // 的产物在浏览器/访达里回看。正则现算现用（NSRange 纪律）。
                    if let name = toolName {
                        Text(name)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    if let link = Self.sourceLink(content) {
                        Button {
                            if link.hasPrefix("http"), let url = URL(string: link) {
                                NSWorkspace.shared.open(url)
                            } else {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: link)])
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: link.hasPrefix("http") ? "safari" : "doc")
                                    .font(.system(size: 9))
                                Text(link)
                                    .font(.system(size: 10, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .foregroundStyle(appAccent)
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: "Open this source"))
                    }
                    if let image = decodedImage {
                        ScreenshotView(image: image)
                    } else {
                        Text(content)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(4)
                            .truncationMode(.tail)
                            .textSelection(.enabled)
                    }
                }
                Spacer(minLength: 40)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
    }
}

// MARK: - Screenshot view

private struct ScreenshotView: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    let image: NSImage
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: 280)
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color(nsColor: .separatorColor).opacity(0.3), lineWidth: 0.5)
                )

            if isHovering {
                HStack(spacing: 8) {
                    Label("Screenshot", systemImage: "photo")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)

                    Button {
                        copyImageToPasteboard()
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 9))
                            Text("Copy")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(appAccent)
                    }
                    .buttonStyle(.plain)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onHover { isHovering = $0 }
        .animation(.hoverFast, value: isHovering)
    }

    private func copyImageToPasteboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }
}

// MARK: - Error block

private struct ErrorBlock: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.red)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Copy chip

private struct CopyChip: View {
    let text: String
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 9))
                Text(copied ? "Copied" : "Copy")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(copied ? Color.green : Color.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule().fill(Color(nsColor: .controlBackgroundColor).opacity(0.7))
            )
            .overlay(
                Capsule().stroke(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .help("Copy message")
    }
}

// MARK: - Reasoning block

/// 推理模型的思考过程：默认折叠、点标题展开；流式思考时自动展开，正文一开始
/// 就自动收起（用户手动点过之后不再自动切换）。
private struct ReasoningBlock: View {
    @Environment(\.appAccent) private var appAccent: Color
    let text: String
    let isLive: Bool

    @State private var expanded = false
    @State private var userToggled = false

    private var reasoningText: some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.secondary.opacity(0.07))
            )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                userToggled = true
                withAnimation(.hoverFast) { expanded.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 10))
                        .foregroundStyle(isLive ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
                    Text(isLive ? String(localized: "Thinking…") : String(localized: "Thinking"))
                        .font(.system(size: 11, weight: .medium))
                    Text("\(text.count)")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Show the model's thinking"))

            if expanded {
                if isLive {
                    // 流式思考时**固定高度 + 内部滚动**：否则每来一段文字都会推着
                    // 整条会话重新排版，叠上自动跟随就是用户看到的"上下抖动得厉害"。
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            reasoningText
                                .id("reasoning-tail")
                        }
                        .frame(height: 150)
                        .onChange(of: text) { _, _ in
                            proxy.scrollTo("reasoning-tail", anchor: .bottom)
                        }
                    }
                } else {
                    reasoningText
                }
            }
        }
        .onAppear {
            if isLive, !userToggled { expanded = true }
        }
        .onChange(of: isLive) { _, live in
            guard !userToggled else { return }
            withAnimation(.hoverFast) { expanded = live }
        }
    }
}
