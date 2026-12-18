import Foundation

/// 运营发布节奏护栏服务（v0.9.41 P-13）。
///
/// 只读预览/本机策略读写/给 PublicationStore 的同步闸门；不发布、不改账号/同步数据。
@MainActor
enum PromotionCadenceService {
    struct AccountStatus {
        var policy: PromotionCadenceCore.Policy?
        var evaluation: PromotionCadenceCore.Evaluation
        var configUnreadable: Bool
        var configured: Bool { policy != nil }
    }

    static func failure(_ code: String, reason: String? = nil) -> [String: Any] {
        var out: [String: Any] = ["ok": false, "code": code,
                                  "error": "Error: \(code)",
                                  "message": message(for: code, reason: reason)]
        if let reason { out["reason"] = reason }
        return out
    }

    static func message(for code: String, reason: String? = nil) -> String {
        if code == "invalid-cadence-policy", let reason {
            switch reason {
            case "max-per-24-out-of-range":
                return String(localized: "Max per 24 hours must be 1–50.")
            case "max-per-7-out-of-range":
                return String(localized: "Max per 7 days must be 1–200.")
            case "max-per-7-below-max-24":
                return String(localized: "The 7-day limit must be at least the 24-hour limit.")
            case "min-interval-out-of-range":
                return String(localized: "Minimum interval must be 0–1440 minutes.")
            default:
                return String(localized: "Invalid cadence policy.")
            }
        }
        switch code {
        case "account-not-found": return String(localized: "Account not found.")
        case "confirm-required": return String(localized: "Confirmation is required.")
        case "cadence-config-unreadable":
            return String(localized: "The cadence configuration is unreadable. Reset it to continue.")
        case "write-failed": return String(localized: "Could not save the cadence policy.")
        case "cadence-daily-limit":
            return String(localized: "Daily publishing limit reached in the past 24 hours.")
        case "cadence-weekly-limit":
            return String(localized: "Weekly publishing limit reached in the past 7 days.")
        case "cadence-interval":
            return String(localized: "Minimum interval between publications has not elapsed.")
        case "invalid-input":
            return String(localized: "Invalid cadence input.")
        case "account-id-required":
            return String(localized: "Account ID is required.")
        default: return code
        }
    }

    private static func attemptFacts() -> [PromotionCadenceCore.AttemptFact] {
        PromotionPublicationStore.shared.attempts.map { attempt in
            PromotionCadenceCore.AttemptFact(
                accountID: attempt.accountID,
                state: attempt.state.rawValue,
                submittedAt: attempt.submittedAt,
                createdAt: attempt.createdAt,
                updatedAt: attempt.updatedAt)
        }
    }

    static func status(accountID: UUID, now: Date = Date()) -> AccountStatus {
        let store = PromotionCadenceStore.shared
        let facts = attemptFacts()
        let policy = store.policy(for: accountID)
        var evaluation: PromotionCadenceCore.Evaluation
        if store.configUnreadable {
            var base = PromotionCadenceCore.evaluate(policy: nil, facts: facts, accountID: accountID, now: now)
            base.allowed = false
            base.blockedBy = ["cadence-config-unreadable"]
            base.nextAllowedAt = nil
            evaluation = base
        } else {
            evaluation = PromotionCadenceCore.evaluate(
                policy: policy, facts: facts, accountID: accountID, now: now)
        }
        return AccountStatus(policy: policy, evaluation: evaluation,
                             configUnreadable: store.configUnreadable)
    }

