import Foundation

/// 会话 JSON 导出 / 导入（v0.9.23 ②-2；v0.9.41 A-12 升级 v2）——纯 Foundation。
///
/// v2：`{"format":"desire-conversation/2", "exportedAt", "title", "model",
/// "profileID", "messages", "archivedMessages", "compactedUsage", "answerVariants"}`。
/// `messages` 只含 live 消息；压缩归档与用量账本分别保留，不再拍平。
/// 导入兼容 v1（全部按 live）；v2 消息仍走 `AgentMessage` 自己的 Codable。
///
/// 导入一律**重映射 id**：消息 id、工具调用 id、引用目标、候选 key 全部换新，
/// 同一份文件导两次不会串会话；工具调用与结果按 id 配对保持。
nonisolated enum AgentConversationCodec {
    static let format = "desire-conversation/2"
    static let legacyFormat = "desire-conversation/1"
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
        var archivedMessages: [AgentMessage]?
        var compactedUsage: UsageLedger?
        var answerVariants: [String: [AnswerVariant]]?

        init(format: String = AgentConversationCodec.format, exportedAt: Date,
             title: String, model: String? = nil, profileID: String? = nil,
             messages: [AgentMessage], archivedMessages: [AgentMessage]? = nil,
             compactedUsage: UsageLedger? = nil,
             answerVariants: [String: [AnswerVariant]]? = nil) {
            self.format = format
            self.exportedAt = exportedAt
            self.title = title
            self.model = model
            self.profileID = profileID
            self.messages = messages
            self.archivedMessages = archivedMessages
            self.compactedUsage = compactedUsage
            self.answerVariants = answerVariants
        }

        private enum CodingKeys: String, CodingKey {
            case format, exportedAt, title, model, profileID, messages
            case archivedMessages, compactedUsage, answerVariants
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            format = try c.decode(String.self, forKey: .format)
            exportedAt = try c.decode(Date.self, forKey: .exportedAt)
            title = try c.decode(String.self, forKey: .title)
            model = try c.decodeIfPresent(String.self, forKey: .model)
            profileID = try c.decodeIfPresent(String.self, forKey: .profileID)
            messages = try c.decode([AgentMessage].self, forKey: .messages)
            archivedMessages = try c.decodeIfPresent([AgentMessage].self, forKey: .archivedMessages)
            compactedUsage = try c.decodeIfPresent(UsageLedger.self, forKey: .compactedUsage)
            answerVariants = try c.decodeIfPresent([String: [AnswerVariant]].self, forKey: .answerVariants)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(format, forKey: .format)
            try c.encode(exportedAt, forKey: .exportedAt)
            try c.encode(title, forKey: .title)
            try c.encodeIfPresent(model, forKey: .model)
            try c.encodeIfPresent(profileID, forKey: .profileID)
            try c.encode(messages, forKey: .messages)
            try c.encodeIfPresent(archivedMessages, forKey: .archivedMessages)
            try c.encodeIfPresent(compactedUsage, forKey: .compactedUsage)
            try c.encodeIfPresent(answerVariants, forKey: .answerVariants)
        }
    }

    nonisolated enum CodecError: LocalizedError, Equatable {
        case unsupportedFormat
        case tooLarge
        case tooManyMessages
        case empty
        case corrupt
        case archiveWriteFailed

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
            case .archiveWriteFailed:
                return String(localized: "Could not write the conversation archive.")
            }
        }
    }

    nonisolated struct Remapped {
        let messages: [AgentMessage]
        let archivedMessages: [AgentMessage]
        let compactedUsage: UsageLedger?
        let answerVariants: [String: [AnswerVariant]]
    }

    static func export(title: String, model: String?, profileID: UUID?,
                       messages: [AgentMessage],
                       archivedMessages: [AgentMessage]? = nil,
                       compactedUsage: UsageLedger? = nil,
                       answerVariants: [String: [AnswerVariant]]? = nil) throws -> Data {
        guard !messages.isEmpty else { throw CodecError.empty }
        var seen = Set(messages.map(\.id))
        var archived: [AgentMessage] = []
        for message in archivedMessages ?? [] {
            if seen.insert(message.id).inserted { archived.append(message) }
        }
        guard messages.count + archived.count <= maxMessages else { throw CodecError.tooManyMessages }
        let envelope = Envelope(
            format: format, exportedAt: Date(), title: title,
            model: model, profileID: profileID?.uuidString,
            messages: messages,
            archivedMessages: archived.isEmpty ? nil : archived,
            compactedUsage: (compactedUsage?.isEmpty ?? true) ? nil : compactedUsage,
            answerVariants: (answerVariants?.isEmpty ?? true) ? nil : answerVariants)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(envelope)
        guard data.count <= maxBytes else { throw CodecError.tooLarge }
        return data
    }

    static func decode(_ data: Data) throws -> Envelope {
        guard data.count <= maxBytes else { throw CodecError.tooLarge }
        // 版本先于结构：将来换格式时给"不支持"而不是"文件坏了"。
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let declared = object["format"] as? String else {
            throw CodecError.corrupt
        }
        guard declared == format || declared == legacyFormat else {
            throw CodecError.unsupportedFormat
        }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else {
            throw CodecError.corrupt
        }
        guard envelope.format == format || envelope.format == legacyFormat else {
            throw CodecError.unsupportedFormat
        }
        guard !envelope.messages.isEmpty else { throw CodecError.empty }
        let archivedCount = envelope.archivedMessages?.count ?? 0
        if envelope.format == format {
            guard envelope.messages.count + archivedCount <= maxMessages else {
                throw CodecError.tooManyMessages
            }
        } else {
            guard envelope.messages.count <= maxMessages else { throw CodecError.tooManyMessages }
        }
        return envelope
    }

    /// 重映射 id（消息 / 工具调用 / 引用目标 / 候选 key 与候选 id），覆盖 live+archive。
    static func remap(_ envelope: Envelope) throws -> Remapped {
        guard let raw = try? JSONEncoder().encode(envelope),
              var root = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let liveRows = root["messages"] as? [[String: Any]] else {
            throw CodecError.corrupt
        }
        let archiveInput = root["archivedMessages"] as? [[String: Any]] ?? []

        /// 旧文件可能把小写 UUID 当 key（Python 夹具/别的工具生成）；Swift 的
        /// `uuidString` 是大写——按 UUID 规范形归一，否则候选挂不到消息上。
        func canonical(_ raw: String) -> String {
            UUID(uuidString: raw)?.uuidString ?? raw
        }
        // 人工文件里 archived 可能与 live 重复：只保留首次出现的 archive id，
        // 避免重映射后同一新 id 出现两条消息。
        var seenIDs = Set(liveRows.compactMap { ($0["id"] as? String).map(canonical) })
        var archivedRows: [[String: Any]] = []
        for row in archiveInput {
            if let old = row["id"] as? String, !seenIDs.insert(canonical(old)).inserted {
                continue
            }
            archivedRows.append(row)
        }

        var messageIDs: [String: String] = [:]
        var callIDs: [String: String] = [:]
        func fresh(_ map: inout [String: String], _ old: String) -> String {
            if let mapped = map[old] { return mapped }
            let new = UUID().uuidString
            map[old] = new
            return new
        }
        func collect(_ rows: [[String: Any]]) {
            for message in rows {
                if let old = message["id"] as? String {
                    _ = fresh(&messageIDs, canonical(old))
                }
                for call in message["toolCalls"] as? [[String: Any]] ?? [] {
                    if let old = call["id"] as? String { _ = fresh(&callIDs, old) }
                }
            }
        }
        func rewrite(_ rows: [[String: Any]]) -> [[String: Any]] {
            rows.map { original -> [String: Any] in
                var message = original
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
                return message
            }
        }

        collect(liveRows)
        collect(archivedRows)
        root["messages"] = rewrite(liveRows)
        if root["archivedMessages"] != nil {
            root["archivedMessages"] = rewrite(archivedRows)
        }

        if let groups = root["answerVariants"] as? [String: [[String: Any]]] {
            var mapped: [String: [[String: Any]]] = [:]
            for (userID, variants) in groups {
                // 候选只挂在本文件内的消息上；悬空 key 保留但换名，避免互相覆盖。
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
                        archivedMessages: result.archivedMessages ?? [],
                        compactedUsage: result.compactedUsage,
                        answerVariants: result.answerVariants ?? [:])
    }
}
