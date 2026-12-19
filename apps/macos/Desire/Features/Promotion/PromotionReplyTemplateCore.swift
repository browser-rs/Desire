import CryptoKit
import Foundation

/// 运营回复模板库纯逻辑（v0.9.44 P-16，Foundation-only 进 harness）。
///
/// 只管自定义回复模板的校验、占位符渲染预演、本地版本历史与 diff：
/// 不联网、不调用模型、不写同步域、不触碰互动状态或发送链（模板只填入草稿）。
nonisolated enum PromotionReplyTemplateCore {
    static let maxTemplates = 40
    static let maxNameCharacters = 60
    static let maxBodyCharacters = 4000
    static let maxChannelCharacters = 40
    static let maxPlaceholders = 12
    static let maxPerTemplate = 5
    static let maxTotal = 200
    static let maxBodyPreviewCharacters = 160
    static let maxAuthorCharacters = 80
    static let maxTopicCharacters = 120
    static let maxPlatformCharacters = 20
    static let maxAccountCharacters = 60
    static let maxChannelValueCharacters = 40

    /// 白名单占位符（大小写精确匹配）。
    static let placeholderNames = ["author", "topic", "platform", "account", "channel"]

    // MARK: - Persisted types

    enum Reason: String, Codable, Equatable, Sendable {
        case create
        case edit
        case beforeRestore = "before-restore"
        case restore
    }

    struct Template: Codable, Identifiable {
        var id: UUID
        var name: String
        /// nil = 通用（Any）。
        var kind: PromotionInteraction.Kind?
        /// 渠道/平台标签；只作标签，不强制限制使用范围。
        var channel: String?
        var body: String
        var createdAt: Date
        var updatedAt: Date

        init(id: UUID = UUID(), name: String, kind: PromotionInteraction.Kind? = nil,
             channel: String? = nil, body: String,
             createdAt: Date = Date(), updatedAt: Date = Date()) {
            self.id = id
            self.name = name
            self.kind = kind
            self.channel = channel
            self.body = body
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }

        private enum CodingKeys: String, CodingKey {
            case id, name, kind, channel, body, createdAt, updatedAt
        }

        /// 旧/坏字段容错：缺 id 生成新 UUID，缺日期落 epoch 0；kind 未知值按通用处理。
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            if let rawKind = try? c.decodeIfPresent(String.self, forKey: .kind) {
                kind = PromotionInteraction.Kind(rawValue: rawKind)
            } else {
                kind = nil
            }
            channel = try? c.decodeIfPresent(String.self, forKey: .channel)
            body = (try? c.decodeIfPresent(String.self, forKey: .body)) ?? ""
            let created = (try? c.decodeIfPresent(Date.self, forKey: .createdAt))
                ?? Date(timeIntervalSince1970: 0)
            createdAt = created
            updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? created
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(name, forKey: .name)
            try c.encodeIfPresent(kind?.rawValue, forKey: .kind)
            try c.encodeIfPresent(channel, forKey: .channel)
            try c.encode(body, forKey: .body)
            try c.encode(createdAt, forKey: .createdAt)
            try c.encode(updatedAt, forKey: .updatedAt)
        }
    }

    struct Version: Codable, Identifiable {
        var id: UUID
        var templateID: UUID
        var capturedAt: Date
        var reason: Reason
        var name: String
        var kind: PromotionInteraction.Kind?
        var channel: String?
        var body: String
        var contentHash: String
        var bodyBytes: Int

        init(id: UUID = UUID(), templateID: UUID, capturedAt: Date, reason: Reason,
             name: String, kind: PromotionInteraction.Kind? = nil,
             channel: String? = nil, body: String, contentHash: String,
             bodyBytes: Int) {
            self.id = id
            self.templateID = templateID
            self.capturedAt = capturedAt
            self.reason = reason
            self.name = name
            self.kind = kind
            self.channel = channel
            self.body = body
            self.contentHash = contentHash
            self.bodyBytes = bodyBytes
        }

        private enum CodingKeys: String, CodingKey {
            case id, templateID, capturedAt, reason, name, kind, channel, body,
                 contentHash, bodyBytes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
            templateID = (try? c.decodeIfPresent(UUID.self, forKey: .templateID)) ?? UUID()
            let captured = (try? c.decodeIfPresent(Date.self, forKey: .capturedAt))
                ?? Date(timeIntervalSince1970: 0)
            capturedAt = captured
            let rawReason = (try? c.decodeIfPresent(String.self, forKey: .reason)) ?? ""
            reason = Reason(rawValue: rawReason) ?? .edit
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            if let rawKind = try? c.decodeIfPresent(String.self, forKey: .kind) {
                kind = PromotionInteraction.Kind(rawValue: rawKind)
            } else {
                kind = nil
            }
            channel = try? c.decodeIfPresent(String.self, forKey: .channel)
            let decodedBody = (try? c.decodeIfPresent(String.self, forKey: .body)) ?? ""
            body = decodedBody
            contentHash = (try? c.decodeIfPresent(String.self, forKey: .contentHash)) ?? ""
            bodyBytes = (try? c.decodeIfPresent(Int.self, forKey: .bodyBytes))
                ?? decodedBody.utf8.count
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(templateID, forKey: .templateID)
            try c.encode(capturedAt, forKey: .capturedAt)
            try c.encode(reason.rawValue, forKey: .reason)
            try c.encode(name, forKey: .name)
            try c.encodeIfPresent(kind?.rawValue, forKey: .kind)
            try c.encodeIfPresent(channel, forKey: .channel)
            try c.encode(body, forKey: .body)
            try c.encode(contentHash, forKey: .contentHash)
            try c.encode(bodyBytes, forKey: .bodyBytes)
        }
    }

    // MARK: - Value types

    struct TemplateInput: Equatable {
        var name: String
        var kind: PromotionInteraction.Kind?
        var channel: String?
        /// 原始正文，不做 trim/转义。
        var body: String
    }

    struct Placeholder: Equatable {
        var raw: String
        var name: String
        var known: Bool
        var value: String?
    }

    struct KnownContext: Equatable {
        var author: String?
        var topic: String?
        var platform: String?
        var account: String?
        var channel: String?

        init(author: String? = nil, topic: String? = nil, platform: String? = nil,
             account: String? = nil, channel: String? = nil) {
            self.author = author
            self.topic = topic
            self.platform = platform
            self.account = account
            self.channel = channel
        }

        static let empty = KnownContext()
    }

    struct RenderResult: Equatable {
        var text: String
        var placeholders: [Placeholder]
        var unknown: [String]
        var truncated: [String]
        var missing: [String]

        init(text: String, placeholders: [Placeholder] = [], unknown: [String] = [],
             truncated: [String] = [], missing: [String] = []) {
            self.text = text
            self.placeholders = placeholders
            self.unknown = unknown
            self.truncated = truncated
            self.missing = missing
        }
    }

    struct Diff: Equatable {
        /// 固定顺序：name/body/kind/channel。
        var changedFields: [String]
        var nameChanged: Bool
        var bodyChanged: Bool
        var kindChanged: Bool
        var channelChanged: Bool
        var bodyCharDelta: Int
        var placeholderAdded: [String]
        var placeholderRemoved: [String]
        /// 当前正文预览（≤160 字符），不写入历史/日志。
        var bodyPreview: String
        var identical: Bool
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case nameConflict = "name-conflict"
        case templateNotFound = "template-not-found"
        case templateLimit = "template-limit"
        case bodyTooLarge = "body-too-large"
        case placeholderTooMany = "placeholder-too-many"
        case historyEmpty = "history-empty"
        case historyNotFound = "history-not-found"
        case confirmRequired = "confirm-required"
        case restoreFailed = "restore-failed"
        case writeFailed = "write-failed"

        /// 错误消息永不包含模板正文/渲染结果。
        var message: String {
            switch self {
            case .invalidInput: return "Invalid template input."
            case .nameConflict: return "A template with this name already exists."
            case .templateNotFound: return "Template not found."
            case .templateLimit: return "Template limit reached."
            case .bodyTooLarge: return "Reply body is too long."
            case .placeholderTooMany: return "Too many placeholders."
            case .historyEmpty: return "No version history to clear."
            case .historyNotFound: return "Version not found."
            case .confirmRequired: return "Confirmation is required."
            case .restoreFailed: return "Could not restore the version."
            case .writeFailed: return "Could not save templates."
            }
        }
    }

    // MARK: - Validation

    static func validateTemplate(name: String, body: String,
                                 kind: PromotionInteraction.Kind? = nil,
                                 channel: String? = nil) -> Result<TemplateInput, Failure> {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty || trimmedName.count > maxNameCharacters
            || containsControlCharacters(trimmedName) {
            return .failure(.invalidInput)
        }
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBody.isEmpty {
            return .failure(.invalidInput)
        }
        if body.count > maxBodyCharacters {
            return .failure(.bodyTooLarge)
        }
        if placeholders(in: body).count > maxPlaceholders {
            return .failure(.placeholderTooMany)
        }
        var normalizedChannel: String?
        if let channel {
            let trimmed = channel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                if trimmed.count > maxChannelCharacters
                    || containsControlCharacters(trimmed) {
                    return .failure(.invalidInput)
                }
                normalizedChannel = trimmed
            }
        }
        return .success(TemplateInput(name: trimmedName, kind: kind,
                                      channel: normalizedChannel, body: body))
    }

    /// 预演正文校验（桥 render 无模板 id 时使用）：不改变正文。
    static func validateBody(_ body: String) -> Failure? {
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .invalidInput
        }
        if body.count > maxBodyCharacters { return .bodyTooLarge }
        if placeholders(in: body).count > maxPlaceholders { return .placeholderTooMany }
        return nil
    }

    // MARK: - Placeholders & render

    /// 扫描 `{{name}}`（非贪婪；未闭合的 `{{` 当普通文本）；name 两侧空白忽略、大小写保留。
    static func placeholders(in body: String) -> [Placeholder] {
        var result: [Placeholder] = []
        var index = body.startIndex
        while index < body.endIndex {
            guard let open = body.range(of: "{{", range: index..<body.endIndex),
                  let close = body.range(of: "}}", range: open.upperBound..<body.endIndex) else {
                break
            }
            let raw = String(body[open.lowerBound..<close.upperBound])
            let name = String(body[open.upperBound..<close.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(Placeholder(raw: raw, name: name,
                                      known: placeholderNames.contains(name), value: nil))
            index = close.upperBound
        }
        return result
    }

    static func placeholderNames(in body: String) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        for placeholder in placeholders(in: body) where !seen.contains(placeholder.name) {
            seen.insert(placeholder.name)
            names.append(placeholder.name)
        }
        return names
    }

    static func render(body: String, context: KnownContext) -> RenderResult {
        var result = RenderResult(text: "")
        var output = ""
        var index = body.startIndex
        while index < body.endIndex {
            guard let open = body.range(of: "{{", range: index..<body.endIndex),
                  let close = body.range(of: "}}", range: open.upperBound..<body.endIndex) else {
                output += body[index...]
                break
            }
            output += body[index..<open.lowerBound]
            let raw = String(body[open.lowerBound..<close.upperBound])
            let name = String(body[open.upperBound..<close.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !placeholderNames.contains(name) {
                result.placeholders.append(
                    Placeholder(raw: raw, name: name, known: false, value: nil))
                appendUnique(name, to: &result.unknown)
                appendUnique(name, to: &result.missing)
                output += raw
            } else {
                let value = contextValue(for: name, in: context)
                if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let limit = limit(for: name)
                    var rendered = value
                    if value.count > limit {
                        rendered = String(value.prefix(limit)) + "…"
                        appendUnique(name, to: &result.truncated)
                    }
                    result.placeholders.append(
                        Placeholder(raw: raw, name: name, known: true, value: rendered))
                    output += rendered
                } else {
                    result.placeholders.append(
                        Placeholder(raw: raw, name: name, known: true, value: nil))
                    appendUnique(name, to: &result.missing)
                    output += raw
                }
            }
            index = close.upperBound
        }
        result.text = output
        return result
    }

    // MARK: - History

    static func historyVersion(template: Template, reason: Reason,
                               now: Date = Date()) -> Version {
        Version(templateID: template.id, capturedAt: now, reason: reason,
                name: template.name, kind: template.kind, channel: template.channel,
                body: template.body,
                contentHash: contentHash(name: template.name, kind: template.kind,
                                         channel: template.channel, body: template.body),
                bodyBytes: template.body.utf8.count)
    }

    /// 逐字重复 hash 跳过（针对同一模板的最新版本）；否则按 capturedAt 新→旧插入。
    static func record(_ version: Version, into entries: [Version]) -> [Version] {
        if let latest = latestEntry(for: version.templateID, in: entries),
           latest.contentHash == version.contentHash {
            return entries
        }
        var next = entries
        next.append(version)
        return sortedNewestFirst(next)
    }

    static func pruneHistory(entries: [Version],
                             maxPerTemplate: Int = PromotionReplyTemplateCore.maxPerTemplate,
                             maxTotal: Int = PromotionReplyTemplateCore.maxTotal) -> [Version] {
        let perTemplateCap = max(0, maxPerTemplate)
        let totalCap = max(0, maxTotal)
        guard totalCap > 0, perTemplateCap > 0 else { return [] }
        let sorted = sortedNewestFirst(entries)
        var perTemplate: [UUID: Int] = [:]
        var kept: [Version] = []
        for entry in sorted {
            guard kept.count < totalCap else { break }
            let count = perTemplate[entry.templateID, default: 0]
            guard count < perTemplateCap else { continue }
            perTemplate[entry.templateID] = count + 1
            kept.append(entry)
        }
        return kept
    }

    static func versions(for templateID: UUID, in entries: [Version],
                         limit: Int = PromotionReplyTemplateCore.maxPerTemplate) -> [Version] {
        guard limit > 0 else { return [] }
        let bounded = min(limit, PromotionReplyTemplateCore.maxPerTemplate)
        let matching = sortedNewestFirst(entries.filter { $0.templateID == templateID })
        return Array(matching.prefix(bounded))
    }

    static func validate(_ version: Version) -> Failure? {
        if case .failure = validateTemplate(name: version.name, body: version.body,
                                            kind: version.kind, channel: version.channel) {
            return .invalidInput
        }
        if version.bodyBytes != version.body.utf8.count {
            return .invalidInput
        }
        let expected = contentHash(name: version.name, kind: version.kind,
                                   channel: version.channel, body: version.body)
        if version.contentHash != expected {
            return .invalidInput
        }
        return nil
    }

    // MARK: - Diff

    static func diff(current: Template, previous: Template) -> Diff {
        let currentNames = placeholderNames(in: current.body)
        let previousNames = placeholderNames(in: previous.body)
        let added = currentNames.filter { !previousNames.contains($0) }
        let removed = previousNames.filter { !currentNames.contains($0) }
        let nameChanged = current.name != previous.name
        let bodyChanged = current.body != previous.body
        let kindChanged = current.kind != previous.kind
        let channelChanged = current.channel != previous.channel
        var changedFields: [String] = []
        if nameChanged { changedFields.append("name") }
        if bodyChanged { changedFields.append("body") }
        if kindChanged { changedFields.append("kind") }
        if channelChanged { changedFields.append("channel") }
        return Diff(changedFields: changedFields,
                    nameChanged: nameChanged, bodyChanged: bodyChanged,
                    kindChanged: kindChanged, channelChanged: channelChanged,
                    bodyCharDelta: current.body.count - previous.body.count,
                    placeholderAdded: added, placeholderRemoved: removed,
                    bodyPreview: bodyPreview(current.body),
                    identical: changedFields.isEmpty)
    }

    static func diff(current: Template, version: Version) -> Diff {
        let previous = Template(id: version.templateID, name: version.name,
                                kind: version.kind, channel: version.channel,
                                body: version.body, createdAt: version.capturedAt,
                                updatedAt: version.capturedAt)
        return diff(current: current, previous: previous)
    }

    // MARK: - Hashing / helpers

    /// SHA-256(规范化 JSON of name/kind/channel/body)。
    static func contentHash(name: String, kind: PromotionInteraction.Kind?,
                            channel: String?, body: String) -> String {
        struct Canonical: Encodable {
            let name: String
            let kind: String?
            let channel: String?
            let body: String
        }
        let canonical = Canonical(name: name, kind: kind?.rawValue,
                                  channel: channel, body: body)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(canonical) else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func bodyPreview(_ body: String) -> String {
        guard body.count > maxBodyPreviewCharacters else { return body }
        return String(body.prefix(maxBodyPreviewCharacters - 1)) + "…"
    }

    private static func containsControlCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    private static func contextValue(for name: String, in context: KnownContext) -> String? {
        switch name {
        case "author": return context.author
        case "topic": return context.topic
        case "platform": return context.platform
        case "account": return context.account
        case "channel": return context.channel
        default: return nil
        }
    }

    private static func limit(for name: String) -> Int {
        switch name {
        case "author": return maxAuthorCharacters
        case "topic": return maxTopicCharacters
        case "platform": return maxPlatformCharacters
        case "account": return maxAccountCharacters
        case "channel": return maxChannelValueCharacters
        default: return 0
        }
    }

    private static func appendUnique(_ value: String, to list: inout [String]) {
        if !list.contains(value) { list.append(value) }
    }

    private static func sortedNewestFirst(_ entries: [Version]) -> [Version] {
        entries.enumerated().sorted { lhs, rhs in
            if lhs.element.capturedAt != rhs.element.capturedAt {
                return lhs.element.capturedAt > rhs.element.capturedAt
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    private static func latestEntry(for templateID: UUID, in entries: [Version]) -> Version? {
        var latest: Version?
        for entry in entries where entry.templateID == templateID {
            if let current = latest {
                if entry.capturedAt > current.capturedAt { latest = entry }
            } else {
                latest = entry
            }
        }
        return latest
    }
}
