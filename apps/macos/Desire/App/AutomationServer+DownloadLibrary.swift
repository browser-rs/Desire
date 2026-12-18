import Foundation

extension AutomationServer {
    static func downloadLibraryPreviewPayload(_ body: [String: Any]) async -> [String: Any] {
        guard let folder = Self.string(body, "folder"), !folder.isEmpty else {
            return DownloadLibraryService.failurePayload("invalid-input")
        }
        guard let store = DownloadStore.live else {
            return DownloadLibraryService.failurePayload("store-unavailable")
        }
        return await DownloadLibraryService.previewPayload(folder: folder, store: store)
    }

    static func downloadLibraryApplyPayload(_ body: [String: Any]) async -> [String: Any] {
        guard let raw = body["mappings"] as? [[String: Any]], !raw.isEmpty else {
            return DownloadLibraryService.failurePayload("invalid-input")
        }
        var mappings: [(id: UUID, path: String)] = []
        for item in raw {
            guard let idText = Self.string(item, "id"),
                  let id = UUID(uuidString: idText),
                  let path = Self.string(item, "path"), !path.isEmpty else {
                return DownloadLibraryService.failurePayload("invalid-input")
            }
            mappings.append((id, path))
        }
        guard let store = DownloadStore.live else {
            return DownloadLibraryService.failurePayload("store-unavailable")
        }
        return await DownloadLibraryService.applyPayload(mappings: mappings, store: store)
    }

    static func downloadLibraryClearPayload(_ body: [String: Any]) -> [String: Any] {
        guard (body["confirm"] as? Bool) == true else {
            return DownloadLibraryService.failurePayload("confirm-required")
        }
        var ids: [UUID]?
        if let raw = body["ids"] {
            guard let list = raw as? [Any] else {
                return DownloadLibraryService.failurePayload("invalid-input")
            }
            var parsed: [UUID] = []
            for item in list {
                guard let text = item as? String,
                      let id = UUID(uuidString: text) else {
                    return DownloadLibraryService.failurePayload("invalid-input")
                }
                parsed.append(id)
            }
            ids = parsed
        }
        guard let store = DownloadStore.live else {
            return DownloadLibraryService.failurePayload("store-unavailable")
        }
        return DownloadLibraryService.clearPayload(ids: ids, confirm: true, store: store)
    }
}
