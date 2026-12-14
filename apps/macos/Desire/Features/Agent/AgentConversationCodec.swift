import Foundation

/// 会话 JSON 导出 / 导入（v0.9.23 ②-2）——纯 Foundation，harness 可单测。
///
/// 格式：`{"format":"desire-conversation/1", "exportedAt", "title", "model",
/// "profileID", "messages", "answerVariants"}`。消息走 `AgentMessage` 自己的
/// Codable——工具调用、引用、附件文本、用量、旁路明细都在里面；附件只带抽取
/// 后的文本，不带原文件。
///
/// 导入一律**重映射 id**：消息 id、工具调用 id、引用目标、候选 key 全部换新，
/// 同一份文件导两次不会串会话；工具调用与结果按 id 配对保持。
nonisolated enum AgentConversationCodec {
    static let format = "desire-conversation/1"
    /// 单文件上限；超限拒绝并说明（导出与导入同一条线）。
    static let maxBytes = 20 * 1024 * 1024
    static let maxMessages = 5_000

    nonisolated struct Envelope: Codable {
        var format: String
        var exportedAt: Date
        var title: String
        var model: String?
        var profileID: String?
        var messages: [AgentMessage]
        var answerVariants: [String: [AnswerVariant]]?
    }

    nonisolated enum CodecError: LocalizedError, Equatable {
        case unsupportedFormat
        case tooLarge
        case tooManyMessages
        case empty
        case corrupt

        var errorDescription: String? {
            switch self {
            case .unsupportedFormat:
                return String(localized: "Unsupported conversation file format.")
            case .tooLarge:
                return String(localized: "The conversation file is larger than the 20 MB limit.")
            case .tooManyMessages:
                return String(localized: "The conversation has more than 5,000 messages.")
            case .empty:
                return String(localized: "The conversation file has no messages.")
            case .corrupt:
                return String(localized: "The conversation file is damaged or unreadable.")
            }
        }
    }

    nonisolated struct Remapped {
        let messages: [AgentMessage]
        let answerVariants: [String: [AnswerVariant]]
    }

    static func export(title: String, model: String?, profileID: UUID?,
                       messages: [AgentMessage],
                       answerVariants: [String: [AnswerVariant]]?) throws -> Data {
        let envelope = Envelope(format: format, exportedAt: Date(), title: title,
                                model: model, profileID: profileID?.uuidString,
                                messages: messages,
                                answerVariants: (answerVariants?.isEmpty ?? true)
                                    ? nil : answerVariants)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(envelope)
        guard data.count <= maxBytes else { throw CodecError.tooLarge }
        return data
    }

    static func decode(_ data: Data) throws -> Envelope {
        guard data.count <= maxBytes else { throw CodecError.tooLarge }
        // 版本先于结构：将来换格式时给"不支持"而不是"文件坏了"。
        if let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let declared = raw["format"] as? String, declared != format {
            throw CodecError.unsupportedFormat
        }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else {
            throw CodecError.corrupt
        }
        guard envelope.format == format else { throw CodecError.unsupportedFormat }
        guard envelope.messages.count <= maxMessages else { throw CodecError.tooManyMessages }
        guard !envelope.messages.isEmpty else { throw CodecError.empty }
        return envelope
    }

    /// 重映射 id（消息 / 工具调用 / 引用目标 / 候选 key 与候选 id）。
    static func remap(_ envelope: Envelope) throws -> Remapped {
        guard let raw = try? JSONEncoder().encode(envelope),
              var root = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let messages = root["messages"] as? [[String: Any]] else {
            throw CodecError.corrupt
        }
        var messageIDs: [String: String] = [:]
        var callIDs: [String: String] = [:]

        /// 旧文件可能把小写 UUID 当 key（Python 夹具/别的工具生成）；Swift 的
        /// `uuidString` 是大写——按 UUID 规范形归一，否则候选挂不到消息上。
        func canonical(_ raw: String) -> String {
            UUID(uuidString: raw)?.uuidString ?? raw
        }

        func fresh(_ map: inout [String: String], _ old: String) -> String {
            if let mapped = map[old] { return mapped }
            let new = UUID().uuidString
            map[old] = new
            return new
        }

        // 两遍：先登记全部旧 id（引用/配对可能前向），再统一改写。
        for message in messages {
            if let old = message["id"] as? String {
                _ = fresh(&messageIDs, canonical(old))
            }
            for call in message["toolCalls"] as? [[String: Any]] ?? [] {
                if let old = call["id"] as? String { _ = fresh(&callIDs, old) }
            }
        }

        var rewritten: [[String: Any]] = []
        for var message in messages {
            if let old = message["id"] as? String {
                message["id"] = messageIDs[canonical(old)] ?? fresh(&messageIDs, canonical(old))
            }
            if let calls = message["toolCalls"] as? [[String: Any]] {
                message["toolCalls"] = calls.map { call -> [String: Any] in
                    var copy = call
                    if let old = copy["id"] as? String {
                        copy["id"] = callIDs[old] ?? fresh(&callIDs, old)
                    }
                    return copy
                }
            }
            if let old = message["toolCallId"] as? String {
                // 找不到对应调用的（旧文件截断）保留原值，不凭空造配对。
                message["toolCallId"] = callIDs[old] ?? old
            }
            if var quote = message["quoted"] as? [String: Any],
               let old = quote["messageID"] as? String {
                quote["messageID"] = messageIDs[canonical(old)]
                    ?? fresh(&messageIDs, canonical(old))
                message["quoted"] = quote
            }
            rewritten.append(message)
        }
        root["messages"] = rewritten

        if let groups = root["answerVariants"] as? [String: [[String: Any]]] {
            var mapped: [String: [[String: Any]]] = [:]
            for (userID, variants) in groups {
                // 候选只挂在本文件内的用户消息上；悬空 key 保留但换名，避免互相覆盖。
                let key = messageIDs[canonical(userID)] ?? fresh(&messageIDs, canonical(userID))
                mapped[key] = variants.map { variant -> [String: Any] in
                    var copy = variant
                    copy["id"] = UUID().uuidString
                    return copy
                }
            }
            root["answerVariants"] = mapped
        }

        guard let data = try? JSONSerialization.data(withJSONObject: root,
                                                     options: [.fragmentsAllowed]),
              let result = try? JSONDecoder().decode(Envelope.self, from: data) else {
            throw CodecError.corrupt
        }
        return Remapped(messages: result.messages,
                        answerVariants: result.answerVariants ?? [:])
    }
}
