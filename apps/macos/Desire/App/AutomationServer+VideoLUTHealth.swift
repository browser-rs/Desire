import Foundation

extension AutomationServer {
    static func videoProjectLUTsHealthPayload(_ query: [String: String]) async -> [String: Any] {
        var target: [String: Any] = [:]
        if let session = query["session"] { target["session"] = session }
        if let file = query["file"] { target["file"] = file }
        guard let store = VideoEditorStore.resolve(target) else {
            return VideoLUTHealthService.failurePayload("no-session")
        }
        return await VideoLUTHealthService.healthPayload(store: store)
    }

    static func videoProjectLUTsPreviewPayload(_ body: [String: Any]) async -> [String: Any] {
        guard let folder = Self.string(body, "folder"), !folder.isEmpty else {
            return VideoLUTHealthService.failurePayload("invalid-input")
        }
        guard let store = VideoEditorStore.resolve(body) else {
            return VideoLUTHealthService.failurePayload("no-session")
        }
        return await VideoLUTHealthService.previewPayload(folder: folder, store: store)
    }

    static func videoProjectLUTsApplyPayload(_ body: [String: Any]) async -> [String: Any] {
        guard let raw = body["mappings"] as? [[String: Any]], !raw.isEmpty else {
            return VideoLUTHealthService.failurePayload("invalid-input")
        }
        var mappings: [(fromPath: String, newPath: String)] = []
        for item in raw {
            guard let from = Self.string(item, "fromPath"),
                  let new = Self.string(item, "newPath") else {
                return VideoLUTHealthService.failurePayload("invalid-input")
            }
            mappings.append((from, new))
        }
        guard let store = VideoEditorStore.resolve(body) else {
            return VideoLUTHealthService.failurePayload("no-session")
        }
        return await VideoLUTHealthService.applyPayload(mappings: mappings, store: store)
    }

    static func videoProjectLUTsClearPayload(_ body: [String: Any]) async -> [String: Any] {
        guard let raw = body["paths"] as? [Any], !raw.isEmpty else {
            return VideoLUTHealthService.failurePayload("invalid-input")
        }
        var paths: [String] = []
        for item in raw {
            guard let path = item as? String, !path.isEmpty else {
                return VideoLUTHealthService.failurePayload("invalid-input")
            }
            paths.append(path)
        }
        guard let store = VideoEditorStore.resolve(body) else {
            return VideoLUTHealthService.failurePayload("no-session")
        }
        let confirm = (body["confirm"] as? Bool) ?? false
        return await VideoLUTHealthService.clear(paths: paths, confirm: confirm, store: store)
    }
}
