import SwiftUI

/// Bottom input area for the AI panel. A single rounded capsule that
/// auto-grows with content, with an inline send button and a context
/// strip above (question prompt / quick action shortcut).
struct AgentInputBar: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @Binding var text: String
    let isProcessing: Bool
    let awaitingQuestion: Bool
    let canSubmit: Bool
    /// User-attached image data URIs awaiting send (vision input).
    var attachments: [String] = []
    var onAddAttachment: () -> Void = {}
    var onRemoveAttachment: (Int) -> Void = { _ in }
    /// 待发文件附件（v0.9.19 ②-1）：文本已抽取、有界。
    var fileAttachments: [AttachmentCore.Attachment] = []
    var onAddFileAttachment: () -> Void = {}
    var onRemoveFileAttachment: (Int) -> Void = { _ in }
    /// `@` 引用的标签页（v0.8.22）：面板持有，这里编辑（芯片可移除）。
    @Binding var tabRefs: [AgentTabReference]
    /// 可引用的标签页快照（当前窗口的 http(s) 标签）。
    var tabCandidates: [AgentTabReference] = []
    /// 待发送的消息引用（v0.9.22 ②-2）：显示在输入框上方，可移除。
    var quote: QuotedMessage? = nil
    var onClearQuote: () -> Void = {}
    var onSubmit: () -> Void
    /// Stops a running agent turn. While processing, the send button turns
    /// into a stop button and routes here.
    var onCancel: () -> Void = {}
    var onCancelQuestion: () -> Void
    @FocusState.Binding var isFocused: Bool
    /// 输入历史翻阅（↑/↓）。返回要填入的文本；nil = 没有可翻的。
    /// **只在输入框为空或正在翻阅时接管方向键**，否则让 TextEditor 自己移动光标。
    var onHistoryUp: (() -> String?)?
    var onHistoryDown: (() -> String?)?
    /// 正在翻阅历史（由调用方维护）：为空时按 ↓ 应该回到空白草稿。
    var isBrowsingHistory: Bool = false
    /// Voice input manager — nil hides the mic button.
    var voiceManager: VoiceInputManager? = nil
    /// Model/provider switcher capsule — right group, next to send.
    var modelMenu: AnyView = AnyView(EmptyView())
    /// 思考等级下拉（🧠 等级 ⌄）— 模型选择器**右侧**（用户参照主流客户端布局）。
    var thinkingMenu: AnyView = AnyView(EmptyView())
    /// 上下文占用 chip（gauge %）— 模型选择器**左侧**；同源 store.contextFraction。
    var contextChip: AnyView = AnyView(EmptyView())
    /// Inline FULL ACCESS toggle pill — left utility group.
    var fullAccessPill: AnyView = AnyView(EmptyView())
    /// 会话级临时指令按钮（sparkles）：nil 隐藏；点击弹编辑（面板侧管理）。
    /// 指令活跃时由面板在输入框上方显示指令条，这里只是入口。
    var onSessionDirective: (() -> Void)? = nil
    /// 指令活跃态（按钮高亮提示）。
    var isSessionDirectiveActive: Bool = false

    @State private var isHoveringSend = false
    /// slash 候选菜单：输入以 "/" 开头且尚无参数空格时弹出（过滤命令）。
    @State private var slashHighlight = 0
    @State private var slashDismissed = false
    /// `@` 候选高亮（v0.8.22）。
    @State private var atHighlight = 0

    // MARK: - Slash 候选菜单

    private var slashPrefix: String? {
        guard text.hasPrefix("/"), !text.contains(" "), !slashDismissed else { return nil }
        return String(text.dropFirst()).lowercased()
    }
    private var slashSuggestions: [(command: String, description: String)] {
        guard let prefix = slashPrefix else { return [] }
        return AgentSlashParsing.suggestions(prefix: prefix)
    }
    private var slashMenuVisible: Bool { !slashSuggestions.isEmpty }
    private var slashEffectiveIndex: Int {
        guard !slashSuggestions.isEmpty else { return 0 }
        return min(max(slashHighlight, 0), slashSuggestions.count - 1)
    }

    /// Enter：已敲完整命令 → 直接执行；否则补全高亮候选（保留已输入的参数）。
    private func completeSlash(at index: Int? = nil) {
        let idx = index ?? slashEffectiveIndex
        guard slashSuggestions.indices.contains(idx) else { return }
        let selected = slashSuggestions[idx].command
        text = "/" + selected + " "
        slashHighlight = 0
        slashDismissed = false
    }

    // MARK: - @ 标签引用（v0.8.22）

    /// 末尾以 `@` 开头的词 = 引用查询（slash 输入时不打扰；邮箱里的 @ 不触发）。
    private var atToken: String? {
        guard !text.hasPrefix("/"), !slashMenuVisible else { return nil }
        guard let trailing = text.split(separator: " ", omittingEmptySubsequences: false).last else {
            return nil
        }
        let token = String(trailing)
        guard token.hasPrefix("@") else { return nil }
        return String(token.dropFirst())
    }

    private var tabSuggestions: [AgentTabReference] {
        guard let token = atToken else { return [] }
        let query = token.lowercased()
        let matches = tabCandidates.filter { candidate in
            query.isEmpty
                || candidate.title.lowercased().contains(query)
                || candidate.url.lowercased().contains(query)
        }
        return Array(matches.prefix(6))
    }

    private var tabMenuVisible: Bool { !tabSuggestions.isEmpty }

    private var tabEffectiveIndex: Int {
        guard !tabSuggestions.isEmpty else { return 0 }
        return min(max(atHighlight, 0), tabSuggestions.count - 1)
    }

    /// 选中候选：加进引用列表，并删掉输入里那截 `@token`。
    private func attachTab(at index: Int? = nil) {
        let idx = index ?? tabEffectiveIndex
        guard tabSuggestions.indices.contains(idx) else { return }
        let candidate = tabSuggestions[idx]
        if !tabRefs.contains(where: { $0.id == candidate.id }) {
            tabRefs.append(candidate)
        }
        let parts = text.split(separator: " ", omittingEmptySubsequences: false)
        if let last = parts.last, last.hasPrefix("@") {
            text = parts.dropLast().joined(separator: " ")
        }
        atHighlight = 0
        isFocused = true
    }

    var body: some View {
        VStack(spacing: 6) {
            if awaitingQuestion {
                contextStrip
            }
            downloadSuggestStrip
            if !attachments.isEmpty {
                attachmentStrip
            }
            if !fileAttachments.isEmpty {
                fileAttachmentStrip
            }
            if !tabRefs.isEmpty {
                tabRefStrip
            }
            if let quote {
                quoteStrip(quote)
            }
            // slash 候选菜单：输入框**上方**的独立浮卡（不占胶囊内部空间）
            if slashMenuVisible {
                slashMenu
            }
            if tabMenuVisible {
                tabMenu
            }
            inputCapsule
                .onChange(of: text) { _, newValue in
                    // 只在输入**清空**时复位"忽略"——点击"下载它"填入的指令
                    // 本身仍含媒体 URL，立即复位会让建议条去骚扰刚生成的 prompt。
                    if downloadSuggestDismissed, newValue.trimmingCharacters(in: .whitespaces).isEmpty {
                        downloadSuggestDismissed = false
                    }
                }
            voiceStatusLine
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(inputBackground)
        .overlay(alignment: .top) {
            Divider().opacity(0.5)
        }
    }

    // MARK: - 下载智能建议（v0.8.6）

    /// 检测输入里的媒体/文件 URL（≥2 个建议批量引擎）。可按站点关闭
    /// （UserDefaults `downloadSuggest.disabledHosts`）。
    @State private var downloadSuggestDismissed = false
    private var disabledDownloadHosts: Set<String> {
        Set(AppPrefs.defaults.stringArray(forKey: "downloadSuggest.disabledHosts") ?? [])
    }

    private var downloadSuggest: MediaURLDetector.Suggestion? {
        // slash 命令输入时不打扰。
        guard !text.hasPrefix("/"), !downloadSuggestDismissed else { return nil }
        return MediaURLDetector.suggest(for: text, disabledHosts: disabledDownloadHosts)
    }

    @ViewBuilder
    private var downloadSuggestStrip: some View {
        if let suggestion = downloadSuggest, !isProcessing {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(appAccent)
                switch suggestion {
                case .single(let url, let host, let kind):
                    Text(String(localized: "检测到\(kind.label)链接 — 用下载引擎？"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button(String(localized: "下载它")) {
                        text = String(format: String(localized: "用 downloadMedia 下载这个文件：%@（来源 %@）"), url, host)
                        downloadSuggestDismissed = true
                    }
                    .font(.system(size: 11, weight: .medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(appAccent)
                case .batch(let urls, let hosts):
                    Text(String(localized: "检测到 \(urls.count) 个媒体链接 — 用批量引擎？"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button(String(localized: "批量下载")) {
                        text = String(format: String(localized: "用批量下载引擎下载以下 %@ 个链接（站点 %@），保存到默认下载目录：\n%@"), urls.count, hosts.joined(separator: ", "), urls.joined(separator: "\n"))
                        downloadSuggestDismissed = true
                    }
                    .font(.system(size: 11, weight: .medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(appAccent)
                }
                Button {
                    muteThisSite(suggestion)
                    downloadSuggestDismissed = true
                } label: {
                    Image(systemName: "bell.slash")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "不再提示此站点"))
                Button {
                    downloadSuggestDismissed = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "忽略"))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(appAccent.opacity(0.07))
            )
        }
    }

    private func muteThisSite(_ suggestion: MediaURLDetector.Suggestion) {
        let hosts: [String]
        switch suggestion {
        case .single(_, let host, _): hosts = [host]
        case .batch(_, let list): hosts = list
        }
        var set = disabledDownloadHosts
        set.formUnion(hosts)
        AppPrefs.defaults.set(Array(set), forKey: "downloadSuggest.disabledHosts")
    }

    // MARK: - Context strip

    private var contextStrip: some View {
        HStack(spacing: 6) {
            Image(systemName: "ellipsis.bubble.fill")
                .font(.system(size: 11))
                .foregroundStyle(appAccent)
            Text("Asking about this page")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Button("Cancel", action: onCancelQuestion)
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.red)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule().fill(appAccent.opacity(0.10))
        )
        .overlay(
            Capsule().stroke(appAccent.opacity(0.25), lineWidth: 0.5)
        )
    }

    // MARK: - Attachments

    /// Thumbnails of pending image attachments with remove buttons.
    private var attachmentStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                // 快照枚举：删除附件会让数组变短，`attachments.indices` 当 id 时
                // SwiftUI 可能拿旧下标去取新数组（Index out of range）。
                ForEach(Array(attachments.enumerated()), id: \.offset) { idx, uri in
                    attachmentThumb(uri: uri, index: idx)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    /// 文件附件的胶囊条（v0.9.19 ②-1）。
    private var fileAttachmentStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(fileAttachments.enumerated()), id: \.offset) { idx, file in
                    fileAttachmentChip(file: file, index: idx)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func fileAttachmentChip(file: AttachmentCore.Attachment, index: Int) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "doc.text")
                .font(.system(size: 10))
            Text(file.name)
                .font(.system(size: 10))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 130)
            Button { onRemoveFileAttachment(index) } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Remove")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color(nsColor: .controlBackgroundColor).opacity(0.7)))
        .overlay(Capsule().stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5))
        .help(file.truncated ? String(localized: "Attachment text was truncated") : file.name)
    }

    private func attachmentThumb(uri: String, index: Int) -> some View {
        ZStack(alignment: .topTrailing) {
            if let data = imageData(uri), let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5)
                    )
            }
            Button {
                onRemoveAttachment(index)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.white, .black.opacity(0.65))
            }
            .buttonStyle(.plain)
            .offset(x: 5, y: -5)
            .help("Remove")
        }
        .padding(.trailing, 5)
    }

    private func imageData(_ uri: String) -> Data? {
        guard uri.hasPrefix("data:image/"),
              let comma = uri.firstIndex(of: ","),
              let base64 = uri[uri.index(after: comma)...].removingPercentEncoding else { return nil }
        return Data(base64Encoded: String(base64))
    }

    // MARK: - Input capsule

    private var inputCapsule: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                        // 与 TextEditor 的 padding + 它的原生文本内缩对齐，
                        // 光标不会压在占位文字上（编辑器上边距改大后这里跟着调）。
                        .padding(.horizontal, 14)
                        .padding(.top, 12)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $text)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .focused($isFocused)
                    .padding(.horizontal, 10)
                    // 上边距比下边大：单行时文字不要贴着边框（用户实测反馈）。
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                    .frame(minHeight: 32, maxHeight: 120)
                    .onKeyPress(.upArrow) {
                        if tabMenuVisible {
                            atHighlight = max(0, tabEffectiveIndex - 1)
                            return .handled
                        }
                        // slash 菜单可见时 ↑ 移动高亮（优先于历史翻阅）。
                        if slashMenuVisible {
                            slashHighlight = max(0, slashEffectiveIndex - 1)
                            return .handled
                        }
                        // 空输入框（或已在翻阅）时把 ↑ 交给历史；否则保留光标移动。
                        guard text.isEmpty || isBrowsingHistory else { return .ignored }
                        guard let recalled = onHistoryUp?() else { return .ignored }
                        text = recalled
                        return .handled
                    }
                    .onKeyPress(.downArrow) {
                        if tabMenuVisible {
                            atHighlight = min(tabSuggestions.count - 1, tabEffectiveIndex + 1)
                            return .handled
                        }
                        if slashMenuVisible {
                            slashHighlight = min(slashSuggestions.count - 1, slashEffectiveIndex + 1)
                            return .handled
                        }
                        guard isBrowsingHistory else { return .ignored }
                        text = onHistoryDown?() ?? ""
                        return .handled
                    }
                    .onKeyPress(keys: [.return]) { press in
                        // Mainstream chat semantics: Enter sends,
                        // Shift+Enter inserts a newline, ⌘+Return is
                        // handled upstream.
                        if press.modifiers.contains(.shift)
                            || press.modifiers.contains(.command) {
                            return .ignored
                        }
                        if tabMenuVisible {
                            attachTab()
                            return .handled
                        }
                        // slash 菜单可见：已敲完整命令 → 直接执行；否则补全
                        // 高亮候选（保留已输入的参数文本），菜单随之关闭。
                        if slashMenuVisible {
                            if AgentSlashParsing.parse(text) != nil {
                                Task { @MainActor in onSubmit() }
                            } else {
                                completeSlash()
                            }
                            return .handled
                        }
                        // **不能直接同步提交**：SwiftUI 的 `.onKeyPress` 处理器在更新
                        // 事务里执行，而提交会写一堆 `@Published`，于是每条写入都报
                        // "Publishing changes from within view updates"（用户实测：
                        // 一次回车刷出 59 条）。跳到下一个主线程回合再发。
                        Task { @MainActor in onSubmit() }
                        return .handled
                    }
            }

            // Controls live in their OWN full-width row below the text —
            // beside a greedy TextEditor they'd all bunch to the right.
            // 统一间距：相邻控件一律 6pt（此前 4/6 混用，看起来忽紧忽松）。
            // 右侧组按用户要求"上下文用量 · 模型 · 思考等级"三件排开（参照
            // 主流客户端：gauge% 在模型左侧、🧠 等级在右侧）。
            HStack(spacing: 6) {
                fullAccessPill
                attachButton
                directiveButton
                micButton
                Spacer(minLength: 6)
                contextChip
                modelMenu
                thinkingMenu
                sendButton
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(borderColor, lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.04), radius: 2, y: 1)
    }

    /// Shows listening indicator or voice input errors.
    @ViewBuilder
    // MARK: - Slash 候选菜单

    /// 已引用标签的芯片行（可逐条移除）。
    private var tabRefStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tabRefs) { ref in
                    HStack(spacing: 4) {
                        Image(systemName: "link")
                            .font(.system(size: 9, weight: .medium))
                        Text(ref.title)
                            .font(.system(size: 10.5))
                            .lineLimit(1)
                        Button {
                            tabRefs.removeAll { $0.id == ref.id }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: "Remove"))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(appAccent.opacity(0.10)))
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// 消息引用芯片（v0.9.22 ②-2）：引用摘要 + 移除。值不进输入框，发送时随消息带上。
    private func quoteStrip(_ quote: QuotedMessage) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "quote.bubble")
                .font(.system(size: 9, weight: .medium))
            Text(quote.excerpt)
                .font(.system(size: 10.5))
                .lineLimit(1)
                .truncationMode(.tail)
            Button(action: onClearQuote) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.plain)
            .help(String(localized: "Remove"))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(appAccent.opacity(0.10)))
        .foregroundStyle(.secondary)
        .accessibilityIdentifier("agent.quote.chip")
    }

    /// `@` 候选菜单：输入框上方的独立浮卡（与 slash 菜单同款材质）。
    private var tabMenu: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(tabSuggestions.enumerated()), id: \.element.id) { index, candidate in
                Button {
                    attachTab(at: index)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "tab")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(candidate.title.isEmpty ? candidate.url : candidate.title)
                                .font(.system(size: 11.5, weight: .medium))
                                .lineLimit(1)
                            Text(candidate.url)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 6)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                    .background(
                        index == tabEffectiveIndex
                            ? AnyShapeStyle(.tint.opacity(0.15))
                            : AnyShapeStyle(.clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }

    private var slashMenu: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(slashSuggestions.enumerated()), id: \.element.command) { index, suggestion in
                        Button {
                            completeSlash(at: index)
                            isFocused = true
                        } label: {
                            HStack(spacing: 8) {
                                Text("/\(suggestion.command)")
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 8)
                                Text(suggestion.description)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                            .background(
                                index == slashEffectiveIndex
                                    ? AnyShapeStyle(.tint.opacity(0.15))
                                    : AnyShapeStyle(.clear)
                            )
                        }
                        .buttonStyle(.plain)
                        .id(suggestion.command)
                    }
                }
                .padding(.vertical, 4)
            }
            .onChange(of: slashHighlight) { _, newIndex in
                // 键盘高亮越过可视区时自动跟随滚动（居中）。
                guard slashSuggestions.indices.contains(newIndex),
                      let cmd = slashSuggestions[newIndex].command as String? else { return }
                withAnimation(.easeOut(duration: 0.1)) {
                    proxy.scrollTo(cmd, anchor: .center)
                }
            }
        }
        .frame(maxHeight: 190)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }

    @ViewBuilder
    private var voiceStatusLine: some View {
        if let vm = voiceManager {
            if let err = vm.errorMessage {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                    Text(err)
                        .font(.system(size: 11))
                        .lineLimit(2)
                }
                .foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .padding(.top, 2)
            } else if vm.isRecording {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 6, height: 6)
                    Text("正在聆听… 说话即可")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
                .padding(.top, 2)
            }
        }
    }

    /// Opens the image picker (panel handled by the parent).
    /// 输入栏控件的**共同规格**：26pt 高、同一描边与底色。
    /// 此前是"20pt 胶囊 + 28pt 圆钮 + 三种描边"，一行里四种观感（用户反馈"和谐一点"）。
    private enum Control {
        static let size: CGFloat = 26
        static let fill = Color(nsColor: .controlBackgroundColor).opacity(0.6)
        static let stroke = Color(nsColor: .separatorColor).opacity(0.4)
        static let strokeWidth: CGFloat = 0.5
    }

    private var attachButton: some View {
        Menu {
            Button(String(localized: "Attach Images…")) { onAddAttachment() }
            Button(String(localized: "Attach Files…")) { onAddFileAttachment() }
        } label: {
            Image(systemName: "paperclip")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.secondary)
                .frame(width: Control.size, height: Control.size)
                .background(Circle().fill(Control.fill))
                .overlay(Circle().stroke(Control.stroke, lineWidth: Control.strokeWidth))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Attach images or files")
    }

    private var directiveButton: some View {
        Button {
            onSessionDirective?()
        } label: {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isSessionDirectiveActive ? AnyShapeStyle(appAccent) : AnyShapeStyle(Color.secondary))
                .frame(width: Control.size, height: Control.size)
                .background(Circle().fill(Control.fill))
                .overlay(Circle().stroke(Control.stroke, lineWidth: Control.strokeWidth))
        }
        .buttonStyle(.plain)
        .help(String(localized: "Session instruction (this conversation only)"))
    }

    @ViewBuilder
    private var micButton: some View {
        if let vm = voiceManager {
            Button {
                vm.toggle()
            } label: {
                Circle()
                    .fill(Control.fill)
                    .frame(width: Control.size, height: Control.size)
                    .overlay(
                        Image(systemName: vm.isRecording ? "mic.fill" : "mic")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(vm.isRecording ? Color.red : Color.secondary)
                    )
                    .overlay(
                        Circle().stroke(Control.stroke, lineWidth: Control.strokeWidth)
                    )
            }
            .buttonStyle(.plain)
            .help(vm.isRecording ? "Stop listening" : "Voice input")
        }
    }

    /// Stop is only the button's role when there is nothing to send — typed
    /// text takes priority and goes to the queue instead.
    private var showsStop: Bool { isProcessing && !canSubmit }

    private var sendButton: some View {
        Button {
            if showsStop {
                onCancel()
            } else {
                onSubmit()
            }
        } label: {
            ZStack {
                Circle()
                    .fill(sendFill)
                    .frame(width: Control.size, height: Control.size)
                Image(systemName: showsStop ? "stop.fill" : "arrow.up")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(sendForeground)
            }
        }
        .buttonStyle(.plain)
        .disabled(!showsStop && !canSubmit)
        .help(showsStop ? "Stop (Esc)" : (isProcessing ? "Queue message" : "Send (⏎)"))
        .onHover { isHoveringSend = $0 }
        .animation(.hoverFast, value: isHoveringSend)
    }

    // MARK: - Background

    private var inputBackground: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [
                    Color(nsColor: .controlBackgroundColor).opacity(0.0),
                    Color(nsColor: .controlBackgroundColor).opacity(0.5),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    // MARK: - Computed

    private var placeholder: String {
        awaitingQuestion ? String(localized: "Ask about this page…") : String(localized: "Ask Agent…")
    }

    private var borderColor: Color {
        isFocused
            ? appAccent.opacity(0.55)
            : Color(nsColor: .separatorColor).opacity(0.6)
    }

    private var sendFill: Color {
        if showsStop { return Color.red.opacity(0.85) }
        if !canSubmit { return Control.fill }        // 与其他控件同一底色（禁用态不突兀）
        if isHoveringSend { return appAccent.opacity(0.85) }
        return appAccent
    }

    private var sendForeground: Color {
        if showsStop { return .white }
        if !canSubmit { return Color.secondary.opacity(0.4) }
        return .white
    }
}
