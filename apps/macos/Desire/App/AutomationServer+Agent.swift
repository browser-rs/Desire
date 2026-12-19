import AppKit
import Foundation
import os
import WebKit

/// `AutomationServer` 的Agent/审批端点实现（v0.9.10 ⑧-1 按域拆分）。
/// 仅搬移原 `AutomationServer.swift` 的同名方法；行为、路由和响应不变。
extension AutomationServer {
    /// Resolves a pending approval: decision ∈ allow_once | allow_turn |
    /// always_allow | deny (+ recovered_allow | recovered_deny for a snapshot
    /// restored after a restart).
    /// Lets external test drivers exercise the dangerous-tool path end to
    /// end without a human click.
    static func resolvePendingApproval(_ decision: String, window: String? = nil,
                                               siteGrant: Bool = false, batch: Bool = false) throws -> [String: Any] {
        guard let session = resolveSession(window) else {
            return ["error": "no pending approval"]
        }
        if decision == "recovered_allow" || decision == "recovered_deny" {
            guard session.recoveredApproval != nil else { return ["error": "no recovered approval"] }
            session.resolveRecoveredApproval(allow: decision == "recovered_allow")
            return ["ok": true, "resolved": decision, "recovered": true]
        }
        guard session.pendingApproval != nil else {
            return ["error": "no pending approval"]
        }
        guard let pending = session.pendingApproval else {
            return ["error": "no pending approval"]
        }
        let outcome: ApprovalDecision
        switch decision {
        case "allow_once", "allow_turn": outcome = .allowOnce
        case "always_allow": outcome = .alwaysAllow
        case "deny": outcome = .deny
        default: return ["error": "decision must be allow_once | allow_turn | always_allow | deny"]
        }
        ApprovalPolicyStore.shared.recordHistory(
            toolName: pending.toolCall.function.name,
            decision: decision, source: "bridge", host: pending.siteHost,
            explanation: pending.explanation)
        // siteGrant 必须**传下去**：站点级「始终允许/拒绝」由 store 的
        // resolveApproval(siteGrant:) 落成规则——此前这里收了参数却没转发，
        // 桥的显式站点授权静默退化成普通放行（2026-10-17 修，gate_e2e D 轮照出）。
        session.resolveApproval(outcome, siteGrant: siteGrant,
                                batch: batch || decision == "allow_turn")
        return ["ok": true, "resolved": decision, "batch": batch || decision == "allow_turn",
                "host": pending.siteHost ?? ""]
    }

    /// 轨迹导出：一行一个回合的 JSONL（从会话派生，含每个工具的耗时）。
    @MainActor
    static func agentTrace(conversation: String?, limit: Int?) -> [String: Any] {
        // R2-7：内存 store 优先；内存里没有（如按 id 找已落盘但未加载的）才
        // 落盘新实例兜底。
        let liveStore = AppState.live?.conversationStore
        let store = liveStore ?? ConversationStore()
        var target: Conversation?
        if let conversation, let id = UUID(uuidString: conversation) {
            target = store.conversations.first { $0.id == id }
        } else if let id = AgentScheduler.shared.deliveryTarget?.conversationId {
            target = store.conversations.first { $0.id == id }
        }
        if target == nil, let conversation, let id = UUID(uuidString: conversation) {
            // 内存里没有 → 落盘兜底（可能已从会话列表删除但文件还在）。
            let diskStore = ConversationStore()
            target = diskStore.conversations.first { $0.id == id }
        }
        guard let target else {
            return ["error": "no such conversation (pass ?conversation=<uuid> from /conversations/search)"]
        }
        // 成本：单价来自设置里的模型单价表；**没填价就只有 token、没有金额**。
        let preference = AppState.live?.aiPreference
        let price: (String?) -> ModelPrice? = { model in preference?.usagePrice(for: model) }
        let turns = AgentTrace.turns(of: target, price: price)
        let scoped = limit.map { $0 > 0 ? Array(turns.suffix($0)) : turns } ?? turns
        let jsonl = scoped.compactMap { turn -> String? in
            guard let data = try? JSONSerialization.data(withJSONObject: turn, options: [.sortedKeys]) else { return nil }
            return String(data: data, encoding: .utf8)
        }.joined(separator: "\n")
        var payload: [String: Any] = ["conversation": target.id.uuidString, "title": target.title,
                                      "turns": scoped.count, "stats": AgentTrace.stats(of: turns),
                                      "jsonl": jsonl]
        // 每条消息各自的用量（面板状态行同一套算法），方便脚本按消息对账。
        let usage = AgentUsage.of(target.messages, price: price)
        if !usage.isEmpty {
            payload["usage"] = ["promptTokens": usage.promptTokens,
                                "completionTokens": usage.completionTokens,
                                "totalTokens": usage.totalTokens,
                                "cost": usage.usd as Any,
                                "costIncomplete": usage.hasUnpriced]
        }
        return payload
    }

    /// 给某条助手消息投票（👍/👎），用于自动化的评价采集。
    @MainActor
    static func setAgentFeedback(messageId: String, vote: String) -> [String: Any] {
        guard let session = AgentScheduler.shared.deliveryTarget else {
            return ["error": "no live agent session"]
        }
        guard let id = UUID(uuidString: messageId) else {
            return ["error": "messageId must be a UUID (see /agent/messages)"]
        }
        let normalized: String? = (vote == "up" || vote == "down") ? vote : nil
        // 先在活动会话里找（UI 走的就是这条）；找不到就落到**已存盘的会话**——
        // 否则对一个已关闭的会话投票会静默无效，而端点却报 ok。
        if session.setFeedback(normalized, for: id) {
            return ["ok": true, "messageId": messageId, "vote": normalized ?? "none", "scope": "live"]
        }
        let store = AppState.live?.conversationStore ?? ConversationStore()
        guard let conversation = store.conversations.first(where: { conv in
            conv.messages.contains { $0.id == id }
        }) else {
            return ["error": "no message with that id (live session or saved conversations)"]
        }
        var updated = conversation
        guard let index = updated.messages.firstIndex(where: { $0.id == id }) else {
            return ["error": "message vanished"]
        }
        updated.messages[index].feedback = normalized
        store.save(updated)
        return ["ok": true, "messageId": messageId, "vote": normalized ?? "none", "scope": "saved"]
    }

    /// 恢复：为会话末尾**未获回答的用户提问**直接开一轮（不重复入列）。
    @MainActor
    static func agentResume(window: String?) -> [String: Any] {
        guard let session = resolveSession(window) else { return ["error": "no live agent session"] }
        guard !session.isProcessing else { return ["error": "a turn is already running"] }
        let resumed = session.resumeLastPrompt()
        return resumed ? ["ok": true, "resumed": true]
                       : ["ok": false, "reason": "the trailing message is not an unanswered user prompt"]
    }

