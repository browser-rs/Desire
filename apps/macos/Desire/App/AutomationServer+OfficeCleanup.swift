import Foundation

extension AutomationServer {
    static func officeCleanupPreview(_ body: [String: Any]) async -> [String: Any] {
        guard let path = string(body, "path"), !path.isEmpty else {
            return OfficeCleanupService.failurePayload(.invalidInput)
        }
        switch await OfficeCleanupService.preview(path: path) {
        case .success(let info): return info.bridgeJSON
        case .failure(let error): return OfficeCleanupService.failurePayload(error)
        }
    }

    static func officeCleanupApply(_ body: [String: Any]) async -> [String: Any] {
        guard let path = string(body, "path"), !path.isEmpty,
              let output = string(body, "output"), !output.isEmpty else {
            return OfficeCleanupService.failurePayload(.invalidInput)
        }
        var mode: OfficeCleanupCore.RevisionsMode?
        if let rawMode = string(body, "revisionsMode") {
            guard let parsed = OfficeCleanupCore.RevisionsMode(rawValue: rawMode) else {
                return OfficeCleanupService.failurePayload(.invalidInput)
            }
            mode = parsed
        }
        let options = OfficeCleanupCore.Options(
            removeComments: (body["removeComments"] as? Bool) ?? false,
            revisionsMode: mode,
            removeMacros: (body["removeMacros"] as? Bool) ?? false,
            removeModernComments: (body["removeModernComments"] as? Bool) ?? false)
        let overwrite = (body["overwrite"] as? Bool) ?? false
        switch await OfficeCleanupService.apply(
            path: path, output: output, options: options, overwrite: overwrite) {
        case .success(let receipt): return receipt.bridgeJSON
        case .failure(let error): return OfficeCleanupService.failurePayload(error)
        }
    }
}
