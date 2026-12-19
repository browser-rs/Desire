import Foundation

/// 运营回复模板服务（v0.9.44 P-16）：UI 与桥共用的 JSON 组装与互动上下文提取。
///
/// 只读写本地 `PromotionReplyTemplateStore`；上下文只取作者/主题/平台/账号 handle/
/// 渠道标签，绝不读取账号 Cookie、密钥或审批票据；模板只做预演，绝不自动发送。
@MainActor
enum PromotionReplyTemplateService {
    nonisolated static func failure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    // MARK: - Context

    /// 从互动台账提取安全上下文（不读 Cookie/密钥）；截断在 Core.render 内完成。
    static func context(for interaction: PromotionInteraction,
                        accountID: UUID? = nil,
                        channel: String? = nil) -> PromotionReplyTemplateCore.KnownContext {
        let targetID = accountID ?? interaction.accountID
        let handle: String? = {
            if let targetID,
               let account = PromotionStore.shared.accounts.first(where: { $0.id == targetID }) {
                return account.handle
            }
            return interaction.accountHandle
        }()
        return PromotionReplyTemplateCore.KnownContext(
            author: interaction.author,
            topic: interaction.postTitle,
            platform: interaction.platform,
            account: handle,
            channel: channel)
    }

    // MARK: - List / Detail / History

    static func list() -> [String: Any] {
        let store = PromotionReplyTemplateStore.shared
        let rows: [[String: Any]] = store.templates.map { template in
            [
                "id": template.id.uuidString,
                "name": template.name,
                "kind": kindJSON(template.kind),
                "channel": template.channel ?? NSNull(),
                "bodyBytes": template.body.utf8.count,
                "createdAt": template.createdAt.timeIntervalSince1970,
                "updatedAt": template.updatedAt.timeIntervalSince1970,
                "versionCount": store.versionCount(for: template.id),
            ]
        }
        var payload: [String: Any] = [
            "ok": true,
            "count": rows.count,
            "maxTemplates": PromotionReplyTemplateCore.maxTemplates,
            "templates": rows,
        ]
        if let warning = store.loadWarning { payload["loadWarning"] = warning }
        return payload
    }

    static func detail(id: UUID) -> [String: Any] {
        let store = PromotionReplyTemplateStore.shared
        guard let template = store.template(id: id) else {
            return failure(PromotionReplyTemplateCore.Failure.templateNotFound.rawValue)
        }
        let versions = store.history(for: id).map { versionJSON($0, current: template) }
        var payload: [String: Any] = [
            "ok": true,
            "template": templateJSON(template),
            "versions": versions,
            "versionCount": versions.count,
        ]
        if let warning = store.loadWarning { payload["loadWarning"] = warning }
        return payload
    }

    static func history(id: UUID) -> [String: Any] {
        let store = PromotionReplyTemplateStore.shared
        guard let template = store.template(id: id) else {
            return failure(PromotionReplyTemplateCore.Failure.templateNotFound.rawValue)
        }
        let entries = store.history(for: id).map { versionJSON($0, current: template) }
        let currentHash = PromotionReplyTemplateCore.contentHash(
            name: template.name, kind: template.kind,
            channel: template.channel, body: template.body)
        var payload: [String: Any] = [
            "ok": true,
            "templateID": id.uuidString,
            "current": [
                "name": template.name,
                "kind": kindJSON(template.kind),
                "channel": template.channel ?? NSNull(),
                "bodyBytes": template.body.utf8.count,
                "contentHash": currentHash,
                "updatedAt": template.updatedAt.timeIntervalSince1970,
            ] as [String: Any],
            "entries": entries,
            "maxPerTemplate": PromotionReplyTemplateCore.maxPerTemplate,
            "maxTotal": PromotionReplyTemplateCore.maxTotal,
        ]
        if let warning = store.loadWarning { payload["loadWarning"] = warning }
        return payload
    }

    // MARK: - Mutations

    static func save(id: UUID?, name: String, body: String,
                     kind: PromotionInteraction.Kind?,
                     channel: String?, now: Date = Date()) -> [String: Any] {
        let store = PromotionReplyTemplateStore.shared
        let existed = id.flatMap { store.template(id: $0) } != nil
        switch store.saveTemplate(id: id, name: name, body: body,
                                  kind: kind, channel: channel, now: now) {
        case .failure(let failure):
            return self.failure(failure.rawValue)
        case .success(let template):
            return [
                "ok": true,
                "created": !existed,
                "template": templateJSON(template),
                "versionCount": store.versionCount(for: template.id),
            ]
        }
    }

    static func delete(id: UUID, confirm: Bool) -> [String: Any] {
        guard confirm else {
            return failure(PromotionReplyTemplateCore.Failure.confirmRequired.rawValue)
        }
        let store = PromotionReplyTemplateStore.shared
        guard let template = store.template(id: id) else {
            return failure(PromotionReplyTemplateCore.Failure.templateNotFound.rawValue)
        }
        let removedVersions = store.history(for: id).count
        switch store.deleteTemplate(id: id) {
        case .failure(let failure):
            return self.failure(failure.rawValue)
        case .success:
            return [
                "ok": true,
                "id": id.uuidString,
                "name": template.name,
                "removedVersions": removedVersions,
            ]
        }
    }

