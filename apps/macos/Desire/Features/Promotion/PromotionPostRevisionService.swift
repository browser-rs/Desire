import Foundation

/// 运营帖文案修订历史服务（v0.9.43 P-15）。
///
/// 只读写本地 `PromotionPostRevisionStore` 与 `PromotionStore` 的 5 个编辑字段；
/// 恢复仅允许 idea/draft，绝不触碰发布状态/URL/发布时间/指标/发布尝试/审批。
@MainActor
enum PromotionPostRevisionService {
    nonisolated static func failure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    static func list(id: UUID, limit: Int = PromotionPostRevisionCore.maxPerPost) -> [String: Any] {
        guard let post = PromotionStore.shared.post(id: id) else {
            return failure(PromotionPostRevisionCore.Failure.postNotFound.rawValue)
        }
        let store = PromotionPostRevisionStore.shared
        let bounded = max(1, min(limit, PromotionPostRevisionCore.maxPerPost))
        let currentHash = PromotionPostRevisionCore.contentHash(
            title: post.title, body: post.body, plannedFor: post.plannedFor,
            variantLabel: post.variantLabel, evidenceRefs: post.evidenceRefs)
        let rows = store.entries(for: id, limit: bounded).map { entry -> [String: Any] in
            [
                "revisionID": entry.id.uuidString,
                "capturedAt": entry.capturedAt.timeIntervalSince1970,
                "reason": entry.reason.rawValue,
                "title": entry.title,
                "bodyBytes": entry.bodyBytes,
                "contentHash": entry.contentHash,
                "isCurrent": entry.contentHash == currentHash,
            ]
        }
        var payload: [String: Any] = [
            "ok": true,
            "postID": id.uuidString,
            "editable": post.status != .published,
            "current": [
                "title": post.title,
                "bodyLength": post.body.count,
                "plannedFor": post.plannedFor.map { $0.timeIntervalSince1970 } ?? NSNull(),
                "variantLabel": post.variantLabel ?? NSNull(),
                "evidenceRefsCount": post.evidenceRefs?.count ?? 0,
                "updatedAt": post.updatedAt.timeIntervalSince1970,
                "status": post.status.rawValue,
            ] as [String: Any],
            "entries": rows,
        ]
        if let warning = store.loadWarning {
            payload["loadWarning"] = warning
        }
        return payload
    }

    static func detail(id: UUID, revisionID: UUID) -> [String: Any] {
        guard let post = PromotionStore.shared.post(id: id) else {
            return failure(PromotionPostRevisionCore.Failure.postNotFound.rawValue)
        }
        guard let snapshot = PromotionPostRevisionStore.shared.snapshot(id: revisionID) else {
            return failure(PromotionPostRevisionCore.Failure.revisionNotFound.rawValue)
        }
        guard snapshot.postID == id,
              PromotionPostRevisionCore.validate(snapshot) == nil else {
            return failure(PromotionPostRevisionCore.Failure.invalidRevision.rawValue)
        }
        let diff = PromotionPostRevisionCore.diff(post: post, snapshot: snapshot)
        return [
            "ok": true,
            "postID": id.uuidString,
            "revisionID": snapshot.id.uuidString,
            "capturedAt": snapshot.capturedAt.timeIntervalSince1970,
            "reason": snapshot.reason.rawValue,
            "title": snapshot.title,
            "body": snapshot.body,
            "bodyBytes": snapshot.bodyBytes,
            "plannedFor": snapshot.plannedFor.map { $0.timeIntervalSince1970 } ?? NSNull(),
            "variantLabel": snapshot.variantLabel ?? NSNull(),
            "evidenceRefs": snapshot.evidenceRefs ?? [],
            "contentHash": snapshot.contentHash,
            "diff": diffJSON(diff),
            "restoreAllowed": PromotionPostRevisionCore.canRestore(post: post) == nil,
        ]
    }

    static func restore(id: UUID, revisionID: UUID, confirm: Bool,
                        now: Date = Date()) -> [String: Any] {
        guard confirm else {
            return failure(PromotionPostRevisionCore.Failure.confirmRequired.rawValue)
        }
        let promotion = PromotionStore.shared
        guard let post = promotion.post(id: id) else {
            return failure(PromotionPostRevisionCore.Failure.postNotFound.rawValue)
        }
        let store = PromotionPostRevisionStore.shared
        guard let snapshot = store.snapshot(id: revisionID) else {
            return failure(PromotionPostRevisionCore.Failure.revisionNotFound.rawValue)
        }
        guard snapshot.postID == id,
              PromotionPostRevisionCore.validate(snapshot) == nil else {
            return failure(PromotionPostRevisionCore.Failure.invalidRevision.rawValue)
        }
        if let failureCode = PromotionPostRevisionCore.canRestore(post: post) {
            return failure(failureCode.rawValue)
        }
        // 恢复前先确认当前内容可快照（超限中止，零改动）且目标版本可应用。
        switch PromotionPostRevisionCore.snapshot(of: post, reason: .beforeRestore, now: now) {
        case .failure(let error):
            return failure(error.rawValue)
        case .success:
            break
        }
        switch PromotionPostRevisionCore.apply(snapshot, to: post, now: now) {
        case .failure(let error):
            return failure(error.rawValue)
        case .success:
            break
        }
        let diff = PromotionPostRevisionCore.diff(post: post, snapshot: snapshot)
        guard store.capture(post, reason: .beforeRestore, now: now) != nil else {
            return failure(PromotionPostRevisionCore.Failure.writeFailed.rawValue)
        }
        guard promotion.restoreEditorialFields(id: id, snapshot: snapshot, now: now) else {
            return failure(PromotionPostRevisionCore.Failure.restoreFailed.rawValue)
        }
        if let restored = promotion.post(id: id) {
            _ = store.capture(restored, reason: .restore, now: now)
        }
        return [
            "ok": true,
            "postID": id.uuidString,
            "revisionID": revisionID.uuidString,
            "restoredAt": now.timeIntervalSince1970,
            "fields": diff.changedFields,
        ]
    }

    static func clear(id: UUID, confirm: Bool) -> [String: Any] {
        guard confirm else {
            return failure(PromotionPostRevisionCore.Failure.confirmRequired.rawValue)
        }
        guard PromotionStore.shared.post(id: id) != nil else {
            return failure(PromotionPostRevisionCore.Failure.postNotFound.rawValue)
        }
        let removed = PromotionPostRevisionStore.shared.removeAll(for: id)
        return ["ok": true, "postID": id.uuidString, "removed": removed]
    }

    private static func diffJSON(_ diff: PromotionPostRevisionCore.Diff) -> [String: Any] {
        [
            "changedFields": diff.changedFields,
            "titleChanged": diff.titleChanged,
            "bodyChanged": diff.bodyChanged,
            "plannedForChanged": diff.plannedForChanged,
            "variantLabelChanged": diff.variantLabelChanged,
            "evidenceChanged": diff.evidenceChanged,
            "bodyCharDelta": diff.bodyCharDelta,
            "evidenceAdded": diff.evidenceAdded,
            "evidenceRemoved": diff.evidenceRemoved,
            "identical": diff.identical,
        ]
    }
}
