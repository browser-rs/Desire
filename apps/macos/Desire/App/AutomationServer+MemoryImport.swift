import Foundation

/// 记忆知识库导入预览 / 应用 / 撤销桥（v0.9.45 A-16）。
///
/// 路由（由 `AutomationServer.swift` 登记）：
/// - `POST /memory/import/preview` `{markdown?:string, path?:string, profileID?:uuid}` →
///   `memoryImportPreview(body)`
/// - `POST /memory/import/apply` `{planID, planHash, confirm:true, selectedIndices?:[int], profileID?:uuid}` →
///   `memoryImportApply(body)`
/// - `POST /memory/import/undo` `{confirm:true, importID?:uuid, profileID?:uuid}` →
///   `memoryImportUndo(body)`
///
/// 错误统一 `{ok:false, code, error:"Error: <code>"}`。预览/回执只回显有界
/// contentPreview（≤160 字符）与计数，不返回完整导入正文；不新增 Agent 工具名。
/// 离屏快照名：`memoryimportpreview`（`MemoryImportPreviewFixtureView`）。
extension AutomationServer {
    private static func memoryImportFailure(
        _ error: MemoryImportPlanCore.Failure) -> [String: Any] {
        ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)"]
    }

    private static func memoryImportISOString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func memoryImportOptionalString(
        _ body: [String: Any], _ key: String) -> Result<String?, MemoryImportPlanCore.Failure> {
        guard let raw = body[key], !(raw is NSNull) else { return .success(nil) }
        guard let text = raw as? String else { return .failure(.invalidInput) }
        return .success(text)
    }

    private static func memoryImportProfileID(
        _ body: [String: Any]) -> Result<UUID?, MemoryImportPlanCore.Failure> {
        guard let raw = body["profileID"], !(raw is NSNull) else { return .success(nil) }
        guard let text = raw as? String else { return .failure(.invalidInput) }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .success(nil) }
        guard let id = UUID(uuidString: trimmed) else { return .failure(.invalidInput) }
        return .success(id)
    }

    private static func memoryImportSelectedIndices(
        _ body: [String: Any]) -> Result<[Int]?, MemoryImportPlanCore.Failure> {
        guard let raw = body["selectedIndices"], !(raw is NSNull) else { return .success(nil) }
        guard let array = raw as? [Any] else { return .failure(.invalidInput) }
        var out: [Int] = []
        for item in array {
            guard let number = item as? NSNumber,
                  CFGetTypeID(number) != CFBooleanGetTypeID() else {
                return .failure(.invalidInput)
            }
            let double = number.doubleValue
            guard double.isFinite, double == double.rounded(),
                  double >= Double(Int.min), double <= Double(Int.max) else {
                return .failure(.invalidInput)
            }
            out.append(number.intValue)
        }
        return .success(out)
    }

    private static func memoryImportRowPayload(
        _ row: MemoryImportPlanCore.Row) -> [String: Any] {
        var out: [String: Any] = [
            "index": row.index,
            "contentPreview": row.contentPreview,
            "category": row.category,
            "scope": row.normalizedScope ?? row.scopeRaw,
            "scopeRaw": row.scopeRaw,
            "source": row.source ?? "",
            "pinned": row.pinned,
            "classification": row.classification.kind,
            "reason": row.classification.reason,
            "relatedCount": row.relatedCount,
            "relatedIDs": row.classification.relatedIDs.map(\.uuidString),
            "existingID": row.classification.existingID?.uuidString ?? "",
        ]
        if let kind = row.classification.duplicateKind {
            out["duplicateKind"] = kind.rawValue
        }
        if let rawScope = row.classification.rawScope {
            out["invalidScopeRaw"] = rawScope
        }
        return out
    }

    private static func memoryImportPlanPayload(
        _ plan: MemoryImportPlanCore.Plan) -> [String: Any] {
        [
            "ok": true,
            "planID": plan.planID.uuidString,
            "planHash": plan.planHash,
            "createdAt": memoryImportISOString(plan.createdAt),
            "expiresAt": memoryImportISOString(plan.expiresAt),
            "createdAtEpoch": plan.createdAt.timeIntervalSince1970,
            "expiresAtEpoch": plan.expiresAt.timeIntervalSince1970,
            "profileID": plan.profileID?.uuidString ?? "",
            "counts": [
                "new": plan.counts.new,
                "duplicate": plan.counts.duplicate,
                "needsReview": plan.counts.needsReview,
                "invalidScope": plan.counts.invalidScope,
                "pinnedNew": plan.counts.pinnedNew,
            ],
            "capacity": [
                "limit": plan.capacity.limit,
                "current": plan.capacity.current,
                "available": plan.capacity.available,
                "selectedNewDefault": plan.capacity.selectedNewDefault,
                "overflow": plan.capacity.overflow,
            ],
            "rows": plan.rows.map(memoryImportRowPayload),
            "warnings": plan.warnings,
            "truncated": plan.truncated,
            "parsedCount": plan.parsedCount,
            "source": plan.sourceName ?? "",
            "bytes": plan.sourceBytes,
            "sourceFormat": MemoryImportPreviewService.shared.sourceFormat(for: plan.planID) ?? "markdown",
            "schema": MemoryPortableCore.schema,
        ]
    }

    /// v0.9.53 A-24：预览计划里只读画像摘要（不导入）。
    private static func memoryImportProfilePayload(_ planID: UUID) -> [String: Any]? {
        guard let profile = MemoryImportPreviewService.shared.profileSummary(for: planID),
              !profile.isEmpty else { return nil }
        return ["name": profile.name, "language": profile.language,
                "style": profile.style, "customInstructions": profile.customInstructions]
    }

    private static func memoryImportReceiptPayload(
        _ receipt: MemoryImportPreviewService.ApplyReceipt) -> [String: Any] {
        [
            "ok": true,
            "importID": receipt.importID.uuidString,
            "addedCount": receipt.addedCount,
            "skippedCounts": [
                "duplicate": receipt.skippedCounts.duplicate,
                "needsReview": receipt.skippedCounts.needsReview,
                "invalidScope": receipt.skippedCounts.invalidScope,
                "unselected": receipt.skippedCounts.unselected,
            ],
            "selectedNew": receipt.selectedNew,
            "capacityRemaining": receipt.capacityRemaining,
            "undoAvailable": receipt.undoAvailable,
        ]
    }

    /// `POST /memory/import/preview`
    static func memoryImportPreview(_ body: [String: Any]) -> [String: Any] {
        let markdown: String?
        switch memoryImportOptionalString(body, "markdown") {
        case .failure(let error): return memoryImportFailure(error)
        case .success(let value): markdown = value
        }
        let path: String?
        switch memoryImportOptionalString(body, "path") {
        case .failure(let error): return memoryImportFailure(error)
        case .success(let value): path = value
        }
        let json: String?
        switch memoryImportOptionalString(body, "json") {
        case .failure(let error): return memoryImportFailure(error)
        case .success(let value): json = value
        }
        let profileID: UUID?
        switch memoryImportProfileID(body) {
        case .failure(let error): return memoryImportFailure(error)
        case .success(let value): profileID = value
        }
        switch MemoryImportPreviewService.shared.preview(
            markdown: markdown, path: path, json: json, profileID: profileID) {
        case .failure(let error):
            return memoryImportFailure(error)
        case .success(let plan):
            var payload = memoryImportPlanPayload(plan)
            if let profile = memoryImportProfilePayload(plan.planID) {
                payload["profile"] = profile
            }
            return payload
        }
    }

    /// `POST /memory/import/apply`
    static func memoryImportApply(_ body: [String: Any]) -> [String: Any] {
        guard let rawPlanID = Self.string(body, "planID"), !rawPlanID.isEmpty,
              let planID = UUID(uuidString: rawPlanID) else {
            return memoryImportFailure(.invalidInput)
        }
        guard let planHash = Self.string(body, "planHash"), !planHash.isEmpty else {
            return memoryImportFailure(.invalidInput)
        }
        let confirm = body["confirm"] as? Bool ?? false
        let selectedIndices: [Int]?
        switch memoryImportSelectedIndices(body) {
        case .failure(let error): return memoryImportFailure(error)
        case .success(let value): selectedIndices = value
        }
        let profileID: UUID?
        switch memoryImportProfileID(body) {
        case .failure(let error): return memoryImportFailure(error)
        case .success(let value): profileID = value
        }
        switch MemoryImportPreviewService.shared.apply(
            planID: planID, planHash: planHash,
            selectedIndices: selectedIndices, confirm: confirm,
            profileID: profileID) {
        case .failure(let error):
            return memoryImportFailure(error)
        case .success(let receipt):
            return memoryImportReceiptPayload(receipt)
        }
    }

    /// `POST /memory/import/undo`
    static func memoryImportUndo(_ body: [String: Any]) -> [String: Any] {
        let confirm = body["confirm"] as? Bool ?? false
        let importID: UUID?
        if let raw = Self.string(body, "importID"), !raw.isEmpty {
            guard let parsed = UUID(uuidString: raw) else {
                return memoryImportFailure(.invalidInput)
            }
            importID = parsed
        } else {
            importID = nil
        }
        let profileID: UUID?
        switch memoryImportProfileID(body) {
        case .failure(let error): return memoryImportFailure(error)
        case .success(let value): profileID = value
        }
        switch MemoryImportPreviewService.shared.undo(
            importID: importID, confirm: confirm, profileID: profileID) {
        case .failure(let error):
            return memoryImportFailure(error)
        case .success(let receipt):
            return [
                "ok": true,
                "importID": receipt.importID.uuidString,
                "removed": receipt.removed,
                "undoAvailable": false,
            ]
        }
    }
}