    static func restore(id: UUID, versionID: UUID, confirm: Bool,
                        now: Date = Date()) -> [String: Any] {
        guard confirm else {
            return failure(PromotionReplyTemplateCore.Failure.confirmRequired.rawValue)
        }
        let store = PromotionReplyTemplateStore.shared
        let before = store.template(id: id)
        switch store.restoreVersion(templateID: id, versionID: versionID,
                                    confirm: true, now: now) {
        case .failure(let failure):
            return self.failure(failure.rawValue)
        case .success(let restored):
            let fields: [String] = {
                guard let before else { return [] }
                return PromotionReplyTemplateCore
                    .diff(current: restored, previous: before).changedFields
            }()
            return [
                "ok": true,
                "id": id.uuidString,
                "versionID": versionID.uuidString,
                "restoredAt": now.timeIntervalSince1970,
                "fields": fields,
                "template": templateJSON(restored),
            ]
        }
    }

    static func clearHistory(id: UUID, confirm: Bool) -> [String: Any] {
        guard confirm else {
            return failure(PromotionReplyTemplateCore.Failure.confirmRequired.rawValue)
        }
        let store = PromotionReplyTemplateStore.shared
        switch store.clearHistory(templateID: id, confirm: true) {
        case .failure(let failure):
            return self.failure(failure.rawValue)
        case .success(let removed):
            return [
                "ok": true,
                "id": id.uuidString,
                "removed": removed,
            ]
        }
    }

    // MARK: - Render

    /// 只读预演：按 id 或正文渲染；不写 Store、不改模板/互动/草稿。
    static func render(id: UUID?, body: String?,
                       context: PromotionReplyTemplateCore.KnownContext) -> [String: Any] {
        let store = PromotionReplyTemplateStore.shared
        let textBody: String
        var templateID: String?
        if let id {
            guard let template = store.template(id: id) else {
                return failure(PromotionReplyTemplateCore.Failure.templateNotFound.rawValue)
            }
            textBody = template.body
            templateID = id.uuidString
        } else if let body {
            if let failureCode = PromotionReplyTemplateCore.validateBody(body) {
                return failure(failureCode.rawValue)
            }
            textBody = body
        } else {
            return failure(PromotionReplyTemplateCore.Failure.invalidInput.rawValue)
        }
        let result = PromotionReplyTemplateCore.render(body: textBody, context: context)
        let placeholders: [[String: Any]] = result.placeholders.map { placeholder in
            [
                "raw": placeholder.raw,
                "name": placeholder.name,
                "known": placeholder.known,
                "value": placeholder.value ?? NSNull(),
            ]
        }
        var payload: [String: Any] = [
            "ok": true,
            "text": result.text,
            "placeholders": placeholders,
            "unknown": result.unknown,
            "truncated": result.truncated,
            "missing": result.missing,
        ]
        if let templateID { payload["templateID"] = templateID }
        if let warning = store.loadWarning { payload["loadWarning"] = warning }
        return payload
    }

    // MARK: - JSON helpers

    private static func kindJSON(_ kind: PromotionInteraction.Kind?) -> Any {
        kind?.rawValue ?? NSNull()
    }

    static func templateJSON(_ template: PromotionReplyTemplateCore.Template) -> [String: Any] {
        let store = PromotionReplyTemplateStore.shared
        return [
            "id": template.id.uuidString,
            "name": template.name,
            "kind": kindJSON(template.kind),
            "channel": template.channel ?? NSNull(),
            "body": template.body,
            "bodyBytes": template.body.utf8.count,
            "createdAt": template.createdAt.timeIntervalSince1970,
            "updatedAt": template.updatedAt.timeIntervalSince1970,
            "contentHash": PromotionReplyTemplateCore.contentHash(
                name: template.name, kind: template.kind,
                channel: template.channel, body: template.body),
            "versionCount": store.versionCount(for: template.id),
        ]
    }

    static func versionJSON(_ version: PromotionReplyTemplateCore.Version,
                            current: PromotionReplyTemplateCore.Template) -> [String: Any] {
        let currentHash = PromotionReplyTemplateCore.contentHash(
            name: current.name, kind: current.kind,
            channel: current.channel, body: current.body)
        let diff = PromotionReplyTemplateCore.diff(current: current, version: version)
        return [
            "versionID": version.id.uuidString,
            "capturedAt": version.capturedAt.timeIntervalSince1970,
            "reason": version.reason.rawValue,
            "name": version.name,
            "kind": kindJSON(version.kind),
            "channel": version.channel ?? NSNull(),
            "bodyBytes": version.bodyBytes,
            "contentHash": version.contentHash,
            "isCurrent": version.contentHash == currentHash,
            "diff": diffJSON(diff),
        ]
    }

    static func diffJSON(_ diff: PromotionReplyTemplateCore.Diff) -> [String: Any] {
        [
            "changedFields": diff.changedFields,
            "nameChanged": diff.nameChanged,
            "bodyChanged": diff.bodyChanged,
            "kindChanged": diff.kindChanged,
            "channelChanged": diff.channelChanged,
            "bodyCharDelta": diff.bodyCharDelta,
            "placeholderAdded": diff.placeholderAdded,
            "placeholderRemoved": diff.placeholderRemoved,
            "bodyPreview": diff.bodyPreview,
            "identical": diff.identical,
        ]
    }
}