    private static func payload(accountID: UUID, status: AccountStatus, now: Date) -> [String: Any] {
        let ev = status.evaluation
        var usage: [String: Any] = [
            "used24h": ev.used24h,
            "used7d": ev.used7d,
            "blockedBy": ev.blockedBy,
        ]
        if let value = ev.remaining24h { usage["remaining24h"] = value }
        if let value = ev.remaining7d { usage["remaining7d"] = value }
        if let value = ev.lastSubmittedAt {
            usage["lastSubmittedAt"] = value.timeIntervalSince1970
            usage["lastSubmittedAtISO"] = ISO.string(from: value)
        }
        if let value = ev.nextAllowedAt {
            usage["nextAllowedAt"] = value.timeIntervalSince1970
            usage["nextAllowedAtISO"] = ISO.string(from: value)
            usage["nextAllowedInSeconds"] = max(0, Int(value.timeIntervalSince(now).rounded(.up)))
        }
        var out: [String: Any] = [
            "ok": true,
            "accountID": accountID.uuidString,
            "configured": status.configured,
            "configUnreadable": status.configUnreadable,
            "allowed": ev.allowed,
            "usage": usage,
        ]
        if let code = ev.blockedBy.first { out["code"] = code }
        if let policy = status.policy {
            var row: [String: Any] = [
                "maxPer24Hours": policy.maxPer24Hours,
                "maxPer7Days": policy.maxPer7Days,
                "minIntervalMinutes": policy.minIntervalMinutes,
            ]
            if let updated = policy.updatedAt {
                row["updatedAt"] = updated.timeIntervalSince1970
                row["updatedAtISO"] = ISO.string(from: updated)
            }
            out["policy"] = row
        }
        return out
    }

    static func preview(accountID: UUID, now: Date = Date()) -> [String: Any] {
        guard PromotionStore.shared.accounts.contains(where: { $0.id == accountID }) else {
            return failure("account-not-found")
        }
        return payload(accountID: accountID, status: status(accountID: accountID, now: now), now: now)
    }

    static func set(accountID: UUID, maxPer24Hours: Int, maxPer7Days: Int,
                    minIntervalMinutes: Int, now: Date = Date()) -> [String: Any] {
        guard PromotionStore.shared.accounts.contains(where: { $0.id == accountID }) else {
            return failure("account-not-found")
        }
        let store = PromotionCadenceStore.shared
        let policy = PromotionCadenceCore.Policy(
            maxPer24Hours: maxPer24Hours, maxPer7Days: maxPer7Days,
            minIntervalMinutes: minIntervalMinutes, updatedAt: now)
        if let reason = PromotionCadenceCore.validate(policy) {
            return failure("invalid-cadence-policy", reason: reason)
        }
        switch store.set(policy, for: accountID) {
        case .success:
            return preview(accountID: accountID, now: now)
        case .failure(let error):
            return failure(error.rawValue)
        }
    }

    static func clear(accountID: UUID, now: Date = Date()) -> [String: Any] {
        guard PromotionStore.shared.accounts.contains(where: { $0.id == accountID }) else {
            return failure("account-not-found")
        }
        switch PromotionCadenceStore.shared.clear(accountID: accountID) {
        case .success:
            return preview(accountID: accountID, now: now)
        case .failure(let error):
            return failure(error.rawValue)
        }
    }

    static func resetConfig(confirm: Bool, accountID: UUID? = nil, now: Date = Date()) -> [String: Any] {
        guard confirm else { return failure("confirm-required") }
        switch PromotionCadenceStore.shared.resetConfig() {
        case .success:
            if let accountID, PromotionStore.shared.accounts.contains(where: { $0.id == accountID }) {
                var out = preview(accountID: accountID, now: now)
                if out["ok"] as? Bool == true { out["reset"] = true }
                return out
            }
            return ["ok": true, "reset": true]
        case .failure(let error):
            return failure(error.rawValue)
        }
    }

    /// 发布创建/审批前置闸门；nil = 允许。
    static func block(accountID: UUID, now: Date = Date()) -> (code: String, payload: [String: Any])? {
        let status = status(accountID: accountID, now: now)
        guard !status.evaluation.allowed, let code = status.evaluation.blockedBy.first else {
            return nil
        }
        return (code, payload(accountID: accountID, status: status, now: now))
    }
}
