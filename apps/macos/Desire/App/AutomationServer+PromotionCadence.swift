import CoreFoundation
import Foundation

extension AutomationServer {
    static func promotionCadenceState(_ query: [String: String]) -> [String: Any] {
        guard let raw = query["accountID"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return PromotionCadenceService.failure("account-id-required")
        }
        guard let accountID = UUID(uuidString: raw) else {
            return PromotionCadenceService.failure("invalid-input")
        }
        return PromotionCadenceService.preview(accountID: accountID)
    }

    private static func cadenceInteger(_ body: [String: Any], _ key: String) -> Int? {
        guard let raw = body[key] else { return nil }
        if let number = raw as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
            return nil
        }
        if let value = raw as? Int { return value }
        if let value = raw as? Double, value.isFinite, value.rounded() == value,
           abs(value) < 1_000_000_000 {
            return Int(value)
        }
        return nil
    }

    static func promotionCadenceAction(_ body: [String: Any]) -> [String: Any] {
        let action = string(body, "action")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var accountID: UUID?
        if body["accountID"] != nil {
            guard let raw = string(body, "accountID")?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let id = UUID(uuidString: raw) else {
                return PromotionCadenceService.failure("invalid-input")
            }
            accountID = id
        }
        switch action {
        case "set":
            guard let accountID,
                  let max24 = cadenceInteger(body, "maxPer24Hours"),
                  let max7 = cadenceInteger(body, "maxPer7Days"),
                  let interval = cadenceInteger(body, "minIntervalMinutes") else {
                return PromotionCadenceService.failure("invalid-input")
            }
            return PromotionCadenceService.set(accountID: accountID, maxPer24Hours: max24,
                                               maxPer7Days: max7, minIntervalMinutes: interval)
        case "clear":
            guard let accountID else { return PromotionCadenceService.failure("invalid-input") }
            return PromotionCadenceService.clear(accountID: accountID)
        case "reset-config":
            let confirm = (body["confirm"] as? Bool) ?? false
            return PromotionCadenceService.resetConfig(confirm: confirm, accountID: accountID)
        default:
            return PromotionCadenceService.failure("invalid-input")
        }
    }
}
