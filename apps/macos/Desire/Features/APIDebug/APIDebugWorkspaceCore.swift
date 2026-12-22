import Foundation

/// Pure workspace snapshot codec for API debugger tabs: caps/duplicates,
/// drops stale saved-request references, repairs invalid protocol/section
/// combinations, and keeps old/missing keys tolerant.
nonisolated enum APIDebugWorkspaceCore {
    static let schemaVersion = 1
    static let maxTabs = 12

    static func snapshot(tabs: [APIDebugWorkspaceTab], activeTabID: UUID,
                         maxTabs: Int = maxTabs) -> APIDebugWorkspaceSnapshot {
        let limit = max(1, maxTabs)
        var seen = Set<UUID>()
        var persisted: [APIDebugPersistedTab] = []
        for tab in tabs where persisted.count < limit {
            guard seen.insert(tab.id).inserted else { continue }
            persisted.append(APIDebugPersistedTab(
                id: tab.id, request: tab.request, savedID: tab.savedID,
                baselineRequest: tab.baselineRequest, requestSection: tab.requestSection,
                responseSection: tab.responseSection, bodyViewMode: tab.bodyViewMode,
                createdAt: tab.createdAt))
        }
        let active = persisted.contains(where: { $0.id == activeTabID })
            ? activeTabID
            : persisted.first?.id
        return APIDebugWorkspaceSnapshot(version: schemaVersion,
                                         activeTabID: active,
                                         tabs: persisted)
    }

    /// Returns nil when the snapshot is from a future schema or has no tabs.
    static func restore(_ snapshot: APIDebugWorkspaceSnapshot,
                        validSavedIDs: Set<UUID>? = nil,
                        maxTabs: Int = maxTabs) -> (tabs: [APIDebugWorkspaceTab], activeTabID: UUID)? {
        guard snapshot.version <= schemaVersion else { return nil }
        let limit = max(1, maxTabs)
        var seen = Set<UUID>()
        var restored: [APIDebugWorkspaceTab] = []
        for stored in snapshot.tabs where restored.count < limit {
            guard seen.insert(stored.id).inserted else { continue }
            var tab = APIDebugWorkspaceTab(
                id: stored.id, request: stored.request, savedID: stored.savedID,
                baselineRequest: stored.baselineRequest, createdAt: stored.createdAt)
            if let validSavedIDs, let savedID = stored.savedID,
               !validSavedIDs.contains(savedID) {
                tab.savedID = nil
                tab.baselineRequest = nil
            } else if stored.savedID == nil {
                tab.baselineRequest = nil
            }
            tab.requestSection = repairedRequestSection(stored.requestSection,
                                                        request: stored.request)
            tab.responseSection = stored.responseSection
            tab.bodyViewMode = stored.bodyViewMode
            restored.append(tab)
        }
        guard let first = restored.first else { return nil }
        let active = restored.contains(where: { $0.id == snapshot.activeTabID })
            ? (snapshot.activeTabID ?? first.id)
            : first.id
        return (restored, active)
    }

    static func repairedRequestSection(_ section: APIDebugRequestSection,
                                       request: APIDebugRequest) -> APIDebugRequestSection {
        if section == .body, request.protocolKind != .http {
            return request.protocolKind == .websocket ? .headers : .params
        }
        return section
    }
}
