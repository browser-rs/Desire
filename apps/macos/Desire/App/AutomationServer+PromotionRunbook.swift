import Foundation

/// Runbook 自定义步骤/备注/手动完成记录桥处理器（v0.9.46 P-19）。
/// 所有写操作走 `PromotionStore`（校验 `PromotionRunbookEditCore` + 一次持久化）；
/// 失败统一 `{ok:false, code, error:"Error: <code>"}`；不触发发布/回复/通知。
extension AutomationServer {
    private static func runbookFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    private static func runbookUUID(_ raw: String?) -> UUID? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return UUID(uuidString: trimmed)
    }

    private static func runbookStepJSON(_ step: PromotionRunbookStep,
                                        campaign: PromotionCampaign,
                                        posts: [PromotionPost]) -> [String: Any] {
        let auto = PromotionRunbook.isSatisfied(
            step, campaignID: campaign.id, posts: posts)
        let complete = PromotionRunbook.isComplete(
            step, campaignID: campaign.id, posts: posts)
        let dueAt: Any = campaign.startsAt.map {
            ISO.string(from: PromotionRunbook.date(for: step, start: $0))
        } ?? NSNull()
        var out: [String: Any] = [
            "id": step.id.uuidString,
            "offsetDays": step.offsetDays,
            "title": step.title,
            "kind": step.kind.rawValue,
            "platform": step.platform,
            "capability": step.capability ?? NSNull(),
            "isDone": step.isDone,
            "doneAt": step.doneAt.map { ISO.string(from: $0) } ?? NSNull(),
            "note": step.note,
            "autoSatisfied": auto,
            "complete": complete,
            "dueAt": dueAt,
        ]
        out["dueAt"] = dueAt
        return out
    }

    private static func runbookStepsJSON(_ campaign: PromotionCampaign,
                                         posts: [PromotionPost]) -> [[String: Any]] {
        (campaign.runbook ?? []).map {
            runbookStepJSON($0, campaign: campaign, posts: posts)
        }
    }

    private static func runbookProgressJSON(_ campaign: PromotionCampaign,
                                            posts: [PromotionPost]) -> [String: Any] {
        let progress = PromotionRunbook.progress(
            steps: campaign.runbook ?? [], campaignID: campaign.id, posts: posts)
        return ["done": progress.done, "total": progress.total]
    }

    static func promotionRunbookGet(_ query: [String: String]) -> [String: Any] {
        guard let id = runbookUUID(query["campaignID"]) else {
            return runbookFailure("invalid-input")
        }
        guard let campaign = PromotionStore.shared.campaigns.first(where: { $0.id == id }) else {
            return runbookFailure("not-found")
        }
        let posts = PromotionStore.shared.posts
        return [
            "ok": true,
            "campaignID": campaign.id.uuidString,
            "updatedAt": ISO.string(from: campaign.updatedAt),
            "steps": runbookStepsJSON(campaign, posts: posts),
            "progress": runbookProgressJSON(campaign, posts: posts),
        ]
    }

    private static func runbookParseKind(_ raw: Any?) -> Result<PromotionRunbookStep.Kind?, PromotionRunbookEditCore.Failure> {
        guard let raw, !(raw is NSNull) else { return .success(nil) }
        guard let text = raw as? String else { return .failure(.invalidInput) }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let kind = PromotionRunbookStep.Kind.allCases.first(where: {
            $0.rawValue.lowercased() == trimmed
        }) else {
            return .failure(.invalidKind)
        }
        return .success(kind)
    }

    private static func runbookParseOffset(_ raw: Any?) -> Result<Int?, PromotionRunbookEditCore.Failure> {
        guard let raw, !(raw is NSNull) else { return .success(nil) }
        if let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            let value = number.doubleValue
            guard value.isFinite, value == value.rounded(),
                  abs(value) <= 1_000_000_000 else { return .failure(.invalidOffset) }
            return .success(Int(value))
        }
        if let text = raw as? String, let value = Int(text) {
            return .success(value)
        }
        return .failure(.invalidOffset)
    }

    private static func runbookParseString(_ raw: Any?, default fallback: String) -> Result<String, PromotionRunbookEditCore.Failure> {
        guard let raw, !(raw is NSNull) else { return .success(fallback) }
        guard let text = raw as? String else { return .failure(.invalidInput) }
        return .success(text)
    }

    private static func runbookParseOptionalString(_ raw: Any?) -> Result<String?, PromotionRunbookEditCore.Failure> {
        guard let raw, !(raw is NSNull) else { return .success(nil) }
        guard let text = raw as? String else { return .failure(.invalidInput) }
        return .success(text)
    }

    /// POST /promotion/runbook/step/add
    static func promotionRunbookAdd(_ body: [String: Any]) -> [String: Any] {
        guard let campaignID = runbookUUID(string(body, "campaignID")),
              let title = body["title"] as? String else {
            return runbookFailure("invalid-input")
        }
        let offset: Int
        switch runbookParseOffset(body["offsetDays"]) {
        case .failure(let failure): return runbookFailure(failure.rawValue)
        case .success(let value): offset = value ?? 0
        }
        let kind: PromotionRunbookStep.Kind
        switch runbookParseKind(body["kind"]) {
        case .failure(let failure): return runbookFailure(failure.rawValue)
        case .success(let value): kind = value ?? .prepare
        }
        let platform: String
        switch runbookParseString(body["platform"], default: "") {
        case .failure(let failure): return runbookFailure(failure.rawValue)
        case .success(let value): platform = value
        }
        let capability: String?
        switch runbookParseOptionalString(body["capability"]) {
        case .failure(let failure): return runbookFailure(failure.rawValue)
        case .success(let value): capability = value
        }
        let note: String
        switch runbookParseString(body["note"], default: "") {
        case .failure(let failure): return runbookFailure(failure.rawValue)
        case .success(let value): note = value
        }
        let result = PromotionStore.shared.addRunbookStep(
            campaignID, title: title, offsetDays: offset, kind: kind,
            platform: platform, capability: capability, note: note)
        switch result {
        case .failure(let failure):
            return runbookFailure(failure.rawValue)
        case .success(let step):
            guard let campaign = PromotionStore.shared.campaigns.first(where: { $0.id == campaignID }) else {
                return runbookFailure("not-found")
            }
            let posts = PromotionStore.shared.posts
            return [
                "ok": true,
                "step": runbookStepJSON(step, campaign: campaign, posts: posts),
                "progress": runbookProgressJSON(campaign, posts: posts),
            ]
        }
    }

    /// POST /promotion/runbook/step/update
    static func promotionRunbookUpdate(_ body: [String: Any]) -> [String: Any] {
        guard let campaignID = runbookUUID(string(body, "campaignID")),
              let stepID = runbookUUID(string(body, "stepID")) else {
            return runbookFailure("invalid-input")
        }
        var patch = PromotionRunbookEditCore.Patch()
        if let raw = body["title"] {
            guard let title = raw as? String else { return runbookFailure("invalid-input") }
            patch.title = title
        }
        if let raw = body["offsetDays"], !(raw is NSNull) {
            switch runbookParseOffset(raw) {
            case .failure(let failure): return runbookFailure(failure.rawValue)
            case .success(let value):
                guard let value else { return runbookFailure("invalid-input") }
                patch.offsetDays = value
            }
        }
        if body["kind"] != nil, !(body["kind"] is NSNull) {
            guard let raw = body["kind"] as? String else {
                return runbookFailure("invalid-input")
            }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let kind = PromotionRunbookStep.Kind.allCases.first(where: {
                $0.rawValue.lowercased() == trimmed
            }) else {
                return runbookFailure(PromotionRunbookEditCore.Failure.invalidKind.rawValue)
            }
            patch.kind = kind
        }
        if let raw = body["platform"] {
            guard let text = raw as? String else { return runbookFailure("invalid-input") }
            patch.platform = text
        }
        if let raw = body["capability"] {
            guard let text = raw as? String else { return runbookFailure("invalid-input") }
            patch.capability = text
        }
        if let raw = body["note"] {
            guard let text = raw as? String else { return runbookFailure("invalid-input") }
            patch.note = text
        }
        switch PromotionStore.shared.updateRunbookStep(campaignID, stepID: stepID, patch: patch) {
        case .failure(let failure):
            return runbookFailure(failure.rawValue)
        case .success(let step):
            guard let campaign = PromotionStore.shared.campaigns.first(where: { $0.id == campaignID }) else {
                return runbookFailure("not-found")
            }
            let posts = PromotionStore.shared.posts
            return [
                "ok": true,
                "step": runbookStepJSON(step, campaign: campaign, posts: posts),
                "progress": runbookProgressJSON(campaign, posts: posts),
            ]
        }
    }

    /// POST /promotion/runbook/step/remove
    static func promotionRunbookRemove(_ body: [String: Any]) -> [String: Any] {
        guard let campaignID = runbookUUID(string(body, "campaignID")),
              let stepID = runbookUUID(string(body, "stepID")) else {
            return runbookFailure("invalid-input")
        }
        switch PromotionStore.shared.removeRunbookStep(campaignID, stepID: stepID) {
        case .failure(let failure):
            return runbookFailure(failure.rawValue)
        case .success(let campaign):
            let posts = PromotionStore.shared.posts
            return [
                "ok": true,
                "removedStepID": stepID.uuidString,
                "steps": runbookStepsJSON(campaign, posts: posts),
                "progress": runbookProgressJSON(campaign, posts: posts),
            ]
        }
    }

    /// POST /promotion/runbook/step/move
    static func promotionRunbookMove(_ body: [String: Any]) -> [String: Any] {
        guard let campaignID = runbookUUID(string(body, "campaignID")),
              let stepID = runbookUUID(string(body, "stepID")),
              let rawDirection = body["direction"] as? String else {
            return runbookFailure("invalid-input")
        }
        let direction: PromotionRunbookEditCore.MoveDirection
        switch rawDirection.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "up": direction = .up
        case "down": direction = .down
        default: return runbookFailure("invalid-input")
        }
        switch PromotionStore.shared.moveRunbookStep(campaignID, stepID: stepID, direction: direction) {
        case .failure(let failure):
            return runbookFailure(failure.rawValue)
        case .success(let campaign):
            let posts = PromotionStore.shared.posts
            return [
                "ok": true,
                "steps": runbookStepsJSON(campaign, posts: posts),
                "progress": runbookProgressJSON(campaign, posts: posts),
            ]
        }
    }

    /// POST /promotion/runbook/step/mark
    static func promotionRunbookMark(_ body: [String: Any]) -> [String: Any] {
        guard let campaignID = runbookUUID(string(body, "campaignID")),
              let stepID = runbookUUID(string(body, "stepID")),
              let done = body["done"] as? Bool else {
            return runbookFailure("invalid-input")
        }
        switch PromotionStore.shared.markRunbookStepChecked(
            campaignID, stepID: stepID, done: done) {
        case .failure(let failure):
            return runbookFailure(failure.rawValue)
        case .success(let step):
            guard let campaign = PromotionStore.shared.campaigns.first(where: { $0.id == campaignID }) else {
                return runbookFailure("not-found")
            }
            let posts = PromotionStore.shared.posts
            return [
                "ok": true,
                "step": runbookStepJSON(step, campaign: campaign, posts: posts),
                "progress": runbookProgressJSON(campaign, posts: posts),
            ]
        }
    }
}
