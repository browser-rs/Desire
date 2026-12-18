import Foundation

extension AutomationServer {
    static func imagePresetsExportPayload(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ImagePresetPackService.failure("invalid-input")
        }
        var sections: [String]?
        if let raw = body["sections"] {
            guard let list = raw as? [Any] else {
                return ImagePresetPackService.failure("invalid-input")
            }
            var out: [String] = []
            for item in list {
                guard let value = item as? String else {
                    return ImagePresetPackService.failure("invalid-input")
                }
                out.append(value)
            }
            sections = out
        }
        let overwrite = (body["overwrite"] as? Bool) ?? false
        return ImagePresetPackService.export(
            path: path, sections: sections, overwrite: overwrite)
    }

    static func imagePresetsPreviewPayload(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ImagePresetPackService.failure("invalid-input")
        }
        var policy: String?
        if let raw = body["conflictPolicy"] {
            guard let value = raw as? String else {
                return ImagePresetPackService.failure("invalid-input")
            }
            policy = value
        }
        return ImagePresetPackService.preview(path: path, conflictPolicy: policy)
    }

    static func imagePresetsApplyPayload(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ImagePresetPackService.failure("invalid-input")
        }
        var policy: String?
        if let raw = body["conflictPolicy"] {
            guard let value = raw as? String else {
                return ImagePresetPackService.failure("invalid-input")
            }
            policy = value
        }
        var expected: String?
        if let raw = body["expectedSHA256"] {
            guard let value = raw as? String else {
                return ImagePresetPackService.failure("invalid-input")
            }
            expected = value
        }
        return ImagePresetPackService.apply(
            path: path, conflictPolicy: policy,
            confirm: body["confirm"] as? Bool ?? false,
            expectedSHA256: expected)
    }
}
