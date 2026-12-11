import Foundation

/// 上下文压缩：把发给模型的消息裁进预算。
///
/// **口径**：预算按**字符**（与输入框旁的"上下文占用%"同源，非 token —— token 需按
/// 模型分词，端上没有可靠的估算器；已落盘的逐条 `promptTokens` 可以用来校准，见优化清单）。
nonisolated enum ContextCompaction {
    /// 只裁不留痕。多数调用方用这个；需要"被裁轮次的要点"时用 `compactWithDigest`。
    static func compact(_ messages: [AgentMessage], budget: Int = 160_000) -> [AgentMessage] {
        compactWithDigest(messages, budget: budget).kept
    }

    /// Drops the OLDEST user-started conversation blocks while the estimated
    /// context size exceeds the budget. A block runs from a user message up
    /// to the next user message, so assistant tool_calls and their tool
    /// results always stay together — the provider's tool-call→tool-result
    /// pairing is never broken. The final block is never dropped.
    ///
    /// 同时返回被裁轮次的**机械摘要**（每轮"用户目标｜结论"，非模型生成）：被裁的
    /// 轮次不再是无声消失 —— 模型仍能从前文知道聊过什么（长对话"越聊越忘"的主因）。
    /// digestLimit ≤ 0 = 自适应（800 基础 + 每轮 150，封顶 4k，见 digest）。
    static func compactWithDigest(_ messages: [AgentMessage], budget: Int = 160_000,
                                  digestLimit: Int = 0) -> (kept: [AgentMessage], digest: String?) {
        compactWithDropped(messages, budget: budget, digestLimit: digestLimit).digestTuple
    }

    /// 同 `compactWithDigest`，额外返回**被裁轮次原文**（v0.8.71 批 3）：
    /// 自动压缩路径用它做 ① 归档（数据永不丢）② 旁路语义摘要的输入。
    static func compactWithDropped(_ messages: [AgentMessage], budget: Int = 160_000,
                                   digestLimit: Int = 0)
        -> (kept: [AgentMessage], digest: String?, dropped: [AgentMessage],
            digestTuple: (kept: [AgentMessage], digest: String?)) {
        let messages = Self.droppingDanglingToolCalls(messages)
        func size(_ m: AgentMessage) -> Int {
            (m.content?.count ?? 0)
                + (m.toolCalls?.reduce(0) { $0 + $1.function.arguments.count + $1.function.name.count } ?? 0)
        }
        let sizes = messages.map(size)
        var total = sizes.reduce(0, +)
        guard total > budget else {
            let t = (kept: messages, digest: nil as String?)
            return (messages, nil as String?, [], t)
        }

        let starts = messages.indices.filter { messages[$0].role == .user }
        guard starts.count > 1 else {
            let t = (kept: messages, digest: nil as String?)
            return (messages, nil as String?, [], t)
        }

        var keepStart = 0
        for (i, s) in starts.enumerated() {
            if total <= budget { break }
            if i == starts.count - 1 { break }   // never drop the final block
            let end = i + 1 < starts.count ? starts[i + 1] : messages.count
            total -= (s..<end).reduce(0) { $0 + sizes[$1] }
            keepStart = end
        }
        guard keepStart > 0 else {
            let t = (kept: messages, digest: nil as String?)
            return (messages, nil as String?, [], t)
        }

        let kept = Array(messages[keepStart...])
        let dropped = Array(messages[..<keepStart])
        let digest = Self.digest(for: dropped, limit: digestLimit)
        let tuple = (kept: kept, digest: digest.isEmpty ? nil : digest)
        return (kept, tuple.digest, dropped, tuple)
    }

    /// 请求侧"实际会发送"的字符总账（与 `compactWithDigest` 同一裁剪语义，
    /// 只算总账不建数组）——上下文占用芯片用它显示**发送侧**口径。此前芯片
    /// 算落盘全文/预算且封顶 100%：一条 48k 的 HTML 落盘后就永远钉死在
    /// 100% 红色警告，看起来像"压缩没触发"，实际每回合请求都在压缩
    /// （2026-11-15 用户反馈"没有触发自动压缩"的真因）。
    /// - Returns: `total` = 裁剪后总字符；`dropped` = 是否裁掉了最老轮次
    ///   （压缩已生效）；`stuck` = 超预算且没有任何可裁轮次（单轮巨型会话，
    ///   只有这种形态才是真的需要 /new）。
    static func estimatedSentTotal(_ messages: [AgentMessage], budget: Int = 160_000)
        -> (total: Int, dropped: Bool, stuck: Bool) {
        func size(_ m: AgentMessage) -> Int {
            (m.content?.count ?? 0)
                + (m.toolCalls?.reduce(0) { $0 + $1.function.arguments.count + $1.function.name.count } ?? 0)
        }
        let sizes = messages.map(size)
        let total = sizes.reduce(0, +)
        guard total > budget else { return (total, false, false) }
        let starts = messages.indices.filter { messages[$0].role == .user }
        guard starts.count > 1 else { return (total, false, true) }
        var running = total
        var keepStart = 0
        for (i, s) in starts.enumerated() {
            if running <= budget { break }
            if i == starts.count - 1 { break }   // never drop the final block
            let end = i + 1 < starts.count ? starts[i + 1] : messages.count
            running -= (s..<end).reduce(0) { $0 + sizes[$1] }
            keepStart = end
        }
        guard keepStart > 0 else { return (total, false, true) }
        return (running, true, false)
    }

    /// **悬空 tool_calls 清理**：应用在工具执行中途被杀时，最后一条 assistant 的
    /// tool_calls 没有等到结果 —— 原样发给 OpenAI 兼容服务会被直接拒绝
    /// （"assistant message with tool_calls must be followed by tool messages"），
    /// 且之后每一轮都会如此，会话等于报废。这里把**末尾**悬空的调用剥掉（正文保留；
    /// 正文也为空则整条丢弃）。中间的悬空（理论上的坏存储）不动 —— 只处理崩溃形态，
    /// 不猜更多。
    static func droppingDanglingToolCalls(_ messages: [AgentMessage]) -> [AgentMessage] {
        guard var last = messages.last, last.role == .assistant,
              !(last.toolCalls ?? []).isEmpty else { return messages }
        last.toolCalls = nil
        var out = Array(messages.dropLast())
        if !(last.content ?? "").isEmpty { out.append(last) }
        return out
    }

    /// **超长工具结果的请求侧摘要**（0.6.7 工具结果摘要缓存）：kept 轮次里的 tool
    /// 消息若超过阈值，**请求里**替换为「头部摘要 + 重取句柄」——落盘内容保持完整
    /// （面板/轨迹/历史会话都读原文）。模型需要全文时按句柄调 `getToolResult` 取回
    /// （或切片）。只动请求副本（AgentMessage 是值类型），每轮从完整 `messages`
    /// 重建，天然幂等。
    static func summarizingOversizedToolResults(
        _ messages: [AgentMessage],
        threshold: Int = 8_000,
        headChars: Int = 600
    ) -> (messages: [AgentMessage], savedChars: Int) {
        var saved = 0
        var out: [AgentMessage] = []
        out.reserveCapacity(messages.count)
        for message in messages {
            guard message.role == .tool,
                  let content = message.content, content.count > threshold,
                  let callID = message.toolCallId, !callID.isEmpty else {
                out.append(message)
                continue
            }
            let omitted = content.count - headChars
            let stub = String(content.prefix(headChars))
                + "\n[…tool result truncated: \(content.count) chars total, \(omitted) omitted — "
                + "call getToolResult(callId: \"\(callID)\") to read the full content (supports offset/length slices)]"
            saved += content.count - stub.count
            var trimmed = message
            trimmed.content = stub
            out.append(trimmed)
        }
        return (out, saved)
    }

    /// **巨型 user/assistant 消息的请求侧封顶**（0.7.6 上下文卫生）：块压缩
    /// "永不丢最后一块"，因此最后一条巨型的用户粘贴/超长回答会**原样进请求**
    /// ——一条消息就能吃掉大半预算且无任何防线（工具消息已有 8k 摘要管线，
    /// 不在此列）。只动请求副本：超限消息保留头 + 尾，中段换成省略标注——
    /// 模型仍能从头尾把握意图，比整条挤爆上下文好。最后一条 user 消息同样
    /// 封顶（截断是显式标注的，模型可提示用户内容过长）。
    static func cappingHugeMessages(
        _ messages: [AgentMessage],
        limit: Int = 40_000,
        headChars: Int = 20_000,
        tailChars: Int = 5_000
    ) -> (messages: [AgentMessage], savedChars: Int) {
        var saved = 0
        var out: [AgentMessage] = []
        out.reserveCapacity(messages.count)
        for message in messages {
            guard message.role == .user || message.role == .assistant,
                  let content = message.content, content.count > limit else {
                out.append(message)
                continue
            }
            let head = String(content.prefix(headChars))
            let tail = String(content.suffix(tailChars))
            let omitted = content.count - headChars - tailChars
            let stub = head
                + "\n[…message truncated: \(content.count) chars total, middle \(omitted) omitted…]\n"
                + tail
            saved += content.count - stub.count
            var trimmed = message
            trimmed.content = stub
            out.append(trimmed)
        }
        return (out, saved)
    }

    /// **全数组未配对 tool_calls 清洗**（P0-F）：工具循环中途被取消时，assistant
    /// 的部分 tool_calls 已落结果、其余没有——原样发给 OpenAI 兼容服务会被以
    /// "tool_calls must be followed by tool messages" 拒绝，**且之后每一轮都如此**
    /// （会话报废）。为每个无结果的 tool_call_id 补一条 `[interrupted]` 工具消息
    /// （紧跟其 assistant 之后，保持配对相邻），比剥掉调用更诚实——模型知道
    /// 哪些动作被打断。
    static func repairUnpairedToolCalls(_ messages: [AgentMessage]) -> [AgentMessage] {
        var out: [AgentMessage] = []
        var pendingIDs: [String] = []   // 尚未等到结果的 tool_call_id（按发出顺序）
        for message in messages {
            if message.role == .assistant, let calls = message.toolCalls, !calls.isEmpty {
                out.append(message)
                pendingIDs.append(contentsOf: calls.map(\.id))
                continue
            }
            if message.role == .tool, let toolCallID = message.toolCallId {
                if let idx = pendingIDs.firstIndex(of: toolCallID) {
                    pendingIDs.remove(at: idx)
                }
                out.append(message)
                continue
            }
            // 非工具消息出现在还有未配对调用时（用户中途插话等坏存储形态）：
            // 先补齐配对再放行，维持 "assistant(tool_calls)…tool(result)" 相邻。
            if !pendingIDs.isEmpty {
                for orphan in pendingIDs {
                    out.append(AgentMessage(role: .tool, content: "[interrupted]",
                                            toolCallId: orphan, toolName: nil))
                }
                pendingIDs = []
            }
            out.append(message)
        }
        // 数组末尾仍悬空（被取消的最新形态）：逐个补齐。
        for orphan in pendingIDs {
            out.append(AgentMessage(role: .tool, content: "[interrupted]",
                                    toolCallId: orphan, toolName: nil))
        }
        return out
    }

    // MARK: - 压缩收口三件（v0.8.71 批 A）：请求侧与持久化压缩共用

    /// **旧压缩备注承接**：从被裁轮次里取出历史压缩备注正文（去掉 marker 前缀）。
    /// 此前只有持久化压缩（compactNow）承接旧备注——请求侧再压缩时它们两头
    /// 进不去（机械 digest 只扫 user 起点、语义摘要输入跳过 system），早期
    /// 要点静默蒸发。两条路径共用本函数。
    static func carriedCompactionNotes(from dropped: [AgentMessage], marker: String) -> [String] {
        dropped
            .filter { $0.role == .system && ($0.content ?? "").contains(marker) }
            .compactMap { $0.content?.replacingOccurrences(of: marker, with: "") }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// **归档去重合并**：请求侧压缩不改内存 messages，同一批最老轮次会在超
    /// 预算期间的每个请求重复抵达——按消息 id 去重后才 append，归档不再被
    /// 同一内容反复堆高（否则 ArchiveGC 容量护栏丢"最老"轮次时，丢的恰是
    /// 真正最有价值的早期上下文）。
    /// - Returns: 合并后的新数组；incoming 全部已在 existing 里时返回 nil
    ///   （调用方据此跳过落盘）。
    static func mergingArchive(existing: [AgentMessage], incoming: [AgentMessage]) -> [AgentMessage]? {
        let ids = Set(existing.map(\.id))
        let fresh = incoming.filter { !ids.contains($0.id) }
        guard !fresh.isEmpty else { return nil }
        return existing + fresh
    }

    /// **被裁轮次指纹**（语义摘要缓存键）：超预算期间每个请求裁掉的是同一批
    /// 轮次（消息 id 稳定），指纹相同 → 摘要直接复用，不再每请求烧一次旁路
    /// 调用（12s 竞速 × 每次迭代）。内容长度一并入键（落盘消息不可变，纯
    /// 防御）；hint 并入键——保留指令变了摘要必须重做。
    static func droppedFingerprint(_ dropped: [AgentMessage], hint: String?) -> String {
        let ids = dropped.map { "\($0.id)|\($0.content?.count ?? 0)" }.joined(separator: ",")
        return ids + "#" + (hint ?? "")
    }

    /// **持久层 Tier-1 微压缩**（v0.8.71 批 B）：把保留窗（最近 2 个用户块）
    /// 之外的超长工具输出收起为"头 600 + 归档指引"占位——工具输出是上下文
    /// 最大膨胀源（单条可达 47KB），多数会话到这一层就够用，整块裁（连
    /// 用户目标一起进摘要）根本不会发生。与请求侧 8k stub（`summarizingOversizedToolResults`）
    /// 同阈值同头部长度；替换幂等（占位远小于阈值，不会二次命中）。
    /// - Returns: 收起后的数组 + 被收起的原文（调用方归档）+ 节省字符数。
    static func collapsingOldToolResults(
        _ messages: [AgentMessage],
        keepBlocksFrom: Int,
        threshold: Int = 8_000,
        headChars: Int = 600
    ) -> (messages: [AgentMessage], collapsed: [AgentMessage], savedChars: Int) {
        guard keepBlocksFrom > 0, keepBlocksFrom < messages.count else {
            return (messages, [], 0)
        }
        var out: [AgentMessage] = []
        out.reserveCapacity(messages.count)
        var collapsed: [AgentMessage] = []
        var saved = 0
        for (index, message) in messages.enumerated() {
            guard index < keepBlocksFrom, message.role == .tool,
                  let content = message.content, content.count > threshold else {
                out.append(message)
                continue
            }
            let stub = String(content.prefix(headChars))
                + "\n[…工具输出已收起：共 \(content.count) 字符，其余已归档——"
                + "需要全文用 recallConversation(query) 检索]"
            saved += content.count - stub.count
            var trimmed = message
            trimmed.content = stub
            out.append(trimmed)
            collapsed.append(message)
        }
        return (out, collapsed, saved)
    }

    /// **压缩保留工件**（v0.9.18 ②-1）：被裁轮次的工具结果/参数里可直接复用的
    /// 路径、URL、UUID、订单/任务编号——机械摘要只留"目标｜结论"，这些数据点
    /// 是模型最常回查却最容易丢的。只取高置信形态、URL 去 query，总量有硬上限。
    static func retainedArtifacts(from dropped: [AgentMessage]) -> [String] {
        var texts: [String] = []
        for message in dropped where message.role != .system {
            if let content = message.content, !content.isEmpty { texts.append(content) }
            for call in message.toolCalls ?? [] {
                texts.append(call.function.arguments)
            }
        }
        return CompactionRetentionCore.extract(from: texts)
    }

    /// 摘要用的保留段（没有工件时为空串）。
    static func retentionSection(from dropped: [AgentMessage]) -> String {
        let items = retainedArtifacts(from: dropped)
        guard !items.isEmpty else { return "" }
        return "【保留工件（压缩时从被裁轮次提取，URL 已去 query）】\n"
            + items.map { "- \($0)" }.joined(separator: "\n")
    }

    /// 语义摘要输入的**钉住段**（v0.8.71 批 C）：从被裁轮次确定性抽取路径
    /// 与 URL——它们是模型最常回查的数据点，却常落在摘要输入头尾截断的
    /// 中段。先全部抽出（体积小）钉进输入头部，再截断散文。去重、每条
    /// 截 200 字符、总量封顶。
    static func pinnedPathsAndURLs(in messages: [AgentMessage], limit: Int = 60) -> String {
        let pattern = "https?://[^\\s\"'<>）)】]{4,200}|(?:/[\\w.@+\\-]{2,}){2,}"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "" }
        var seen = Set<String>()
        var out: [String] = []
        for message in messages {
            guard let content = message.content else { continue }
            let ns = content as NSString
            for match in regex.matches(in: content, range: NSRange(location: 0, length: ns.length)) {
                let hit = ns.substring(with: match.range)
                // 路径误报滤除：纯标点/单段斜杠已被模式挡住；再挡明显的
                // 非路径（如分数 1/2 已被"段 ≥2 字符"挡住，这里挡尾部悬空点）
                let trimmed = hit.hasSuffix(".") ? String(hit.dropLast()) : hit
                guard trimmed.count >= 5, seen.insert(trimmed).inserted else { continue }
                out.append(trimmed)
                if out.count >= limit { break }
            }
            if out.count >= limit { break }
        }
        return out.joined(separator: "\n")
    }

    /// 被裁轮次的机械摘要：每轮一行"用户目标｜结论"。摘要有上限，更早的只留轮数 ——
    /// 目的是给模型"前文聊过什么"的坐标，不是复述内容。
    private static func digest(for dropped: [AgentMessage], limit: Int) -> String {
        let starts = dropped.indices.filter { dropped[$0].role == .user }
        var lines: [String] = []
        for (i, s) in starts.enumerated() {
            let end = i + 1 < starts.count ? starts[i + 1] : dropped.count
            let turn = dropped[s..<end]
            let goal = (dropped[s].content ?? "").replacingOccurrences(of: "\n", with: " ")
            var line = "用户：\(String(goal.prefix(80)))"
            let answer = turn.last(where: { $0.role == .assistant && !($0.content ?? "").isEmpty })?
                .content?.replacingOccurrences(of: "\n", with: " ") ?? ""
            if !answer.isEmpty {
                line += "｜结论：\(String(answer.prefix(80)))"
            } else {
                // 无正文回合（只跑了工具就被打断/被裁）：报工具调用摘要——
                // 让模型知道这一轮"做了什么"，而不是只剩一句目标。
                let calls = turn.compactMap { $0.toolCalls }.flatMap { $0 }
                if !calls.isEmpty {
                    let names = calls.prefix(4).map { $0.function.name }.joined(separator: "/")
                    line += "｜执行了 \(calls.count) 次工具调用（\(names)\(calls.count > 4 ? " 等" : "")），无文字结论"
                }
            }
            lines.append(line)
        }
        guard !lines.isEmpty else { return "" }
        var out = "以下 \(lines.count) 轮更早的对话已被上下文裁剪，仅保留要点：\n"
            + lines.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        // 自适应上限（批 C）：几十轮被裁时固定 1500 字符装不下全部要点——
        // 800 基础 + 每轮 150，封顶 4k；显式传入 limit 的调用方仍以它为准。
        let effective = limit > 0 ? limit : min(4_000, 800 + 150 * lines.count)
        if out.count > effective { out = String(out.prefix(effective)) + "\n（更早的轮次从略）" }
        // 归档可达性（2026-11-15 持久化压缩）：被裁内容没有消失——完整历史
        // 在会话与归档里，模型需要细节时按关键词检索，而不是凭摘要猜。
        out += "\n（需要细节时用 recallConversation(query) 按关键词检索本会话的完整历史与归档，不要凭要点猜测）"
        return out
    }
}
