import Foundation

extension AutomationServer {
    /// POST /dpp/studio/repair/suggest — read-only repair suggestions with zero
    /// store/page/network writes. Same payload as `/dpp/studio/validate`.
    static func dppStudioRepairSuggest(_ body: [String: Any]) -> [String: Any] {
        DPPStudioRepairService.suggest(payload: body)
    }

    /// POST /dpp/studio/repair/apply — in-memory safe draft patch + re-validation;
    /// accepts `suggestionID` plus the validate payload, never saves/installs.
    static func dppStudioRepairApply(_ body: [String: Any]) -> [String: Any] {
        guard let suggestionID = string(body, "suggestionID"), !suggestionID.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
        }
        return DPPStudioRepairService.apply(payload: body, suggestionID: suggestionID)
    }
}