    /// Webhook HMAC 签名配置（v0.9.27 ④-1；v0.9.28 ④-1 时间戳/轮换宽限）：
    /// enable/disable/rotate/set/retire。完整密钥只在成功 enable/rotate/set 时回显一次；
    /// 列表/triggers 只给 hint。
    static func webhookSigningAction(_ body: [String: Any]) -> [String: Any] {
        guard let name = Self.string(body, "name"), !name.isEmpty,
              let task = AgentScheduler.shared.tasks.first(where: {
                  $0.name.lowercased() == name.lowercased()
              }) else {
            return ["ok": false, "error": "no such task"]
        }
        guard var trigger = task.trigger, trigger.kind == .webhook else {
            return ["ok": false, "error": "task has no webhook trigger"]
        }
        let action = (Self.string(body, "action") ?? "").lowercased()
        if let flag = body["requireTimestamp"] as? Bool {
            trigger.requireTimestamp = flag ? true : nil
        }
        func payload(_ secret: String, includePrevious: Bool = true) -> [String: Any] {
            var row: [String: Any] = [
                "ok": true, "name": task.name, "signingRequired": true,
                "requireTimestamp": trigger.requireTimestamp == true,
                "signingSecret": secret,
                "signingSecretHint": WebhookSignatureCore.secretHint(secret),
            ]
            if includePrevious, let previous = trigger.previousSigningSecret,
               !previous.isEmpty {
                row["previousSecretHint"] = WebhookSignatureCore.secretHint(previous)
                if let expires = trigger.previousSecretExpiresAt {
                    row["previousSecretExpiresAt"] = expires.timeIntervalSince1970
                }
            }
            return row
        }
        switch action {
        case "enable":
            if let existing = trigger.signingSecret,
               let normalized = WebhookSignatureCore.normalizedSecret(existing) {
                trigger.signingSecret = normalized
                AgentScheduler.shared.setTrigger(trigger, for: task.id)
                return payload(normalized)
            }
            let secret = WebhookSignatureCore.newSecret()
            trigger.signingSecret = secret
            AgentScheduler.shared.setTrigger(trigger, for: task.id)
            return payload(secret)
        case "disable":
            trigger.signingSecret = nil
            trigger.requireTimestamp = nil
            trigger.previousSigningSecret = nil
            trigger.previousSecretExpiresAt = nil
            AgentScheduler.shared.setTrigger(trigger, for: task.id)
            return ["ok": true, "name": task.name, "signingRequired": false,
                    "requireTimestamp": false]
        case "rotate":
            let rawGrace = (body["graceHours"] as? Int)
                ?? (body["graceHours"] as? NSNumber)?.intValue ?? 24
            let graceHours = min(168, max(0, rawGrace))
            if graceHours > 0,
               let old = trigger.signingSecret,
               let normalizedOld = WebhookSignatureCore.normalizedSecret(old) {
                trigger.previousSigningSecret = normalizedOld
                trigger.previousSecretExpiresAt = Date().addingTimeInterval(Double(graceHours) * 3600)
            } else {
                trigger.previousSigningSecret = nil
                trigger.previousSecretExpiresAt = nil
            }
            let secret = WebhookSignatureCore.newSecret()
            trigger.signingSecret = secret
            AgentScheduler.shared.setTrigger(trigger, for: task.id)
            var row = payload(secret)
            row["graceHours"] = graceHours
            return row
        case "retire":
            trigger.previousSigningSecret = nil
            trigger.previousSecretExpiresAt = nil
            AgentScheduler.shared.setTrigger(trigger, for: task.id)
            return ["ok": true, "name": task.name, "previousSecretCleared": true]
        case "set":
            guard let raw = Self.string(body, "secret"),
                  let normalized = WebhookSignatureCore.normalizedSecret(raw) else {
                return ["ok": false, "error": "invalid secret (32-128 hex chars)"]
            }
            trigger.signingSecret = normalized
            AgentScheduler.shared.setTrigger(trigger, for: task.id)
            return payload(normalized)
        default:
            return ["ok": false, "error": "action must be enable|disable|rotate|set|retire"]
        }
    }

    // MARK: - 会话归档浏览/恢复（v0.9.27 ②-1）

    static func agentArchiveList(window: String? = nil, query: String? = nil) -> [String: Any] {
        guard let session = resolveSession(window) else {
            return ["ok": false, "error": "no live agent session"]
        }
        guard let conversationID = session.conversationId else {
            return ["ok": false, "error": ArchiveRestoreError.noConversation.errorDescription ?? "no active conversation"]
        }
        let archived = session.archivedMessages() ?? []
        let filtered = AgentArchiveCore.filter(archived, query: query ?? "")
        let stats = AgentArchiveCore.stats(archived)
        let slice = Array(filtered.suffix(AgentArchiveCore.maxBridgeMessages))
        let rows: [[String: Any]] = slice.map { message in
            let rawText = AgentArchiveCore.messageText(message)
            let collapsedCount = rawText.split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ").count
            var row: [String: Any] = [
                "id": message.id.uuidString,
                "role": message.role.rawValue,
                "createdAt": message.createdAt.timeIntervalSince1970,
                "preview": AgentArchiveCore.preview(rawText, maxChars: AgentArchiveCore.maxPreview),
                "previewTruncated": collapsedCount > AgentArchiveCore.maxPreview,
                "chars": rawText.count,
            ]
            if let toolName = message.toolName { row["toolName"] = toolName }
            if let reasoning = message.reasoning, !reasoning.isEmpty {
                row["reasoningPreview"] = AgentArchiveCore.preview(reasoning,
                                                                   maxChars: AgentArchiveCore.maxPreview)
            }
            if let calls = message.toolCalls {
                row["toolCalls"] = calls.map(\.function.name)
            }
            return row
        }
        var statsDict: [String: Any] = [
            "total": stats.total, "user": stats.user,
            "assistant": stats.assistant, "tool": stats.tool,
            "totalBytes": (try? JSONEncoder().encode(archived))?.count ?? 0,
        ]
        if let oldest = stats.oldest { statsDict["oldest"] = oldest.timeIntervalSince1970 }
        if let newest = stats.newest { statsDict["newest"] = newest.timeIntervalSince1970 }
        var previewValue: Any = NSNull()
        if case .success(let plan) = session.restorePreview() {
            previewValue = plan.bridgeJSON
        }
        return [
            "ok": true,
            "conversationId": conversationID.uuidString,
            "title": session.conversationTitle ?? "",
            "count": archived.count,
            "matched": filtered.count,
            "truncated": filtered.count > AgentArchiveCore.maxBridgeMessages,
            "stats": statsDict,
            "preview": previewValue,
            "messages": rows,
        ]
    }

