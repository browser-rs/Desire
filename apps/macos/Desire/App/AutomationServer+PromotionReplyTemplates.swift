import Foundation

/// 运营回复模板库桥处理器（v0.9.44 P-16）。
/// 只读写本地 `PromotionReplyTemplateStore`；失败统一 `{ok:false, code, error:"Error: <code>"}`。
extension AutomationServer {
    private static func replyTemplateInvalidInput() -> [String: Any] {
        PromotionReplyTemplateService.failure(
            PromotionReplyTemplateCore.Failure.invalidInput.rawValue)
    }

    private static func replyTemplateUUID(_ raw: String?) -> UUID? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return UUID(uuidString: trimmed)
    }

    private static func replyTemplateOptionalUUID(_ raw: Any?) -> Result<UUID?, PromotionReplyTemplateCore.Failure> {
        guard let raw, !(raw is NSNull) else { return .success(nil) }
        guard let text = raw as? String else { return .failure(.invalidInput) }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .success(nil) }
        guard let parsed = UUID(uuidString: trimmed) else { return .failure(.invalidInput) }
        return .success(parsed)
    }

    // MARK: - GET handlers

    static func promotionReplyTemplatesList(_ query: [String: String]) -> [String: Any] {
        PromotionReplyTemplateService.list()
    }

    static func promotionReplyTemplatesDetail(_ query: [String: String]) -> [String: Any] {
        guard let id = replyTemplateUUID(query["id"]) else {
            return replyTemplateInvalidInput()
        }
        return PromotionReplyTemplateService.detail(id: id)
    }

    static func promotionReplyTemplatesHistory(_ query: [String: String]) -> [String: Any] {
        guard let id = replyTemplateUUID(query["id"]) else {
            return replyTemplateInvalidInput()
        }
        return PromotionReplyTemplateService.history(id: id)
    }

    // MARK: - POST handlers

    static func promotionReplyTemplatesSave(_ payload: [String: Any]) -> [String: Any] {
        guard let name = payload["name"] as? String,
              let body = payload["body"] as? String else {
            return replyTemplateInvalidInput()
        }
        let parsedID: UUID?
        switch replyTemplateOptionalUUID(payload["id"]) {
        case .failure:
            return replyTemplateInvalidInput()
        case .success(let value):
            parsedID = value
        }
        var kind: PromotionInteraction.Kind?
        if let rawKind = payload["kind"], !(rawKind is NSNull) {
            guard let text = rawKind as? String else { return replyTemplateInvalidInput() }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !trimmed.isEmpty && trimmed != "any" && trimmed != "generic" {
                guard let parsed = PromotionInteraction.Kind(rawValue: trimmed) else {
                    return replyTemplateInvalidInput()
                }
                kind = parsed
            }
        }
        var channel: String?
        if let rawChannel = payload["channel"], !(rawChannel is NSNull) {
            guard let text = rawChannel as? String else { return replyTemplateInvalidInput() }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { channel = trimmed }
        }
        return PromotionReplyTemplateService.save(
            id: parsedID, name: name, body: body, kind: kind, channel: channel)
    }

    static func promotionReplyTemplatesDelete(_ payload: [String: Any]) -> [String: Any] {
        guard case .success(let parsedID) = replyTemplateOptionalUUID(payload["id"]),
              let templateID = parsedID else {
            return replyTemplateInvalidInput()
        }
        var confirm = true
        if let rawConfirm = payload["confirm"], !(rawConfirm is NSNull) {
            guard let flag = rawConfirm as? Bool else { return replyTemplateInvalidInput() }
            confirm = flag
        }
        return PromotionReplyTemplateService.delete(id: templateID, confirm: confirm)
    }

    static func promotionReplyTemplatesRender(_ payload: [String: Any]) -> [String: Any] {
        let parsedID: UUID?
        switch replyTemplateOptionalUUID(payload["id"]) {
        case .failure:
            return replyTemplateInvalidInput()
        case .success(let value):
            parsedID = value
        }
        var body: String?
        if let rawBody = payload["body"], !(rawBody is NSNull) {
            guard let text = rawBody as? String else { return replyTemplateInvalidInput() }
            body = text
        }
        guard parsedID != nil || body != nil else {
            return replyTemplateInvalidInput()
        }
        var context = PromotionReplyTemplateCore.KnownContext()
        if let rawContext = payload["context"], !(rawContext is NSNull) {
            guard let dict = rawContext as? [String: Any] else {
                return replyTemplateInvalidInput()
            }
            var invalidType = false
            func stringField(_ key: String) -> String? {
                guard let raw = dict[key], !(raw is NSNull) else { return nil }
                guard let value = raw as? String else {
                    invalidType = true
                    return nil
                }
                return value
            }
            let author = stringField("author")
            let topic = stringField("topic")
            let platform = stringField("platform")
            let account = stringField("account")
            let channel = stringField("channel")
            if invalidType { return replyTemplateInvalidInput() }
            context = PromotionReplyTemplateCore.KnownContext(
                author: author, topic: topic, platform: platform,
                account: account, channel: channel)
        }
        return PromotionReplyTemplateService.render(id: parsedID, body: body, context: context)
    }

    static func promotionReplyTemplatesRestore(_ payload: [String: Any]) -> [String: Any] {
        guard case .success(let parsedID) = replyTemplateOptionalUUID(payload["id"]),
              let id = parsedID,
              case .success(let parsedVersionID) = replyTemplateOptionalUUID(payload["versionID"]),
              let versionID = parsedVersionID else {
            return replyTemplateInvalidInput()
        }
        let confirm = (payload["confirm"] as? Bool) ?? false
        return PromotionReplyTemplateService.restore(
            id: id, versionID: versionID, confirm: confirm)
    }

    static func promotionReplyTemplatesClearHistory(_ payload: [String: Any]) -> [String: Any] {
        guard case .success(let parsedID) = replyTemplateOptionalUUID(payload["id"]),
              let id = parsedID else {
            return replyTemplateInvalidInput()
        }
        let confirm = (payload["confirm"] as? Bool) ?? false
        return PromotionReplyTemplateService.clearHistory(id: id, confirm: confirm)
    }
}
