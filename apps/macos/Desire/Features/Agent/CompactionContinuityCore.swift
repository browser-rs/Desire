import Foundation

/// 最近一次持久压缩的记录（v0.9.34 A-03，Foundation-only 进 harness）。
/// 只存元数据，不存原文/摘要正文/引文。
nonisolated struct CompactionRecord: Codable, Equatable, Sendable {
    var version: Int = 1
    var at: Date
    /// auto / manual / overflow
    var trigger: String
    var targetBudget: Int
    var beforeChars: Int
    var afterChars: Int
    var keptCount: Int
    var droppedCount: Int
    /// mechanical / semantic
    var digestSource: String
    var retentionCount: Int

    var bridgeJSON: [String: Any] {
        [
            "at": at.timeIntervalSince1970,
            "trigger": trigger,
            "targetBudget": targetBudget,
            "beforeChars": beforeChars,
            "afterChars": afterChars,
            "keptCount": keptCount,
            "droppedCount": droppedCount,
            "digestSource": digestSource,
            "retentionCount": retentionCount,
        ]
    }
}

nonisolated struct ArchiveStats: Equatable, Sendable {
    var count: Int
    var totalBytes: Int
    var oldestAt: Date?
    var newestAt: Date?

    var bridgeJSON: [String: Any] {
        [
            "count": count,
            "totalBytes": totalBytes,
            "oldestAt": oldestAt.map { $0.timeIntervalSince1970 as Any } ?? NSNull(),
            "newestAt": newestAt.map { $0.timeIntervalSince1970 as Any } ?? NSNull(),
        ]
    }
}