    /// 会话上下文/压缩/归档/费用实时状态（v0.9.34 A-03/A-04）：只读、无正文。
    static func agentContext(window: String? = nil) -> [String: Any] {
        guard let session = resolveSession(window) else {
            return ["ok": false, "code": "no-session", "error": "no live agent session"]
        }
        guard let conversationID = session.conversationId else {
            return ["ok": false, "code": "no-conversation",
                    "error": ArchiveRestoreError.noConversation.errorDescription ?? "no active conversation"]
        }
        let stats = session.archiveStats()
        let summary = session.conversationCostSummary
        return [
            "ok": true,
            "conversationId": conversationID.uuidString,
            "contextFraction": session.contextFraction,
            "contextCompacted": session.contextCompacted,
            "contextOverStuck": session.contextOverStuck,
            "lastRetentionCount": session.lastRetentionCount,
            "effectiveContextBudget": session.effectiveContextBudget,
            "resolvedWindowTokens": session.resolvedWindowTokens.map { $0 as Any } ?? NSNull(),
            "lastCompaction": session.lastCompaction?.bridgeJSON ?? NSNull(),
            "archive": stats.bridgeJSON,
            "cost": summary.bridgeJSON,
            "compactedUsageEntries": session.compactedUsage?.entries.count ?? 0,
        ]
    }

    static func agentArchiveRestore(window: String? = nil, ids: [UUID]? = nil,
                                    allowOverBudget: Bool = false,
                                    mode: CompactionContinuityCore.RestoreMode = .fit) -> [String: Any] {
        guard let session = resolveSession(window) else {
            return ["ok": false, "error": "no live agent session"]
        }
        guard let conversationID = session.conversationId else {
            return ["ok": false, "code": "no-conversation",
                    "error": ArchiveRestoreError.noConversation.errorDescription ?? "no active conversation"]
        }
        switch session.applyArchiveRestore(ids: ids, allowOverBudget: allowOverBudget, mode: mode) {
        case .success(let outcome):
            let archiveKey = AgentArchiveCore.archiveKey(for: conversationID)
            let backupPath = AgentArchiveCore.backupKey(for: archiveKey)
                .map { DiskStore.directory.appendingPathComponent($0).path } ?? ""
            let archivePath = DiskStore.directory.appendingPathComponent("\(archiveKey).json").path
            return [
                "ok": true,
                "conversationId": conversationID.uuidString,
                "restoredCount": outcome.restoredCount,
                "remaining": outcome.remainingCount,
                "omittedForBudget": outcome.omittedForBudget,
                "fitsBudget": outcome.fitsBudget,
                "removedSummaryNote": outcome.removedSummaryNote,
                "occupancyAfter": outcome.occupancyAfter,
                "selectedIDs": outcome.selectedIDs.map(\.uuidString),
                "backupPath": backupPath,
                "archiveRemoved": !FileManager.default.fileExists(atPath: archivePath),
                "messages": session.messages.count,
                "archiveCount": session.archiveCount,
            ]
        case .failure(let error):
            return ["ok": false, "code": error.code,
                    "error": error.errorDescription ?? "restore failed"]
        }
    }

    static func agentArchiveClear(window: String? = nil) -> [String: Any] {
        guard let session = resolveSession(window) else {
            return ["ok": false, "error": "no live agent session"]
        }
        guard let conversationID = session.conversationId else {
            return ["ok": false, "error": ArchiveRestoreError.noConversation.errorDescription ?? "no active conversation"]
        }
        switch session.clearArchivedMessages() {
        case .success(let count):
            let archiveKey = AgentArchiveCore.archiveKey(for: conversationID)
            let backupPath = AgentArchiveCore.backupKey(for: archiveKey)
                .map { DiskStore.directory.appendingPathComponent($0).path } ?? ""
            let archivePath = DiskStore.directory.appendingPathComponent("\(archiveKey).json").path
            return [
                "ok": true,
                "conversationId": conversationID.uuidString,
                "clearedCount": count,
                "backupPath": backupPath,
                "archiveRemoved": !FileManager.default.fileExists(atPath: archivePath),
                "archiveCount": session.archiveCount,
            ]
        case .failure(let error):
            return ["ok": false, "code": error.code,
                    "error": error.errorDescription ?? "clear failed"]
        }
    }

    static func agentMessages(window: String? = nil) throws -> [String: Any] {
        guard let session = resolveSession(window) else {
            return ["error": "no live agent session"]
        }
        let messages = session.messages.suffix(12).map { message -> [String: Any] in
            var item: [String: Any] = ["id": message.id.uuidString, "role": message.role.rawValue]
            if let quote = message.quoted {
                item["quoted"] = ["messageId": quote.messageID.uuidString,
                                  "role": quote.role,
                                  "excerpt": quote.excerpt]
            }
            if let content = message.content { item["content"] = String(content.prefix(2000)) }
            // 文件附件（v0.9.19 ②-1）：只暴露元数据，正文不回显。
            if let files = message.attachments, !files.isEmpty {
                item["attachments"] = files.map { file -> [String: Any] in
                    ["name": file.name, "kind": file.kind.rawValue,
                     "chars": file.text.count, "truncated": file.truncated]
                }
            }
            if let toolName = message.toolName { item["toolName"] = toolName }
            if let reasoning = message.reasoning { item["reasoning"] = String(reasoning.prefix(600)) }
            if let critique = message.critique { item["critique"] = String(critique.prefix(600)) }
            if let note = message.verificationNote { item["verificationNote"] = String(note.prefix(600)) }
            if let feedback = message.feedback { item["feedback"] = feedback }
            if let calls = message.toolCalls { item["toolCalls"] = calls.map(\.function.name) }
            // 成本/路由审计（v0.7.26）：模型、路由原因、token 用量都在消息上，
            // 桥透传它们，成本与路由的 E2E 才能只读断言。
            if let model = message.model { item["model"] = model }
            if let route = message.routeReason { item["routeReason"] = route }
            if let prompt = message.promptTokens { item["promptTokens"] = prompt }
            if let completion = message.completionTokens { item["completionTokens"] = completion }
            if let cached = message.cachedPromptTokens { item["cachedPromptTokens"] = cached }
            // 旁路逐笔（v0.8.91 件 8）：kind/模型/token——旁路记账的 E2E（E68）按此只读断言。
            if let bypass = message.bypassUsage, !bypass.isEmpty {
                item["bypassUsage"] = bypass.map { record -> [String: Any] in
                    var row: [String: Any] = ["kind": record.kind, "promptTokens": record.promptTokens,
                                              "completionTokens": record.completionTokens]
                    if let model = record.model { row["model"] = model }
                    return row
                }
            }
            if let prefix = message.promptPrefixHash { item["promptPrefixHash"] = prefix }
            if let reason = message.promptPrefixChanged { item["promptPrefixChanged"] = reason }
            if let revised = message.wasRevised { item["wasRevised"] = revised }
            if let original = message.originalAnswer { item["originalAnswerLength"] = original.count }
            if let provenance = message.provenance { item["provenance"] = provenance }
            return item
        }
        return [
            "messages": Array(messages),
            "busy": session.isProcessing,
            "accessLevel": session.accessLevel.rawValue,
            "hasInterruptedTurn": session.hasInterruptedTurn,
            "retentionCount": session.lastRetentionCount,
            "directive": session.activeDirective ?? "",
            "injectionTainted": session.injectionTainted,
            "injectionWarning": session.injectionWarning ?? "",
            "cost": session.conversationCostSummary.bridgeJSON,
            "costBudgetUnenforced": session.costBudgetUnknownForCurrentModel,
            // 输入历史（按对话保存，面板 ↑/↓ 翻阅的那份）
            "inputHistory": Array(session.inputHistory.suffix(20)),
        ]
    }

