import Foundation

extension AutomationServer {
    static func officeMetadataInspect(_ body: [String: Any]) -> [String: Any] {
        guard let path = string(body, "path"), !path.isEmpty else {
            return ["ok": false, "code": "invalid-input",
                    "error": "Error: invalid-input",
                    "message": OfficeMetadataService.message(for: .invalidInput)]
        }
        return OfficeMetadataService.inspectPayload(path: path)
    }

    static func officeMetadataSanitize(_ body: [String: Any]) -> [String: Any] {
        guard let path = string(body, "path"), !path.isEmpty,
              let output = string(body, "output"), !output.isEmpty else {
            return ["ok": false, "code": "invalid-input",
                    "error": "Error: invalid-input",
                    "message": OfficeMetadataService.message(for: .invalidInput)]
        }
        let options = OfficeMetadataCore.SanitizeOptions(
            keepTitle: (body["keepTitle"] as? Bool) ?? true,
            keepSubject: (body["keepSubject"] as? Bool) ?? true)
        let overwrite = (body["overwrite"] as? Bool) ?? false
        return OfficeMetadataService.sanitizePayload(
            path: path, output: output, overwrite: overwrite, options: options)
    }
}
