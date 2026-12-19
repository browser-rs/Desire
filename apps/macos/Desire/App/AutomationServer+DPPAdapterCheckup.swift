import Foundation

extension AutomationServer {
    private static func checkupFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    static func dppSelectorHealthDiffPayload(_ query: [String: String]) -> [String: Any] {
        let name = (query["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return checkupFailure("invalid-input") }
        var baselineID: UUID?
        if let raw = query["baseline"], !raw.isEmpty {
            guard let id = UUID(uuidString: raw) else { return checkupFailure("invalid-input") }
            baselineID = id
        }
        var currentID: UUID?
        if let raw = query["current"], !raw.isEmpty {
            guard let id = UUID(uuidString: raw) else { return checkupFailure("invalid-input") }
            currentID = id
        }
        return DPPAdapterCheckupService.diffPayload(
            name: name, baselineID: baselineID, currentID: currentID,
            store: DPPSelectorHealthStore.shared, adapters: DPPAdapterStore.shared)
    }

    static func dppAdapterCheckupExport(_ body: [String: Any]) -> [String: Any] {
        guard let name = string(body, "name"),
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let directory = string(body, "directory"), !directory.isEmpty else {
            return checkupFailure("invalid-input")
        }
        var baselineID: UUID?
        if let raw = string(body, "baselineID"), !raw.isEmpty {
            guard let id = UUID(uuidString: raw) else { return checkupFailure("invalid-input") }
            baselineID = id
        }
        var currentID: UUID?
        if let raw = string(body, "currentID"), !raw.isEmpty {
            guard let id = UUID(uuidString: raw) else { return checkupFailure("invalid-input") }
            currentID = id
        }
        switch DPPAdapterCheckupService.export(
            name: name, directory: directory, baselineID: baselineID,
            currentID: currentID, store: DPPSelectorHealthStore.shared,
            adapters: DPPAdapterStore.shared) {
        case .failure(let failure):
            return checkupFailure(failure.rawValue)
        case .success(let receipt):
            return receipt.bridgeJSON
        }
    }

    static func dppAdapterCheckupVerify(_ body: [String: Any]) -> [String: Any] {
        guard let path = string(body, "path"), !path.isEmpty else {
            return checkupFailure("invalid-input")
        }
        return DPPAdapterCheckupService.verifyPayload(path: path)
    }
}
