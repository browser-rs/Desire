import CryptoKit
import Foundation

/// 书签跨站重定向批量更新计划（v0.9.48 B-18，Foundation-only 进 harness）。
/// 只生成计划/校验/哈希；实际书签树写入与一步撤销在 `BookmarkStore`。
nonisolated enum BookmarkRedirectPlanCore {
    static let maxPlanEntries = 200
    static let maxURLLength = 2048

    struct Leaf: Equatable, Sendable {
        var id: UUID
        var title: String
        var url: String
    }

    struct Entry: Equatable, Sendable {
        var id: UUID
        var title: String
        var oldURL: String
        var destination: String
    }

    enum Classification: String, Equatable, Sendable {
        case updatable
        case alreadyUpdated
        case stale
        case invalidDestination
        case loop
        case duplicateDestination
    }

    struct PlanItem: Identifiable, Equatable, Sendable {
        var id: UUID
        var title: String
        var oldURL: String
        var destination: String
        var classification: Classification
        var selectable: Bool
    }

    struct Plan: Equatable, Sendable {
        var planID: String
        var items: [PlanItem]
        var selectableIDs: Set<UUID>
        var defaultSelectedIDs: Set<UUID>

        var counts: [String: Int] {
            var out: [String: Int] = [:]
            for item in items { out[item.classification.rawValue, default: 0] += 1 }
            return out
        }
    }

    enum ApplyError: Error, Equatable, Sendable {
        case invalidSelection
        case stalePlan
        case planHashMismatch
        case confirmRequired
        case noUpdates
        case tooMany

        var code: String {
            switch self {
            case .invalidSelection: return "invalid-selection"
            case .stalePlan: return "stale-plan"
            case .planHashMismatch: return "plan-hash-mismatch"
            case .confirmRequired: return "confirm-required"
            case .noUpdates: return "no-updates"
            case .tooMany: return "too-many-redirects"
            }
        }
    }

    enum UndoError: Error, Equatable, Sendable {
        case noUndo
        case conflict([UUID])

        var code: String {
            switch self {
            case .noUndo: return "no-undo"
            case .conflict: return "undo-conflict"
            }
        }
    }

    static func validDestination(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= maxURLLength else { return false }
        guard !text.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else { return false }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }

    static func planID(for items: [PlanItem]) -> String {
        let canonical = items
            .map { "\($0.id.uuidString)|\($0.oldURL)|\($0.destination)" }
            .sorted()
            .joined(separator: "\n")
        let digest = SHA256.hash(data: Data(canonical.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func makePlan(bookmarks: [Leaf], entries: [Entry]) -> Result<Plan, ApplyError> {
        guard entries.count <= maxPlanEntries else { return .failure(.tooMany) }
        let byID = Dictionary(uniqueKeysWithValues: bookmarks.map { ($0.id, $0) })
        var items: [PlanItem] = []
        for entry in entries {
            let current = byID[entry.id]
            let classification: Classification
            if let current {
                if entry.destination == entry.oldURL {
                    classification = .loop
                } else if current.url == entry.destination {
                    classification = .alreadyUpdated
                } else if current.url != entry.oldURL {
                    classification = .stale
                } else if !validDestination(entry.destination) {
                    classification = .invalidDestination
                } else {
                    classification = .updatable
                }
            } else {
                classification = .stale
            }
            items.append(PlanItem(id: entry.id, title: entry.title,
                                  oldURL: entry.oldURL, destination: entry.destination,
                                  classification: classification,
                                  selectable: classification == .updatable))
        }
        // Destination conflicts: existing bookmark another than self already points there,
        // or multiple candidates map to the same destination.
        var destCounts: [String: Int] = [:]
        for item in items where item.classification == .updatable {
            destCounts[item.destination, default: 0] += 1
        }
        let existingURLs = Set(bookmarks.map(\.url))
        for idx in items.indices where items[idx].classification == .updatable {
            let item = items[idx]
            let otherExisting = existingURLs.contains(item.destination)
                && bookmarks.contains(where: { $0.id != item.id && $0.url == item.destination })
            if destCounts[item.destination, default: 0] > 1 || otherExisting {
                items[idx].classification = .duplicateDestination
                items[idx].selectable = false
            }
        }
        let selectable = Set(items.filter(\.selectable).map(\.id))
        let plan = Plan(planID: planID(for: items), items: items,
                        selectableIDs: selectable, defaultSelectedIDs: selectable)
        return .success(plan)
    }

    /// 应用前整批校验（纯逻辑）：记录当前实际书签状态；任一冲突返回 nil。
    static func validatedUpdates(plan: Plan, planID providedID: String,
                                 selected: Set<UUID>, confirm: Bool,
                                 current: [Leaf]) -> Result<[(id: UUID, oldURL: String, newURL: String)], ApplyError> {
        guard confirm else { return .failure(.confirmRequired) }
        guard !selected.isEmpty else { return .failure(.noUpdates) }
        guard plan.planID == providedID else { return .failure(.planHashMismatch) }
        guard selected.isSubset(of: plan.selectableIDs) else { return .failure(.invalidSelection) }
        let currentByID = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
        var updates: [(UUID, String, String)] = []
        for item in plan.items where selected.contains(item.id) {
            guard let live = currentByID[item.id], live.url == item.oldURL else {
                return .failure(.stalePlan)
            }
            updates.append((item.id, item.oldURL, item.destination))
        }
        guard !updates.isEmpty else { return .failure(.noUpdates) }
        return .success(updates.map { (id: $0.0, oldURL: $0.1, newURL: $0.2) })
    }

    /// 一步撤销前整批校验：所有被更新的书签仍存在且当前 URL == 更新后的 URL。
    static func validatedUndo(updates: [(id: UUID, oldURL: String, newURL: String)],
                              current: [Leaf]) -> Result<[(id: UUID, oldURL: String, newURL: String)], UndoError> {
        let byID = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
        var conflicts: [UUID] = []
        for update in updates {
            guard let live = byID[update.id], live.url == update.newURL else {
                conflicts.append(update.id)
                continue
            }
        }
        if !conflicts.isEmpty { return .failure(.conflict(conflicts)) }
        return .success(updates)
    }
}
