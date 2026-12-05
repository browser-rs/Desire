import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 聊天页（主页面根内容）：消息流 + Agent 交互停靠区（状态 / 计划 /
/// 子代理 / 排队 / 快捷动作 / 提问 / 审批）+ 漂浮输入胶囊。
///
/// 交互契约（与桌面 AgentPanel 同序）：
/// - 审批 / 提问是**阻塞态**——Agent 挂起等你处置，输入条相应换模式；
/// - 回合进行中输入的文字不是"取消"，而是排队（桌面在回合结束后自动发出）；
/// - 仅在消息流贴底时自动跟随新消息（迟滞阈值防抖），否则给「最新」跳转键。
struct ChatView: View {
    @EnvironmentObject var client: RemoteClient
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var draft = ""
    @FocusState private var inputFocused: Bool
    @StateObject private var voice = VoiceInputService()
    /// 手机发图（v0.8.69）：相册多选（PhotosPicker）+ 逐张分片上行。
    @State private var pendingPhotoItems: [PhotosPickerItem] = []
    @State private var photoUploading = false
    @State private var showCamera = false
    /// 手机发文件（v0.8.92 件 3）：任意类型的文档，经服务器 blob 中转（端到端加密）。
    @State private var showFilePicker = false
    /// 消息流是否贴底（迟滞：贴到 60pt 内跟随，离开 160pt 停跟随）
    @State private var atBottom = true
    /// Agent 状态弹窗（模型 / 上下文 / 权限 / 本回合控制）
    @State private var showStatus = false

    var body: some View {
        ScrollViewReader { proxy in
            messageList(proxy: proxy)
                .overlay(alignment: .bottom) {
                    if voice.isRecording {
                        recordingBar
                            .padding(.horizontal, 12)
                            .padding(.bottom, 4)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    // 内边距与底板都在 agentDock 内部（快捷动作行要留在底板外）
                    agentDock(proxy: proxy)
                }
        }
        .onChange(of: voice.transcribedText) { _, text in
            if voice.isRecording, !text.isEmpty { draft = text }
        }
        .onChange(of: pendingPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            pendingPhotoItems = []
            Task { await sendPickedPhotos(items) }
        }
        .sheet(isPresented: $showCamera) {
            CameraSheet { image in
                Task {
                    photoUploading = true
                    let name = "CAM-\(Int(Date().timeIntervalSince1970)).jpg"
                    if let error = await client.sendPhoto(uiImage: image, name: name) {
                        client.messages.append(ChatMessage(
                            id: "photo-err-\(UUID().uuidString)", role: "assistant",
                            content: "图片发送失败：\(error)", reasoning: nil, toolCalls: nil))
                    } else {
                        client.messages.append(ChatMessage(
                            id: "photo-ok-\(UUID().uuidString)", role: "assistant",
                            content: "📷 拍照已发送到 Mac（\(name)）——Agent 可用 lookImage 查看。",
                            reasoning: nil, toolCalls: nil))
                    }
                    photoUploading = false
                }
            }
        }
        // 导航栏**留白但透明**：返回键用系统的（原生玻璃质感，左滑返回手势也
        // 一定可用），同时视觉上仍是全屏聊天——内容会滚到导航栏下面去。
        // 自绘的浮动圆键看着不像原生控件，已去掉。
        // TabBar 必须隐藏：对话是从会话列表 push 进来的。
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar(sizeClass == .regular ? .visible : .hidden, for: .tabBar)
        .toolbar {
            if client.busy {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("停止") { client.sendCancel() }
                        .keyboardShortcut(.escape, modifiers: [])
                }
            }
        }
        .task {
            client.requestSessions()
            // 进对话强制要一帧快照：若之前漏了"回合结束"那一帧，状态会一直
            // 停在"工作中"，靠这次主动把 Mac 的当前状态拉回来。
            client.requestSync()
        }
        .sheet(isPresented: $showStatus) {
            AgentStatusSheet(
                busy: client.busy,
                paused: client.paused,
                model: client.agentModel,
                contextPercent: client.contextPercent,
                elapsed: client.elapsedSeconds,
                contextLabel: client.contextLabel,
                fullAccess: client.fullAccess,
                tokens: client.tokens,
                cost: client.cost,
                onPauseToggle: client.busy
                    ? { client.paused ? client.resumeTurn() : client.pauseTurn() } : nil,
                onStop: client.busy ? { client.sendCancel() } : nil)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(client.preferredColorScheme)
        }
    }