    /// 回复多候选（v0.9.23 ②-1）：某一轮用户提问的候选答案清单。
    /// 缺省取会话里最后一条用户消息；当前正文若还没落成候选，会作为合成项列在末尾。
    @MainActor
    static func agentVariants(userMessage: String?, window: String?,
                              includeContent: Bool = true) -> [String: Any] {
        guard let session = resolveSession(window) else {
            return ["error": "no live agent session"]
        }
        let userID = userMessage.flatMap { UUID(uuidString: $0) }
            ?? session.messages.last(where: { $0.role == .user })?.id
        guard let userID else { return ["error": "the conversation has no user message"] }
        let list = session.variantList(forUserMessage: userID)
        let position = session.variantPosition(forUserMessage: userID)
        let iso = ISO8601DateFormatter()
        let rows: [[String: Any]] = list.enumerated().map { index, variant in
            var row: [String: Any] = [
                "id": variant.id.uuidString,
                "index": index + 1,
                "active": index + 1 == (position?.index ?? 0),
                "chars": variant.content.count,
                "createdAt": iso.string(from: variant.createdAt),
            ]
            if includeContent { row["content"] = variant.content }
            if let model = variant.model { row["model"] = model }
            if let prompt = variant.promptTokens { row["promptTokens"] = prompt }
            if let completion = variant.completionTokens { row["completionTokens"] = completion }
            return row
        }
        return ["userMessage": userID.uuidString, "count": list.count,
                "active": position?.index ?? 0, "variants": rows,
                "busy": session.isProcessing]
    }

    /// 明确选一版（对比 sheet 与桥共用）：`variantID` 优先，否则按 1 起 `index`。
    @MainActor
    static func agentSelectVariant(_ body: [String: Any]) -> [String: Any] {
        guard let session = resolveSession(Self.string(body, "window")) else {
            return ["error": "no live agent session"]
        }
        guard !session.isProcessing else { return ["error": "a turn is already running"] }
        let userID = Self.string(body, "userMessage").flatMap { UUID(uuidString: $0) }
            ?? session.messages.last(where: { $0.role == .user })?.id
        guard let userID else { return ["error": "the conversation has no user message"] }
        let stored = session.variants(forUserMessage: userID)
        let list = session.variantList(forUserMessage: userID)
        guard list.count > 1 else {
            return ["error": "only one answer (regenerate first; see POST /agent/regenerate)"]
        }
        var target: AnswerVariant?
        if let raw = Self.string(body, "variantID"), let uuid = UUID(uuidString: raw) {
            target = list.first { $0.id == uuid }
        } else if let index = body["index"] as? Int, index >= 1,
                  list.indices.contains(index - 1) {
            target = list[index - 1]
        }
        guard let target else {
            return ["error": "variantID or index (1-based) required (see GET /agent/variants)"]
        }
        if stored.contains(where: { $0.id == target.id }) {
            session.selectAnswerVariant(forUserMessage: userID, variantID: target.id)
        } else {
            // 目标是"当前正文"合成项：捕获即成规则项，正文无需改动。
            _ = session.captureAnswerVariant(forUserMessage: userID)
        }
        let position = session.variantPosition(forUserMessage: userID)
        return ["ok": true, "userMessage": userID.uuidString,
                "variantID": target.id.uuidString,
                "active": position?.index ?? 0, "count": position?.count ?? list.count]
    }

    /// 重新生成最后一轮答案（旧答案先落成一版，不丢）。
    @MainActor
    static func agentRegenerate(window: String?) -> [String: Any] {
        guard let session = resolveSession(window) else {
            return ["error": "no live agent session"]
        }
        guard !session.isProcessing else { return ["error": "a turn is already running"] }
        let userID = session.messages.last(where: { $0.role == .user })?.id
        guard userID != nil, session.messages.last?.role == .assistant else {
            return ["error": "the last turn has no answer to regenerate"]
        }
        session.regenerate()
        return ["ok": true, "busy": session.isProcessing,
                "count": userID.map { session.variantList(forUserMessage: $0).count } ?? 0]
    }

