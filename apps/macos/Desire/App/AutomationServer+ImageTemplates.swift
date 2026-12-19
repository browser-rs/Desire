import Foundation

extension AutomationServer {
    /// 模板库摘要列表（`GET /image/templates`）：只返回摘要，不含层规格/正文。
    static func imageTemplatesListPayload(_ query: [String: Any]) -> [String: Any] {
        _ = query
        return ImageTemplateService.listPayload()
    }

    /// 保存/更新自定义模板（`POST /image/templates/save`）。
    static func imageTemplatesSavePayload(_ body: [String: Any]) -> [String: Any] {
        ImageTemplateService.saveTemplate(body)
    }

    /// 删除自定义模板（`POST /image/templates/delete`）。
    static func imageTemplatesDeletePayload(_ body: [String: Any]) -> [String: Any] {
        guard let raw = Self.string(body, "id"),
              let id = UUID(uuidString: raw) else {
            return ImageTemplateService.failure("invalid-input")
        }
        return ImageTemplateService.deleteTemplate(id: id)
    }

    /// 在当前会话新建文档并应用模板（`POST /image/templates/apply`）。
    static func imageTemplatesApplyPayload(_ body: [String: Any]) async -> [String: Any] {
        let rawID = Self.string(body, "id") ?? Self.string(body, "templateID")
        guard let rawID, let id = UUID(uuidString: rawID) else {
            return ImageTemplateService.failure("invalid-input")
        }
        guard let template = ImageTemplateStore.shared.template(id: id) else {
            return ImageTemplateService.failure("invalid-input")
        }
        guard let session = ImageEditorSession.resolve(body) else {
            return ImageTemplateService.failure("invalid-input")
        }
        return await ImageTemplateService.applyTemplateToNewDocument(
            template, session: session)
    }

    /// 导出模板迁移包（`POST /image/templates/export`）。
    static func imageTemplatesExportPayload(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ImageTemplateService.failure("invalid-input")
        }
        var ids: [UUID]?
        if let raw = body["ids"], !(raw is NSNull) {
            guard let rows = raw as? [Any] else {
                return ImageTemplateService.failure("invalid-input")
            }
            var parsed: [UUID] = []
            for row in rows {
                guard let text = row as? String, let id = UUID(uuidString: text) else {
                    return ImageTemplateService.failure("invalid-input")
                }
                parsed.append(id)
            }
            ids = parsed
        }
        var overwrite = false
        if let raw = body["overwrite"], !(raw is NSNull) {
            guard let value = raw as? Bool else {
                return ImageTemplateService.failure("invalid-input")
            }
            overwrite = value
        }
        return ImageTemplateService.exportPack(
            path: path, ids: ids, overwrite: overwrite)
    }

    /// 导入模板包只读预览（`POST /image/templates/import/preview`）。
    static func imageTemplatesImportPreviewPayload(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ImageTemplateService.failure("invalid-input")
        }
        var policy: String?
        if let raw = body["conflictPolicy"], !(raw is NSNull) {
            guard let value = raw as? String else {
                return ImageTemplateService.failure("invalid-input")
            }
            policy = value
        }
        return ImageTemplateService.previewImport(path: path, conflictPolicy: policy)
    }

    /// 应用模板包（`POST /image/templates/import/apply`）：只写模板 Store。
    static func imageTemplatesImportApplyPayload(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ImageTemplateService.failure("invalid-input")
        }
        var policy: String?
        if let raw = body["conflictPolicy"], !(raw is NSNull) {
            guard let value = raw as? String else {
                return ImageTemplateService.failure("invalid-input")
            }
            policy = value
        }
        var confirmReplace = false
        if let raw = body["confirmReplace"], !(raw is NSNull) {
            guard let value = raw as? Bool else {
                return ImageTemplateService.failure("invalid-input")
            }
            confirmReplace = value
        }
        var expected: String?
        if let raw = body["expectedPackHash"], !(raw is NSNull) {
            guard let value = raw as? String else {
                return ImageTemplateService.failure("invalid-input")
            }
            expected = value
        }
        return ImageTemplateService.applyImport(
            path: path, conflictPolicy: policy,
            confirmReplace: confirmReplace, expectedPackHash: expected)
    }
}