    // MARK: - 消息流

    private func messageList(proxy: ScrollViewProxy) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 8) {
                if client.queuedOffline {
                    queuedBanner
                }
                if client.connectionState.contains("重连") || client.connectionState.contains("断开") {
                    reconnectBanner
                }
                if client.messages.isEmpty && client.earlierMessages.isEmpty {
                    chatEmptyState
                }
                // 长会话分页（0.6.8）：还有更早的（或已翻出过）就给入口
                if client.hasMoreEarlier || !client.earlierMessages.isEmpty {
                    Button {
                        client.loadEarlier()
                    } label: {
                        HStack(spacing: 6) {
                            if client.loadingEarlier {
                                ProgressView().controlSize(.small)
                            }
                            Text(client.loadingEarlier ? "加载中…" : "加载更早")
                                .font(.footnote)
                        }
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(client.loadingEarlier)
                }
                ForEach(client.earlierMessages) { message in
                    MessageBubble(message: message).id(message.id)
                }
                ForEach(client.messages) { message in
                    MessageBubble(message: message).id(message.id)
                }
                Color.clear.frame(height: 1).id("bottom")
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
        .scrollDismissesKeyboard(.interactively)
        .onTapGesture { inputFocused = false }
        // 距底距离 → 迟滞判定：贴到 60pt 内跟随，离开 160pt 停跟随。
        // （单阈值会让"正在滚动"和"贴底"边界反复抖动）
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            geo.contentSize.height + geo.contentInsets.bottom
                - geo.contentOffset.y - geo.containerSize.height
        } action: { _, distance in
            if distance < 60 {
                if !atBottom { atBottom = true }
            } else if distance > 160 {
                if atBottom { atBottom = false }
            }
        }
        .onChange(of: client.messages) { _, _ in
            guard atBottom else { return }
            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
        }
        // 刚发出：必定跳到最新（本地回显不等快照）
        .onChange(of: client.pendingEcho) { _, echo in
            if echo != nil { jumpToBottom(proxy) }
        }
        // 审批 / 提问出现：焦点在这里，滚到底让用户看到
        .onChange(of: client.approval) { _, value in
            if value != nil { jumpToBottom(proxy) }
        }
        .onChange(of: client.question) { _, value in
            if value != nil { jumpToBottom(proxy) }
        }
    }

    private func jumpToBottom(_ proxy: ScrollViewProxy) {
        atBottom = true
        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
    }

    /// 空对话引导：告诉用户手机能干什么，并给出可一键启动的快捷动作
    /// （与桌面 AgentEmptyStateView 同思路）。
    private var chatEmptyState: some View {
        VStack(spacing: 18) {
            DesireEmptyState(
                icon: "bubble.left.and.bubble.right",
                title: "开始对话",
                message: client.desktopOnline
                    ? "说一句话，Mac 上的 Agent 就开始干活。\n需要你批准的步骤会在这里弹出。"
                    : "Mac 当前离线。消息会先排队，它上线后自动送达。")
            if !client.quickActions.isEmpty {
                quickActionGrid
                    .padding(.horizontal, 4)
            }
        }
        .padding(.top, 20)
    }

    private var quickActionGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 150), spacing: 8)],
            spacing: 8
        ) {
            ForEach(client.quickActions) { action in
                Button {
                    client.quickAction(key: action.key)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: action.icon)
                            .font(.system(size: 11, weight: .medium))
                        Text(action.title)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(DesireUI.cardFill)
                    )
                }
                .buttonStyle(.plain)
                .disabled(client.busy)
            }
        }
    }

    private var queuedBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "tray.full")
            Text("已排队，Mac 上线后自动送达")
        }
        .font(.caption2)
        .foregroundStyle(.orange)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var reconnectBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.triangle.2.circlepath")
            Text("连接断开 · 自动重连中")
        }
        .font(.caption2)
        .foregroundStyle(.red)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Agent 停靠区

    /// 快捷动作（浮在最上，**不在底板里**）→ 底板内：计划 / 子代理 / 排队 /
    /// 提问 / 审批 / 输入胶囊。
    ///
    /// 快捷动作行属于"建议"，不是输入控件的一部分；把它留在底板里会把那条实色
    /// 底撑得很高（用户实测："黑色背景太高了"）。
    private func agentDock(proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 8) {
            if showsQuickActions {
                QuickActionBarView(
                    actions: client.quickActions,
                    canRegenerate: client.canRegenerate,
                    disabled: client.busy,
                    onAction: { client.quickAction(key: $0) },
                    onRegenerate: { client.regenerate() })
                    .padding(.horizontal, 12)
            }

            VStack(spacing: 8) {
                if let board = client.board, !board.blocks.isEmpty {
                    BoardStripView(board: board)
                }
                if !client.plan.isEmpty {
                    PlanStripView(steps: client.plan)
                }
                if !client.subagents.isEmpty {
                    SubagentStripView(subagents: client.subagents)
                }
                if !client.queued.isEmpty {
                    QueuedStripView(
                        queued: client.queued,
                        onRemove: { client.removeQueued(id: $0) },
                        onClearAll: { client.clearQueued() })
                }
                if let question = client.question {
                    RemoteQuestionCard(question: question) { text in
                        client.answer(id: question.id, text: text)
                    }
                    .disabled(!client.desktopOnline)
                    .opacity(client.desktopOnline ? 1 : 0.55)
                }
                if let approval = client.approval {
                    RemoteApprovalBar(approval: approval) { decision in
                        client.approve(id: approval.id, decision: decision)
                    }
                    .disabled(!client.desktopOnline)
                    .opacity(client.desktopOnline ? 1 : 0.55)
                }
                if !client.outbox.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.up")
                        Text("\(client.outbox.count) 条消息排队中 · Mac 上线后自动发送")
                        Spacer(minLength: 0)
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                }
                floatingInputBar
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 8)
            // 不透明底板只包住需要遮住下方消息的交互区（输入胶囊原本是
            // `.ultraThinMaterial`，滚过来的消息会透过它显形）
            .background(Color(uiColor: .systemBackground))
        }
        // 「最新」键浮在停靠区上方（不占布局高度，免得滚动时整块跳一下）
        .overlay(alignment: .topTrailing) {
            if !atBottom {
                jumpPill(proxy)
                    .offset(y: -40)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: atBottom)
    }

    private func jumpPill(_ proxy: ScrollViewProxy) -> some View {
        Button {
            jumpToBottom(proxy)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 10, weight: .semibold))
                Text("最新")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(.ultraThinMaterial)
                    .shadow(color: .black.opacity(0.12), radius: 6, x: 0, y: 2)
            )
            .overlay(
                Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5)
            )
            .padding(.trailing, 8)
        }
        .buttonStyle(.plain)
    }

    private var showsQuickActions: Bool {
        !client.messages.isEmpty
            && !client.busy
            && client.question == nil
            && client.approval == nil
            && (!client.quickActions.isEmpty || client.canRegenerate)
    }


    // MARK: - 手机发图（v0.8.69）

    /// 相册多选 → 压缩 → 分片上行；逐张回显状态（成功/失败文案进消息流）。
    private func sendPickedPhotos(_ items: [PhotosPickerItem]) async {
        photoUploading = true
        defer { photoUploading = false }
        for (offset, item) in items.enumerated() {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                client.messages.append(ChatMessage(
                    id: "photo-err-\(UUID().uuidString)", role: "assistant",
                    content: "第 \(offset + 1) 张图片读取失败。", reasoning: nil,
                    toolCalls: nil))
                continue
            }
            let name = "IMG-\(Int(Date().timeIntervalSince1970))-\(offset + 1).jpg"
            if let error = await client.sendPhoto(uiImage: image, name: name) {
                client.messages.append(ChatMessage(
                    id: "photo-err-\(UUID().uuidString)", role: "assistant",
                    content: "图片发送失败：\(error)", reasoning: nil, toolCalls: nil))
            } else {
                client.messages.append(ChatMessage(
                    id: "photo-ok-\(UUID().uuidString)", role: "assistant",
                    content: "📷 图片已发送到 Mac（\(name)）——Agent 可用 lookImage 查看。",
                    reasoning: nil, toolCalls: nil))
            }
        }
    }

    // MARK: - 手机发文件（v0.8.92 件 3）

    /// 文档选择器：逐个读取 → 端到端加密 → blob 中转 → 推一帧 file。逐个回显结果。
    private func sendPickedFiles(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result else { return }
        Task {
            photoUploading = true
            defer { photoUploading = false }
            for url in urls {
                let name = url.lastPathComponent
                // 文档提供方给的是安全作用域地址：读之前要先拿到访问权
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
                    ?? "application/octet-stream"
                var error: String? = "文件读取失败"
                if let data = try? Data(contentsOf: url) {
                    error = await client.sendFile(data: data, name: name, mime: mime)
                }
                client.messages.append(ChatMessage(
                    id: "file-\(UUID().uuidString)", role: "assistant",
                    content: error.map { "文件发送失败：\($0)" } ?? "📎 文件已发给 Mac（\(name)），保存后会再提示。",
                    reasoning: nil, toolCalls: nil))
            }
        }
    }

    // MARK: - 漂浮输入胶囊

    private var floatingInputBar: some View {
        // 间距 8 → 6、左右内边距 16 → 12：左侧两个图标按钮不再占大块空间，
        // 打字区变宽（原来两个 38pt 圆按钮 + 大间距挤掉了不少宽度）。
        HStack(spacing: 6) {
            statusButton
            PhotosPicker(selection: $pendingPhotoItems, maxSelectionCount: 3,
                         matching: .images) {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(photoUploading)
            .accessibilityLabel("发图片给 Agent")
            Button {
                showFilePicker = true
            } label: {
                Image(systemName: "doc.badge.plus")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(photoUploading)
            .accessibilityLabel("发文件给 Agent")
            .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.item],
                          allowsMultipleSelection: true, onCompletion: sendPickedFiles)
            // 拍摄入口（v0.8.69）：相机不可用（模拟器）时点击给提示而非死按钮。
            Button {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    showCamera = true
                } else {
                    client.messages.append(ChatMessage(
                        id: "cam-err-\(UUID().uuidString)", role: "assistant",
                        content: "相机不可用——请从相册选择图片。", reasoning: nil,
                        toolCalls: nil))
                }
            } label: {
                Image(systemName: "camera")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(photoUploading)
            .accessibilityLabel("拍照发给 Agent")
            micButton
            TextField(placeholder, text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.plain)
                .font(.body)
                .focused($inputFocused)
                .disabled(awaitingApproval)
            sendButton
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            // 实色而非 `.ultraThinMaterial`：半透明会让下方消息透上来
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(uiColor: .secondarySystemBackground))
                .shadow(color: .black.opacity(0.12), radius: 10, x: 0, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: client.question?.id)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: client.approval?.id)
    }

    private var placeholder: String {
        if awaitingApproval { return "请先处理上方的工具审批…" }
        if answering { return "回答 Agent 的问题…" }
        return "Message…"
    }

    /// 状态入口：模型 / 上下文 / FULL ACCESS / 本回合控制的弹窗开关。
    /// 做成**无底色的纯图标**（原来是个 38pt 实心圆）：输入条左边原本挤着两个
    /// 同样大的圆按钮，把打字空间压掉一大截。右下小圆点仍表示"回合进行中"。
    private var statusButton: some View {
        Button {
            showStatus = true
        } label: {
            Image(systemName: "gauge.with.needle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(client.fullAccess ? .orange : .secondary)
                .frame(width: 30, height: 30)
                .overlay(alignment: .topTrailing) {
                    if client.busy {
                        Circle()
                            .fill(client.paused ? Color.orange : DesireUI.brand)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().strokeBorder(Color(.secondarySystemBackground), lineWidth: 1.5))
                            .offset(x: 2, y: -2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Agent 状态")
    }

    private var micButton: some View {
        Button {
            if voice.isRecording {
                voice.stop()
            } else {
                voice.start()
            }
        } label: {
            Image(systemName: voice.isRecording ? "mic.fill" : "mic")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(voice.isRecording ? .red : .secondary)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!voice.isAvailable || awaitingApproval)
    }

    private var sendButton: some View {
        Button {
            send()
        } label: {
            ZStack {
                Circle()
                    .fill(sendTint)
                    .frame(width: 34, height: 34)
                Image(systemName: sendMode == .stop ? "stop.fill" : "arrow.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(sendMode == .disabled ? Color.secondary : .white)
            }
        }
        .buttonStyle(.plain)
        .disabled(sendMode == .disabled)
        .keyboardShortcut(.return, modifiers: .command)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: sendTint)
    }

    // MARK: - 输入条模式

    /// 输入条语义：作答 / 停止 / 发送 / 不可用。
    /// 关键修正：回合进行中输入文字**不再是取消整轮**（旧版一点发送就取消，
    /// 用户想追加一句话却把 Agent 打断了）——文字照常发出，桌面自动排队。
    private enum SendMode {
        case answering
        case stop
        case send
        case disabled
    }

    private var answering: Bool { client.question != nil }
    private var awaitingApproval: Bool { client.approval != nil }

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var sendMode: SendMode {
        if awaitingApproval { return .stop }
        if answering { return hasDraft ? .answering : .disabled }
        if hasDraft { return .send }
        return client.busy ? .stop : .disabled
    }

    private var sendTint: Color {
        switch sendMode {
        case .stop: .red
        case .answering, .send: RootView.brand
        case .disabled: Color(.secondarySystemBackground)
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        switch sendMode {
        case .answering:
            guard let question = client.question else { return }
            client.answer(id: question.id, text: text)
            draft = ""
        case .send:
            atBottom = true
            client.sendPrompt(text)
            draft = ""
        case .stop:
            client.sendCancel()
        case .disabled:
            break
        }
    }

    // MARK: - 录音浮条

    private var recordingBar: some View {
        HStack(spacing: 8) {
            PulsingDot()
            Text("听写中")
                .font(.caption)
                .fontWeight(.medium)
                .foregroundStyle(.red.opacity(0.8))
            if !voice.transcribedText.isEmpty {
                Text(voice.transcribedText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("完成") {
                voice.stop()
                if !voice.transcribedText.isEmpty { draft = voice.transcribedText }
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.red.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct PulsingDot: View {
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(.red.opacity(0.2))
                .frame(width: 14, height: 14)
                .scaleEffect(isPulsing ? 1.4 : 1.0)
            Circle()
                .fill(.red)
                .frame(width: 6, height: 6)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }
}

/// Mac 当前会话的白板条（快照 board 帧）：标题 + 逐块类型/标题/预览。
/// 与任务计划条同层——白板在聊天流里由 Mac 端内嵌卡承担，手机端是
/// "读板"视图（编辑仍在桌面）。
struct BoardStripView: View {
    let board: RemoteBoard
    @State private var showsDetail = false

    private var typeIcon: (String, String) {
        switch board.blocks.first?.type {
        case "chart": return ("chart.bar", "图表")
        case "image": return ("photo", "截图")
        case "table": return ("tablecells", "表格")
        case "mermaid": return ("flowchart", "流程图")
        default: return ("note.text", "便签")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "rectangle.dashed")
                    .foregroundStyle(.tint)
                Text("白板 · \(board.title)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(board.blocks.count) 块")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(board.blocks.enumerated()), id: \.offset) { _, block in
                VStack(alignment: .leading, spacing: 3) {
                    // v0.7.23：note 全文 / 表格行渲染（旧 Mac 无这些字段时
                    // 退回 preview——两端向后兼容）。
                    HStack(spacing: 5) {
                        Image(systemName: block.type == "image" ? "photo" :
                              block.type == "chart" ? "chart.bar" :
                              block.type == "table" ? "tablecells" :
                              block.type == "mermaid" ? "flowchart" : "note.text")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(block.title ?? typeLabel(block.type))
                            .font(.caption.weight(.medium))
                        Spacer()
                        Text("\(block.contentLength) 字符")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    if let thumb = block.imageThumb, let image = decodeDataURI(thumb) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 160)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    } else if let rows = block.rows, !rows.isEmpty {
                        BoardMiniTable(rows: rows)
                    } else if let text = block.text, !text.isEmpty {
                        Text(text)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(6)
                    } else if block.type != "image", !block.preview.isEmpty {
                        Text(block.preview)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.tertiarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 12)
        .onTapGesture { showsDetail = true }
        .sheet(isPresented: $showsDetail) {
            BoardDetailView(board: board)
        }
    }

    private func typeLabel(_ type: String) -> String {
        switch type {
        case "image": return "截图"
        case "chart": return "图表"
        case "table": return "表格"
        case "mermaid": return "流程图"
        default: return "便签"
        }
    }
}

/// 白板只读详情（v0.7.23）：逐块完整呈现——note 全文 / 表格网格 / 图片内联；
/// flow/mindmap/chart 显示类型与预览（手机端不做渲染器，如实降级）。
private struct BoardDetailView: View {
    let board: RemoteBoard
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(board.blocks.enumerated()), id: \.offset) { _, block in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 5) {
                                Image(systemName: icon(block.type))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(block.title ?? block.type)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("\(block.contentLength) 字符")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            if let thumb = block.imageThumb, let image = decodeDataURI(thumb) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            } else if let rows = block.rows, !rows.isEmpty {
                                BoardMiniTable(rows: rows)
                            } else if let text = block.text, !text.isEmpty {
                                Text(text)
                                    .font(.callout)
                                    .textSelection(.enabled)
                            } else {
                                Text(block.preview.isEmpty
                                     ? "（本端不支持的内容类型，编辑请在桌面端）"
                                     : block.preview)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    if let comments = board.comments, !comments.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 5) {
                                Image(systemName: "text.bubble")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("评论（\(comments.filter { !$0.resolved }.count) 未解决）")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                            }
                            ForEach(Array(comments.enumerated()), id: \.offset) { _, comment in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(comment.text)
                                        .font(.callout)
                                    Text("\(comment.target) · \(comment.author)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .opacity(comment.resolved ? 0.55 : 1)
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(12)
            }
            .navigationTitle(board.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func icon(_ type: String) -> String {
        switch type {
        case "image": return "photo"
        case "chart": return "chart.bar"
        case "table": return "tablecells"
        case "mermaid": return "flowchart"
        default: return "note.text"
        }
    }
}

/// 只读迷你表格（行/列都来自 Mac 的截断载荷）。
private struct BoardMiniTable: View {
    let rows: [[String]]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                        Text(cell)
                            .font(.caption2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                    }
                }
                .background(index == 0 ? Color(.tertiarySystemBackground) : .clear)
                if index < rows.count - 1 {
                    Divider()
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(.separator), lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// data URI → UIImage（白板缩略图内联）。
private func decodeDataURI(_ uri: String) -> UIImage? {
    guard let comma = uri.firstIndex(of: ","),
          let data = Data(base64Encoded: String(uri[uri.index(after: comma)...]),
                          options: .ignoreUnknownCharacters) else { return nil }
    return UIImage(data: data)
}
