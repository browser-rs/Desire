import CoreFoundation
import Foundation

extension AutomationServer {
    private static func modelHealthFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    static func modelProfileHealthPayload() -> [String: Any] {
        guard let app = AppState.live else { return modelHealthFailure("store-unavailable") }
        return ModelProfileHealthService.payload(store: app.aiPreference)
    }

    static func modelProfileHealthCheck(_ body: [String: Any]) async -> [String: Any] {
        guard let app = AppState.live else { return modelHealthFailure("store-unavailable") }
        var profileIDs: [UUID]?
        if let raw = body["profileIDs"] {
            guard let strings = raw as? [String] else { return modelHealthFailure("invalid-input") }
            var ids: [UUID] = []
            for text in strings {
                guard let id = UUID(uuidString: text) else { return modelHealthFailure("invalid-input") }
                ids.append(id)
            }
            profileIDs = ids
        }
        var timeout: Double?
        if let raw = body["timeoutSeconds"] {
            guard let number = raw as? NSNumber,
                  CFGetTypeID(number) != CFBooleanGetTypeID() else {
                return modelHealthFailure("invalid-input")
            }
            timeout = number.doubleValue
            guard timeout?.isFinite == true else { return modelHealthFailure("invalid-input") }
        }
        return await ModelProfileHealthService.check(
            profileIDs: profileIDs, timeoutRaw: timeout, store: app.aiPreference)
    }
}