/// 压缩/归档连续性纯逻辑：压缩记录校验、归档统计、预算内恢复规划与摘要备注规则。
nonisolated enum CompactionContinuityCore {
    static let compactedHistoryMarker = "[compacted history]"
    static let defaultSafetyReserveFraction = 0.05

    enum RestoreMode: String, Codable, Equatable, Sendable {
        case fit, all
    }

    enum RestorePlanError: String, Error, Equatable, Sendable {
        case archiveEmpty = "archive-empty"
        case staleSelection = "stale-selection"
        case noRoom = "no-room"
        case restoreOverBudget = "restore-over-budget"

        var message: String {
            switch self {
            case .archiveEmpty:
                String(localized: "No archived turns for this conversation")
            case .staleSelection:
                String(localized: "Some selected archived turns are no longer available.")
            case .noRoom:
                String(localized: "There is no room in the current context budget to restore archived turns.")
            case .restoreOverBudget:
                String(localized: "Restoring these turns would exceed the current context budget. Confirm to restore anyway.")
            }
        }
    }

    struct RestorePlan: Equatable, Sendable {
        /// 已选消息 ID（按归档原始时间顺序）；空表示无可恢复（noRoom）。
        var selectedIDs: [UUID]
        /// 未选中的归档 ID，保持归档顺序。
        var remainingIDs: [UUID]
        /// 应用本次恢复后仍保留在归档中的条数。
        var remainingCount: Int
        var restoredCount: Int
        var omittedForBudget: Int
        var estimatedAddedChars: Int
        var estimatedTotalChars: Int
        var fitsBudget: Bool
        var noRoom: Bool
        var summaryNoteCount: Int
        var summaryNoteWillBeRemoved: Bool
        var archiveCount: Int

        var bridgeJSON: [String: Any] {
            [
                "selectedIDs": selectedIDs.map(\.uuidString),
                "remainingIDs": remainingIDs.map(\.uuidString),
                "remaining": remainingCount,
                "restoredCount": restoredCount,
                "omittedForBudget": omittedForBudget,
                "estimatedAddedChars": estimatedAddedChars,
                "estimatedTotalChars": estimatedTotalChars,
                "fitsBudget": fitsBudget,
                "noRoom": noRoom,
                "summaryNoteCount": summaryNoteCount,
                "summaryNoteWillBeRemoved": summaryNoteWillBeRemoved,
                "archiveCount": archiveCount,
            ]
        }
    }

    /// 与 `ContextCompaction.estimatedSentTotal` 同一字符口径（正文 + 工具调用参数/名）。
    static func messageChars(_ message: AgentMessage) -> Int {
        (message.content?.count ?? 0)
            + (message.toolCalls?.reduce(0) {
                $0 + $1.function.arguments.count + $1.function.name.count
            } ?? 0)
    }

    static func estimatedChars(_ messages: [AgentMessage]) -> Int {
        messages.reduce(0) { $0 + messageChars($1) }
    }

    static func safetyReserve(forBudget budgetChars: Int) -> Int {
        max(1_000, Int(Double(max(0, budgetChars)) * defaultSafetyReserveFraction))
    }

    static func isCompactionSummaryNote(_ message: AgentMessage) -> Bool {
        message.role == .system
            && (message.content ?? "").hasPrefix(compactedHistoryMarker)
    }

    static func summaryNoteCount(in live: [AgentMessage]) -> Int {
        live.filter(isCompactionSummaryNote).count
    }

    static func archiveStats(_ archived: [AgentMessage]) -> ArchiveStats {
        let bytes = (try? JSONEncoder().encode(archived))?.count ?? 0
        let dates = archived.map(\.createdAt)
        return ArchiveStats(count: archived.count, totalBytes: bytes,
                            oldestAt: dates.min(), newestAt: dates.max())
    }

    /// 排序规则与 AgentArchiveCore.restorePlan 一致：createdAt 升序，稳定保原顺序。
    static func orderedArchive(_ archived: [AgentMessage]) -> [AgentMessage] {
        archived.enumerated().sorted { lhs, rhs in
            if lhs.element.createdAt != rhs.element.createdAt {
                return lhs.element.createdAt < rhs.element.createdAt
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// 恢复规划：
    /// - `selectedIDs == nil` 时按 mode：`.fit` 从最新归档向旧取能装进可用余量的连续段；
    ///   `.all` 选全部。
    /// - `selectedIDs != nil` 时只选这些 ID（不在归档中 → staleSelection）。
    /// - `fitsBudget` 始终如实计算；是否允许应用由 `applyError` 决定。
    static func makeRestorePlan(archived: [AgentMessage], live: [AgentMessage],
                                budgetChars: Int, selectedIDs: [UUID]? = nil,
                                mode: RestoreMode = .fit) -> Result<RestorePlan, RestorePlanError> {
        guard !archived.isEmpty else { return .failure(.archiveEmpty) }
        let ordered = orderedArchive(archived)
        let archiveIDs = ordered.map(\.id)
        let archiveSet = Set(archiveIDs)
        let liveIDs = Set(live.map(\.id))
        let liveChars = estimatedChars(live)
        let reserve = safetyReserve(forBudget: budgetChars)
        let available = max(0, budgetChars - liveChars - reserve)
        let summaryCount = summaryNoteCount(in: live)

        var chosen: [AgentMessage]
        if let selectedIDs {
            if selectedIDs.isEmpty || selectedIDs.contains(where: { !archiveSet.contains($0) }) {
                return .failure(.staleSelection)
            }
            let wanted = Set(selectedIDs)
            chosen = ordered.filter { wanted.contains($0.id) }
        } else if mode == .all {
            chosen = ordered
        } else {
            // 最新连续段装进 available；遇到第一个装不下的旧轮就停，保持连贯。
            var picked: [AgentMessage] = []
            var used = 0
            for message in ordered.reversed() {
                let size = liveIDs.contains(message.id) ? 0 : messageChars(message)
                if used + size > available { break }
                picked.insert(message, at: 0)
                used += size
            }
            chosen = picked
        }
        let chosenIDs = chosen.map(\.id)
        let chosenSet = Set(chosenIDs)
        let remainingIDs = archiveIDs.filter { !chosenSet.contains($0) }
        let newMessages = chosen.filter { !liveIDs.contains($0.id) }
        let added = estimatedChars(newMessages)
        let fits = added <= available
        let remaining = remainingIDs.count
        return .success(RestorePlan(
            selectedIDs: chosenIDs,
            remainingIDs: remainingIDs,
            remainingCount: remaining,
            restoredCount: newMessages.count,
            omittedForBudget: fittedOmitted(ordered: ordered, chosenCount: chosen.count,
                                            selectedIDs: selectedIDs, mode: mode),
            estimatedAddedChars: added,
            estimatedTotalChars: liveChars + added,
            fitsBudget: fits,
            noRoom: chosen.isEmpty,
            summaryNoteCount: summaryCount,
            summaryNoteWillBeRemoved: remaining == 0 && summaryCount > 0,
            archiveCount: ordered.count))
    }

    private static func fittedOmitted(ordered: [AgentMessage], chosenCount: Int,
                                      selectedIDs: [UUID]?, mode: RestoreMode) -> Int {
        guard selectedIDs == nil, mode == .fit else { return 0 }
        return max(0, ordered.count - chosenCount)
    }

    /// 实际应用前的错误检查；返回 nil 表示可以执行。
    static func applyError(for plan: RestorePlan, allowOverBudget: Bool) -> RestorePlanError? {
        if plan.selectedIDs.isEmpty { return .noRoom }
        if !plan.fitsBudget && !allowOverBudget { return .restoreOverBudget }
        return nil
    }

    /// 压缩记录的合法 trigger/digestSource 归一（不合法值显式 retained）。
    static func normalizedTrigger(_ raw: String?) -> String {
        guard let raw else { return "auto" }
        switch raw {
        case "manual", "overflow", "auto": return raw
        default: return "auto"
        }
    }

    static func normalizedDigestSource(_ raw: String?) -> String {
        raw == "mechanical" ? "mechanical" : "semantic"
    }
}