    /// 会话 JSON 导出（v0.9.23 ②-2）：`id` 缺省 = 实时会话；正文以字符串给，
    /// 客户端原样存盘再 POST 回来就是同一个文件。
    @MainActor
    static func agentConversationJSON(id: String?) -> [String: Any] {
        let store = AppState.live?.conversationStore ?? ConversationStore()
        let title: String
        let model: String?
        let profileID: UUID?
        let messages: [AgentMessage]
        let archivedMessages: [AgentMessage]
        let compactedUsage: UsageLedger?
        let variants: [String: [AnswerVariant]]?
        if let id, let uuid = UUID(uuidString: id) {
            guard let conv = store.conversation(for: uuid) else {
                return ["error": "no such conversation"]
            }
            title = conv.title
            messages = conv.messages
            archivedMessages = store.archivedMessages(for: uuid)
            compactedUsage = conv.compactedUsage
            model = conv.messages.last(where: { $0.role == .assistant })?.model
            profileID = conv.profileID
            variants = conv.answerVariants
        } else if let live = resolveSession(nil) {
            title = live.conversationTitle ?? String(localized: "Untitled")
            messages = live.messages
            archivedMessages = live.archivedMessages() ?? []
            compactedUsage = live.compactedUsage
            model = live.messages.last(where: { $0.role == .assistant })?.model
            profileID = live.profileID
            variants = live.answerVariants
        } else {
            return ["error": "no live agent session"]
        }
        do {
            let data = try AgentConversationCodec.export(
                title: title, model: model, profileID: profileID,
                messages: messages, archivedMessages: archivedMessages,
                compactedUsage: compactedUsage, answerVariants: variants)
            return ["ok": true, "title": title, "bytes": data.count,
                    "conversation": id ?? "",
                    "json": String(data: data, encoding: .utf8) ?? ""]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    /// 会话 JSON 导入（v0.9.23 ②-2）：新会话，id 全部重映射，并切过去。
    @MainActor
    static func importAgentConversationJSON(_ body: [String: Any]) -> [String: Any] {
        guard let session = resolveSession(nil) else {
            return ["error": "no live agent session"]
        }
        guard !session.isProcessing else {
            return ["error": "a turn is running; stop it before importing"]
        }
        guard let raw = Self.string(body, "json"), let data = raw.data(using: .utf8) else {
            return ["error": "missing json (export it with GET /agent/conversations/json)"]
        }
        do {
            let id = try session.importConversationJSON(data)
            return ["ok": true, "id": id.uuidString, "conversation": id.uuidString,
                    "title": session.conversationTitle ?? ""]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    /// Resolves the target session: explicit `window` UUID wins, else the
    /// newest registered session (scheduler delivery target).
    static func resolveSession(_ window: String?) -> AgentSessionStore? {
        if let window, let id = UUID(uuidString: window) {
            return AgentScheduler.shared.session(withID: id)
        }
        return AgentScheduler.shared.deliveryTarget
    }

    /// 会话接力（v0.7.25）：源（当前投递会话）先落盘 → 目标 loadConversation →
    /// 投递目标切到目标 → 源 clear() 回空会话（不持有旧对话，避免退出时旧副本
    /// 覆盖目标的新内容）。
    static func agentActions(limit: Int) -> [String: Any] {
        let records = AgentActionStore.shared.records.prefix(max(1, min(limit, 200)))
        let rows: [[String: Any]] = records.map { record in
            var row: [String: Any] = [
                "id": record.id.uuidString,
                "tool": record.tool,
                "kind": record.kind.rawValue,
                "summary": record.summary,
                "undoable": record.undoable,
                "canUndo": record.canUndo,
                "undone": record.isUndone,
                "createdAt": record.createdAt.timeIntervalSince1970,
            ]
            if let host = record.host { row["host"] = host }
            if let path = record.path { row["path"] = path }
            if let undoneAt = record.undoneAt { row["undoneAt"] = undoneAt.timeIntervalSince1970 }
            return row
        }
        return ["actions": rows]
    }

    static func undoAgentAction(id: String) async -> [String: Any] {
        guard let uuid = UUID(uuidString: id) else { return ["error": "invalid id"] }
        do {
            let message: String
            if AgentActionStore.shared.records.first(where: { $0.id == uuid })?.kind == .pageEdit {
                message = try await AgentActionStore.shared.undoPage(uuid)
            } else {
                message = try AgentActionStore.shared.undo(uuid)
            }
            return ["ok": true, "message": message]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    /// 写入回滚：改动组清单（可还原的才列）。
    static func writeUndoGroups() -> [String: Any] {
        let recorder = AgentWriteUndoRecorder.shared
        let groups = recorder.groups.filter(\.isRevertible).map { g -> [String: Any] in
            ["id": g.id.uuidString,
             "conversation": g.conversationID?.uuidString ?? "",
             "startedAt": ISO8601DateFormatter().string(from: g.startedAt),
             "changes": g.changes.count,
             "targets": Array(Set(g.changes.map(\.target.rawValue)))]
        }
        return ["groups": groups]
    }

    static func revertWriteUndo(id: String) -> [String: Any] {
        guard let uuid = UUID(uuidString: id),
              AgentWriteUndoRecorder.shared.groups.contains(where: { $0.id == uuid }) else {
            return ["error": "no such undo group"]
        }
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let reverted = AgentWriteUndoRecorder.shared.revert(
            groupID: uuid,
            bookmarks: app.bookmarkStore,
            readingList: app.readingListStore) ?? 0
        return ["ok": true, "reverted": reverted]
    }

    static func agentHandoff(window: String?) -> [String: Any] {
        guard let window, let targetID = UUID(uuidString: window),
              let target = AgentScheduler.shared.session(withID: targetID) else {
            return ["error": "handoff needs window=<live session id> (see GET /agent/windows)"]
        }
        guard let source = AgentScheduler.shared.deliveryTarget, source !== target else {
            return ["error": "source session is missing or already the target"]
        }
        guard let conversation = source.conversationId else {
            return ["error": "source session has no conversation to hand off"]
        }
        guard source.handOffConversation(to: target) else {
            return ["error": "handoff unavailable — both windows must be idle (no running turn)"]
        }
        return ["ok": true, "conversation": conversation.uuidString,
                "target": targetID.uuidString]
    }

    static func agentWindows() throws -> [String: Any] {
        let windows = AgentScheduler.shared.liveSessions().map { entry -> [String: Any] in
            guard let session = entry.store else { return ["id": entry.id.uuidString] }
            return [
                "id": entry.id.uuidString,
                "label": entry.windowTitle ?? entry.displayLabel,
                "busy": session.isProcessing,
                "pendingApproval": session.pendingApproval != nil,
                "messages": session.messages.count,
                "isNewest": AgentScheduler.shared.deliveryTarget === session,
                // 宿主窗口是否真实可见（关掉的窗口会滞留为不可见窗口，会话
                // 条目一时半会不消失——窗口活性要以这个为准）。**扫全部标签**：
                // 挂起标签没有挂到窗口上的 webview，只看 selectedTab 会误报
                // 不可见（实测把刚开出来的新窗口判成"没开"）。
                "windowVisible": session.boundTabManager?.tabs.contains { tab in
                    tab.browser.webView.window?.isVisible == true
                } ?? false,
                // 双窗口互不串台的断言面：每窗会话当前装载的对话
                "conversationId": session.conversationId?.uuidString ?? "",
                "conversationTitle": session.conversationTitle ?? "",
                "model": session.modelProfileName ?? "",
                "mode": session.effectiveMode.rawValue,
                "hasInterruptedTurn": session.hasInterruptedTurn,
            "retentionCount": session.lastRetentionCount,
            ]
        }
        return ["windows": windows]
    }

    /// 已保存的元素屏蔽规则（按 host 过滤可选）。
    static func adRules(host: String?) -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let host = host?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rules = app.elementBlockStore.rules.filter { rule in
            guard let host, !host.isEmpty else { return true }
            return rule.urlPattern == host
        }
        return [
            "total": app.elementBlockStore.rules.count,
            "rules": rules.map { ["id": $0.id.uuidString, "urlPattern": $0.urlPattern, "cssSelector": $0.cssSelector] },
        ]
    }

    /// 撤掉某 host 的元素屏蔽规则（不传 host = 清空全部）。
    static func adRulesClear(host: String?) -> [String: Any] {
        guard let app = AppState.live else { return ["error": "app state not ready"] }
        let host = host?.trimmingCharacters(in: .whitespacesAndNewlines)
        let doomed = app.elementBlockStore.rules.filter { rule in
            guard let host, !host.isEmpty else { return true }
            return rule.urlPattern == host
        }
        for rule in doomed { app.elementBlockStore.remove(id: rule.id) }
        return ["ok": true, "removed": doomed.count, "total": app.elementBlockStore.rules.count]
    }

    // MARK: - 运营工作台（0.7.15；与 Agent 工具、slash /promote 同源）

    static func promotionState() -> [String: Any] {
        let store = PromotionStore.shared
        let progress = PromotionSummary.progress(goals: store.goals, posts: store.posts)
        return [
            "goals": store.goals.map { goalJSON($0) },
            "posts": store.posts.map { postJSON($0) },
            "accounts": store.accounts.map { promotionAccountJSON($0) },
            "lessons": store.lessons.map { promotionLessonJSON($0) },
            "interactions": store.interactions.map { promotionInteractionJSON($0) },
            "pendingInteractions": store.pendingInteractionCount,
            "progress": progress.map { p -> [String: Any] in
                [
                    "goalID": p.goalID.uuidString, "title": p.title,
                    "domain": p.domain.rawValue,
                    "published": p.publishedCount, "drafts": p.draftCount,
                    "target": p.target ?? 0, "isComplete": p.isComplete,
                    "isOverdue": p.isOverdue,
                ]
            },
            "digest": store.digest(),
        ]
    }

    static func imageMemoryEstimate(_ body: [String: Any]) -> [String: Any] {
        guard let width = (body["width"] as? NSNumber)?.intValue,
              let height = (body["height"] as? NSNumber)?.intValue else {
            return ["ok": false, "code": "invalid-dimensions",
                    "error": "Error: invalid-dimensions"]
        }
        var bits: Int?
        if let raw = body["bitsPerComponent"] {
            if let number = raw as? NSNumber { bits = number.intValue }
            else if let text = raw as? String, let value = Int(text) { bits = value }
            else {
                return ["ok": false, "code": "bits-unknown", "error": "Error: bits-unknown"]
            }
        }
        let layers = max(1, (body["layers"] as? NSNumber)?.intValue ?? 1)
        let masks = max(0, (body["masks"] as? NSNumber)?.intValue ?? 0)
        let hasSelection = (body["hasSelection"] as? Bool) ?? false
        let historySteps = (body["historySteps"] as? NSNumber)?.intValue
        let exportBuffer = (body["exportBuffer"] as? Bool) ?? true
        switch LargeImagePolicy.budget(
            width: width, height: height, layers: layers,
            bitsPerComponent: bits, masks: masks, hasSelection: hasSelection,
            historySteps: historySteps, exportBuffer: exportBuffer) {
        case .failure(let error):
            return ["ok": false, "code": error.code, "error": "Error: \(error.code)",
                    "message": error.message]
        case .success(let budget):
            return ["ok": true, "budget": budget.bridgeJSON,
                    "thresholds": ["confirmPixels": LargeImagePolicy.confirmPixels,
                                   "rejectPixels": LargeImagePolicy.rejectPixels]]
        }
    }

    static func promotionCompetitorSourceAction(_ body: [String: Any]) -> [String: Any] {
        let store = PromotionStore.shared
        let action = (Self.string(body, "action") ?? "add").lowercased()
        switch action {
        case "add":
            guard let name = Self.string(body, "name"), !name.isEmpty,
                  let url = Self.string(body, "url"), !url.isEmpty else {
                return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
            }
            guard let source = store.addCompetitorSource(name: name, url: url,
                                                          note: Self.string(body, "note") ?? "") else {
                return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
            }
            return ["ok": true, "id": source.id.uuidString, "url": source.url]
        case "remove":
            guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) else {
                return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
            }
            store.removeCompetitorSource(id)
            return ["ok": true]
        case "toggle":
            guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw),
                  let enabled = body["enabled"] as? Bool else {
                return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
            }
            _ = store.updateCompetitorSource(id, enabled: enabled)
            return ["ok": true, "enabled": enabled]
        default:
            return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
        }
    }

    static func promotionCompetitorCheck(_ body: [String: Any]) async -> [String: Any] {
        guard let raw = Self.string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        guard let source = PromotionStore.shared.competitorSource(id: id) else {
            return ["ok": false, "code": "source-not-found", "error": "Error: source-not-found"]
        }
        var accountID: UUID?
        if let rawAccount = Self.string(body, "accountID"), !rawAccount.isEmpty {
            guard let parsed = UUID(uuidString: rawAccount) else {
                return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
            }
            accountID = parsed
        }
        guard let result = await PromotionCompetitorChecker.check(
            source: source, accountID: accountID) else {
            return ["ok": false, "code": "check-failed", "error": "Error: check-failed"]
        }
        return ["ok": true, "id": id.uuidString, "changed": result.changed,
                "summary": result.summary, "lines": result.lines,
                "usedView": result.usedView,
                "historyCount": PromotionStore.shared.history(for: id).count]
    }

    static func promotionCompetitorHistory(_ query: [String: String]) -> [String: Any] {
        guard let raw = query["sourceID"], let id = UUID(uuidString: raw) else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        guard let source = PromotionStore.shared.competitorSource(id: id) else {
            return ["ok": false, "code": "source-not-found", "error": "Error: source-not-found"]
        }
        let entries = PromotionStore.shared.history(for: id)
        return ["ok": true, "sourceID": id.uuidString, "name": source.name,
                "count": entries.count, "entries": entries.map(\.bridgeJSON)]
    }

    static func promotionLoopState() -> [String: Any] {
        OperationsLoop.shared.bridgeState()
    }

    static func promotionLoopRun(_ body: [String: Any]) async -> [String: Any] {
        let force = (body["force"] as? Bool) ?? false
        let trigger = Self.string(body, "trigger") ?? "manual"
        guard let record = await OperationsLoop.shared.runNow(trigger: trigger, force: force) else {
            return ["ok": false, "code": "loop-busy", "error": "Error: loop-busy"]
        }
        var out = OperationsLoop.shared.bridgeState()
        out["ok"] = true
        out["run"] = record.bridgeJSON
        return out
    }

    /// 只读就绪预检（v0.9.35 P-06）：按 postID 或内联字段生成确定性报告；零写入/零网络。
    static func promotionReadiness(_ body: [String: Any]) -> [String: Any] {
        let store = PromotionStore.shared
        var post: PromotionPost?
        var title = ""
        var bodyText = ""
        var platform = ""
        var url: String?
        var evidenceRefs: [String] = []
        if let rawID = string(body, "postID") ?? string(body, "id"), !rawID.isEmpty {
            guard let id = UUID(uuidString: rawID) else {
                return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
            }
            guard let found = store.post(id: id) else {
                return ["ok": false, "error": "Error: post-not-found", "code": "post-not-found"]
            }
            post = found
            title = found.title
            bodyText = found.body
            platform = found.platform
            url = found.url
            evidenceRefs = found.evidenceRefs ?? []
        } else {
            title = (body["title"] as? String) ?? ""
            bodyText = (body["body"] as? String) ?? ""
            platform = string(body, "platform") ?? ""
            url = string(body, "url")
            if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
            }
            if let refs = body["evidenceRefs"] as? [String] {
                evidenceRefs = refs
            } else if let raw = string(body, "evidenceRefs") {
                evidenceRefs = raw.split(whereSeparator: { $0 == "\n" || $0 == "," }).map(String.init)
            }
        }
        var campaignID: UUID?
        if let raw = string(body, "campaignID"), !raw.isEmpty {
            guard let value = UUID(uuidString: raw) else {
                return ["ok": false, "error": "Error: invalid-input", "code": "invalid-input"]
            }
            campaignID = value
        }
        let channelSlug = string(body, "channelSlug")
        let checkAssets = (body["checkAssets"] as? Bool) ?? (campaignID != nil)
        let report: PromotionContentReadinessCore.Report
        if let post {
            report = PromotionReadinessService.report(
                for: post, channelSlug: channelSlug, campaignID: campaignID,
                checkAssets: checkAssets, overrideEvidenceRefs: evidenceRefs)
        } else {
            report = PromotionReadinessService.reportInline(
                title: title, body: bodyText, platform: platform, url: url,
                channelSlug: channelSlug, campaignID: campaignID,
                checkAssets: checkAssets, evidenceRefs: evidenceRefs)
        }
        var out = report.bridgeJSON
        if let post { out["postID"] = post.id.uuidString }
        if let channelSlug, !channelSlug.isEmpty { out["channelSlug"] = channelSlug }
        out["checkAssets"] = checkAssets
        if let campaignID { out["campaignID"] = campaignID.uuidString }
        return out
    }

    // MARK: - 运营战役（v0.8.2）

    static func promotionCampaigns() -> [String: Any] {
        let store = PromotionStore.shared
        return ["campaigns": store.campaigns.map { campaignJSON($0) }]
    }

    static func campaignJSON(_ campaign: PromotionCampaign) -> [String: Any] {
        let linked = PromotionStore.shared.posts(inCampaign: campaign.id)
        let drafts = linked.filter { $0.status == .draft }
        var out: [String: Any] = [
            "id": campaign.id.uuidString,
            "title": campaign.title,
            "objective": campaign.objective,
            "version": campaign.version ?? "",
            "productURL": campaign.productURL,
            "platforms": campaign.platforms,
            "status": campaign.status.rawValue,
            "assets": campaign.assets,
            "brief": campaign.brief,
            "totalPosts": linked.count,
            "drafts": drafts.count,
            "published": linked.filter { $0.status == .published }.count,
            "createdAt": campaign.createdAt.timeIntervalSince1970,
            "updatedAt": campaign.updatedAt.timeIntervalSince1970,
        ]
        if let goalID = campaign.goalID { out["goalID"] = goalID.uuidString }
        if let starts = campaign.startsAt { out["startsAt"] = starts.timeIntervalSince1970 }
        if let next = drafts.compactMap(\.plannedFor).min() {
            out["nextPlannedFor"] = next.timeIntervalSince1970
        }
        return out
    }

    static func promotionChannel(named raw: String) -> PromotionChannel {
        if let preset = PromotionChannel.preset(platform: raw) { return preset }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = trimmed.lowercased()
            .filter { $0.isLetter || $0.isNumber }
        return PromotionChannel(slug: slug.isEmpty ? "custom" : slug,
                                platform: trimmed.isEmpty ? "Custom" : trimmed,
                                voice: .technical,
                                maxTitleLength: 80, maxBodyLength: 2000)
    }

    static func promotionCampaignGenerate(_ body: [String: Any]) -> [String: Any] {
        let version = (string(body, "version") ?? WhatsNewStore.shared.versionName)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !version.isEmpty else { return ["error": "missing version"] }
        var highlights = (body["highlights"] as? [String]) ?? []
        if highlights.isEmpty, let raw = string(body, "highlights") {
            highlights = raw.split(separator: "\n").map(String.init)
        }
        highlights = highlights
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !highlights.isEmpty else { return ["error": "missing highlights"] }
        let platforms = (body["platforms"] as? [String]) ?? []
        let channels = platforms.isEmpty
            ? PromotionChannel.presets
            : platforms.map { promotionChannel(named: $0) }
        let start = promotionDate(string(body, "startDate")) ?? Date()
        let brief = PromotionCampaignBuilder.Brief(
            version: version,
            title: string(body, "title"),
            objective: string(body, "objective") ?? "",
            productURL: string(body, "productURL") ?? "https://desire.mankong.icu/",
            highlights: highlights,
            audience: string(body, "audience") ?? "macOS 用户、开发者、内容创作者",
            cta: string(body, "cta") ?? "下载体验：",
            startDate: start,
            channels: channels,
            goalText: string(body, "goal"))
        guard let generation = PromotionStore.shared.generateCampaign(brief) else {
            return ["error": "could not generate campaign (empty highlights?)"]
        }
        return ["ok": true,
                "campaign": campaignJSON(generation.campaign),
                "posts": generation.posts.map { postJSON($0) }]
    }

    static func promotionCampaignStatus(_ body: [String: Any]) -> [String: Any] {
        guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["error": "missing or invalid id"]
        }
        guard let statusRaw = string(body, "status"),
              let status = PromotionCampaign.Status(rawValue: statusRaw.lowercased()) else {
            return ["error": "status must be planning|drafting|scheduled|publishing|review|done|archived"]
        }
        guard PromotionStore.shared.updateCampaignStatus(id, status: status) else {
            return ["error": "no campaign matches \(raw)"]
        }
        return ["ok": true, "id": id.uuidString, "status": status.rawValue]
    }

    static func promotionCampaignRemove(_ body: [String: Any]) -> [String: Any] {
        guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["error": "missing or invalid id"]
        }
        let existed = PromotionStore.shared.campaign(id: id) != nil
        PromotionStore.shared.removeCampaign(id)
        return ["ok": existed]
    }

