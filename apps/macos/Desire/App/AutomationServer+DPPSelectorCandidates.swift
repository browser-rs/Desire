import Foundation

extension AutomationServer {
    /// POST /dpp/studio/selector-candidates — read-only stable-attribute selector
    /// candidates for failing Studio targets (v0.9.44 F-15).
    ///
    /// Only scans the active tab's top-level document with the whitelist
    /// `data-testid/id/name/aria-label/role/type`; never reads values/text/HTML/URL
    /// query/cookie, never writes DOM/events/scroll/store, never applies/saves.
    /// Body: `{role?:string (hint only), hint?:missing|ambiguous|invalid|hidden}`.
    static func dppStudioSelectorCandidates(_ body: [String: Any]) async -> [String: Any] {
        func failure(_ code: String) -> [String: Any] {
            ["ok": false, "code": code, "error": "Error: \(code)"]
        }
        var hint: String?
        if let raw = body["hint"], !(raw is NSNull) {
            guard let value = raw as? String else { return failure("invalid-input") }
            hint = value
        }
        var role: String?
        if let raw = body["role"], !(raw is NSNull) {
            guard let value = raw as? String else { return failure("invalid-input") }
            role = value
        }
        do {
            let result = try await DPPSelectorCandidateService.scan(hint: hint, role: role)
            return result.bridgeJSON
        } catch let error as DPPSelectorCandidateService.ServiceError {
            return failure(error.code)
        } catch {
            return failure("preview-failed")
        }
    }
}