    /// 发布准备（v0.8.2）：只填 composer，不点发布。测试可用 composerURL 覆盖。
    static func promotionPublishPrepare(_ body: [String: Any]) async -> [String: Any] {
        guard let raw = string(body, "id"), let id = UUID(uuidString: raw),
              let post = PromotionStore.shared.post(id: id) else {
            return ["error": "no post matches id"]
        }
        let result = await PromotionPublishHelper.prepare(
            post: post, accountID: string(body, "accountID").flatMap(UUID.init(uuidString:)),
            composerURLOverride: string(body, "composerURL"))
        return ["ok": result.ok, "message": result.message,
                "tabURL": result.tabURL,
                "jobID": result.jobID?.uuidString ?? "",
                "filledTitle": result.filledTitle, "filledBody": result.filledBody,
                "accountID": result.accountID?.uuidString ?? "", "tabID": result.tabID?.uuidString ?? "",
                "index": TabSessionCoordinator.shared.activeTabManager?.tabs.firstIndex(where: { $0.id == result.tabID }) ?? -1,
                "identityVerified": result.identityVerified, "adapterMode": result.adapterMode,
                "bodyEditor": result.bodyEditor,
                "code": result.code ?? ""]
    }

    static func promotionMentionSources() -> [String: Any] {
        let store = PromotionStore.shared
        var out: [String: Any] = ["sources": store.mentionSources.map { source -> [String: Any] in
            ["id": source.id.uuidString, "name": source.name,
             "platform": source.platform, "searchURL": source.searchURL,
             "enabled": source.isEnabled,
             "createdAt": source.createdAt.timeIntervalSince1970,
             "query": source.query ?? "",
             "accountID": source.accountID?.uuidString ?? "",
             "contextMode": source.accountID == nil ? "ephemeralPublic" : "account"]
        }]
        if let last = store.lastMentionScanAt {
            out["lastScanAt"] = last.timeIntervalSince1970
        }
        return out
    }

    static func promotionMentionSourceAction(_ body: [String: Any]) -> [String: Any] {
        let action = (string(body, "action") ?? "add").lowercased()
        let store = PromotionStore.shared
        switch action {
        case "add":
            guard let name = string(body, "name"), !name.isEmpty,
                  let searchURL = string(body, "searchURL"), !searchURL.isEmpty else {
                return ["error": "missing name or searchURL"]
            }
            var parsedAccount: UUID?
            if let raw = string(body, "accountID"), !raw.isEmpty {
                guard let value = UUID(uuidString: raw) else { return ["error": "invalid accountID"] }
                parsedAccount = value
            }
            guard let source = store.addMentionSource(
                name: name,
                platform: string(body, "platform") ?? "Web",
                searchURL: searchURL, query: string(body, "query"),
                accountID: parsedAccount) else {
                return ["error": "invalid searchURL"]
            }
            return ["ok": true, "id": source.id.uuidString]
        case "configure":
            guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
                return ["error": "missing or invalid id"]
            }
            if body.keys.contains("query") {
                if string(body, "query").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? true {
                    _ = store.setMentionSourceQuery(id, query: nil)
                } else {
                    _ = store.setMentionSourceQuery(id, query: string(body, "query"))
                }
            }
            if body.keys.contains("accountID") {
                let rawAccount = string(body, "accountID") ?? ""
                if rawAccount.isEmpty {
                    guard store.setMentionSourceAccount(id, accountID: nil) else { return ["error": "source-not-found"] }
                } else {
                    guard let accountID = UUID(uuidString: rawAccount) else { return ["error": "invalid accountID"] }
                    guard store.setMentionSourceAccount(id, accountID: accountID) else { return ["error": "source-not-found"] }
                }
            }
            guard let source = store.mentionSources.first(where: { $0.id == id }) else {
                return ["error": "source-not-found"]
            }
            return ["ok": true, "id": id.uuidString,
                    "query": source.query ?? "",
                    "accountID": source.accountID?.uuidString ?? ""]
        case "remove":
            guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
                return ["error": "missing or invalid id"]
            }
            store.removeMentionSource(id)
            return ["ok": true]
        case "toggle":
            guard let raw = string(body, "id"), let id = UUID(uuidString: raw),
                  let enabled = body["enabled"] as? Bool else {
                return ["error": "missing id or enabled"]
            }
            store.setMentionSourceEnabled(id, enabled: enabled)
            return ["ok": true, "enabled": enabled]
        default:
            return ["error": "action must be add | remove | toggle"]
        }
    }

    static func promotionMentionScan(_ body: [String: Any]) async -> [String: Any] {
        guard let query = string(body, "query")?
            .trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty else {
            return ["error": "missing query"]
        }
        let limit = min(30, max(1, (body["limit"] as? Int) ?? 15))
        let store = PromotionStore.shared
        guard !store.enabledMentionSources.isEmpty else {
            return ["error": "no enabled mention sources"]
        }
        var scanAccount: UUID?
        if let raw = string(body, "accountID"), !raw.isEmpty {
            guard let value = UUID(uuidString: raw) else { return ["error": "invalid accountID"] }
            scanAccount = value
        }
        let result = await MentionRadarScanner.scan(
            query: query, sources: store.mentionSources,
            accountID: scanAccount, maxHitsPerSource: limit)
        return ["ok": true, "query": query,
                "scannedSources": result.scannedSources,
                "added": result.added,
                "errors": result.errors,
                "jobID": result.jobID?.uuidString ?? "",
                "contextMode": result.contextMode,
                "ephemeralSources": result.ephemeralSources,
                "accountSources": result.accountSources,
                "pendingInteractions": store.pendingInteractionCount]
    }

    static func promotionShare(_ body: [String: Any]) -> [String: Any] {
        let channelName = string(body, "channel") ?? "X"
        let version = string(body, "version") ?? WhatsNewStore.shared.versionName
        let channel = PromotionChannel.preset(platform: channelName)
            ?? PromotionShare.defaultChannel
        return ["ok": true,
                "channel": channel.platform,
                "slug": channel.slug,
                "url": PromotionShare.trackedURL(version: version, channel: channel.slug),
                "caption": PromotionShare.caption(platform: channel.platform,
                                                  version: version)]
    }

    // MARK: - Books (v0.8.35)

    static func booksList() -> [String: Any] {
        let books = EbookLibraryStore.shared.books.map { book -> [String: Any] in
            [
                "id": book.id.uuidString,
                "title": book.title,
                "author": book.author,
                "format": book.format.rawValue,
                "progress": book.progress,
                "chapterCount": book.chapterCount,
                "favorite": book.favorite,
                "collection": book.collectionName ?? "",
                "highlights": EbookHighlightStore.load(book.id).count,
                "fileName": book.fileName,
            ]
        }
        let remote = EbookSyncStore.shared.orphanBooks.values.map { book -> [String: Any] in
            [
                "hash": book.hash,
                "title": book.title,
                "author": book.author,
                "progress": book.progress,
                "chapterCount": book.chapterCount,
                "bookmarks": EbookSyncStore.shared.orphanBookmarks[
                    book.hash.lowercased()]?.count ?? 0,
            ]
        }
        return ["books": books, "count": books.count, "remote": remote]
    }

    static func booksImportWeb(_ body: [String: Any]) async throws -> [String: Any] {
        guard let html = string(body, "html"), !html.isEmpty else {
            throw NSError(domain: "books", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "html is required",
            ])
        }
        let title = string(body, "title") ?? ""
        let baseURL = string(body, "url").flatMap { URL(string: $0) }
        let result = try await EbookWebBookImporter.importArticle(
            title: title, html: html, baseURL: baseURL)
        return [
            "book": [
                "id": result.book.id.uuidString,
                "title": result.book.title,
                "chapterCount": result.book.chapterCount,
            ],
            "existed": result.existed,
            "images": result.imageCount,
            "failedImages": result.failedImages,
        ]
    }

    static func booksRemove(_ body: [String: Any]) -> [String: Any] {
        guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
            return ["error": "id is required"]
        }
        guard EbookLibraryStore.shared.book(id: id) != nil else {
            return ["error": "no such book"]
        }
        let deleteFiles = (body["deleteFiles"] as? Bool) ?? false
        EbookLibraryStore.shared.remove(id, deleteFiles: deleteFiles)
        return ["ok": true, "deletedFiles": deleteFiles]
    }

}
