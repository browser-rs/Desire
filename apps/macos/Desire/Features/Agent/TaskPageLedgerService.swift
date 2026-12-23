import Combine
import Foundation

/// Agent 任务页归属服务（v0.9.51 F-21）。管理账本落盘、接管/交还、收尾计划与
/// 工具执行前后钩子；不新增 Agent 工具名，不做网络/同步。
@MainActor
final class TaskPageLedgerService: ObservableObject {
    static let shared = TaskPageLedgerService()

    enum ServiceFailure: Error, Equatable {
        case invalidInput
        case conversationNotFound
        case tabNotFound
        case invalidState
        case planNotFound
        case stalePlan
        case confirmRequired

        var code: String {
            switch self {
            case .invalidInput: return "invalid-input"
            case .conversationNotFound: return "conversation-not-found"
            case .tabNotFound: return "tab-not-found"
            case .invalidState: return "invalid-state"
            case .planNotFound: return "plan-not-found"
            case .stalePlan: return "finish-stale-plan"
            case .confirmRequired: return "finish-confirm-required"
            }
        }
    }

    struct FinishReceipt {
        var plan: TaskPageLedgerCore.FinishPlan
        var closedIDs: [UUID]
        var keptIDs: [UUID]
        var failed: [(tabID: UUID, reason: String)]
    }

    @Published private(set) var revision = 0

    private struct PendingPlan {
        var plan: TaskPageLedgerCore.FinishPlan
        var keep: Set<UUID>
        var expiresAt: Date
    }

    private var pendingPlans: [UUID: PendingPlan] = [:]
    private var serviceLockedTabIDs = Set<UUID>()
    private let planTTL: TimeInterval = 120

    private init() {}

    // MARK: - Context helpers

    private func currentSession() -> AgentSessionStore? {
        AgentScheduler.shared.deliveryTarget
    }

    private func findTab(_ tabID: UUID) -> (manager: TabManager, tab: Tab)? {
        for manager in TabSessionCoordinator.shared.liveManagers() {
            if let tab = manager.tabs.first(where: { $0.id == tabID }) {
                return (manager, tab)
            }
        }
        return nil
    }

    func allLiveTabIDs() -> Set<UUID> {
        Set(TabSessionCoordinator.shared.liveManagers().flatMap { $0.tabs.map(\.id) })
    }

    func allLiveTabRefs() -> [TaskPageLedgerCore.TabRef] {
        TabSessionCoordinator.shared.liveManagers().flatMap { manager in
            manager.tabs.map { tab in
                TaskPageLedgerCore.TabRef(id: tab.id, title: tab.displayTitle,
                                          urlOriginPath: TaskPageLedgerCore.sanitizedURL(tab.urlString))
            }
        }
    }

    // MARK: - Ledger read/write

    func ledger(conversationID: UUID, store: ConversationStore) -> TaskPageLedgerCore.Ledger {
        store.conversation(for: conversationID)?.taskPageLedger
            ?? TaskPageLedgerCore.Ledger(conversationID: conversationID)
    }

    @discardableResult
    private func mutate(conversationID: UUID, store: ConversationStore,
                        _ body: (inout TaskPageLedgerCore.Ledger) -> Void) -> TaskPageLedgerCore.Ledger? {
        guard var conv = store.conversation(for: conversationID) else { return nil }
        var ledger = conv.taskPageLedger ?? TaskPageLedgerCore.Ledger(conversationID: conversationID)
        let before = ledger
        body(&ledger)
        ledger.updatedAt = Date()
        guard ledger != before || conv.taskPageLedger == nil else { return ledger }
        conv.taskPageLedger = ledger
        store.save(conv)
        revision &+= 1
        return ledger
    }

    /// Marks entries whose tabs are no longer live as orphaned (never closes).
    func snapshot(conversationID: UUID, store: ConversationStore,
                  markOrphans: Bool = true) -> TaskPageLedgerCore.Ledger {
        if markOrphans {
            let live = allLiveTabIDs()
            let existing = ledger(conversationID: conversationID, store: store)
            let needsMark = existing.entries.contains {
                !live.contains($0.tabID) && $0.state != .finished && $0.state != .orphaned
            }
            if needsMark {
                if let updated = mutate(conversationID: conversationID, store: store, { ledger in
                    TaskPageLedgerCore.markOrphaned(&ledger, liveTabIDs: live)
                }) {
                    return updated
                }
            }
        }
        return ledger(conversationID: conversationID, store: store)
    }

    // MARK: - Peek integration

    func notePeekTakeover(tab: Tab) {
        guard let session = currentSession(), let cid = session.conversationId else { return }
        mutate(conversationID: cid, store: session.conversationStore) { ledger in
            _ = TaskPageLedgerCore.noteTakeover(&ledger, tabID: tab.id, url: tab.urlString)
        }
    }

    func notePeekHandback(tab: Tab) {
        guard let session = currentSession(), let cid = session.conversationId else { return }
        mutate(conversationID: cid, store: session.conversationStore) { ledger in
            _ = TaskPageLedgerCore.noteHandback(&ledger, tabID: tab.id)
        }
    }

    // MARK: - Explicit takeover / handback / keep

    @discardableResult
    func takeOver(conversationID: UUID, store: ConversationStore, tabID: UUID)
        -> Result<TaskPageLedgerCore.Ledger, ServiceFailure> {
        guard let found = findTab(tabID) else { return .failure(.tabNotFound) }
        guard var conv = store.conversation(for: conversationID) else { return .failure(.conversationNotFound) }
        var ledger = conv.taskPageLedger ?? TaskPageLedgerCore.Ledger(conversationID: conversationID)
        _ = TaskPageLedgerCore.noteTakeover(&ledger, tabID: tabID, url: found.tab.urlString)
        conv.taskPageLedger = ledger
        store.save(conv)
        SurfaceLock.shared.lock(tab: found.tab, reason: "user takeover")
        serviceLockedTabIDs.insert(tabID)
        revision &+= 1
        return .success(ledger)
    }

    @discardableResult
    func handBack(conversationID: UUID, store: ConversationStore, tabID: UUID)
        -> Result<TaskPageLedgerCore.Ledger, ServiceFailure> {
        guard let found = findTab(tabID) else { return .failure(.tabNotFound) }
        guard var conv = store.conversation(for: conversationID) else { return .failure(.conversationNotFound) }
        var ledger = conv.taskPageLedger ?? TaskPageLedgerCore.Ledger(conversationID: conversationID)
        guard TaskPageLedgerCore.entry(for: tabID, in: ledger)?.state == .userTakeover else {
            return .failure(.invalidState)
        }
        if serviceLockedTabIDs.remove(tabID) != nil {
            SurfaceLock.shared.unlock(tab: found.tab)
        }
        PageObservationCache.shared.invalidate(webView: found.tab.browser.webView, cause: "handback")
        PageSnapshotLedger.shared.invalidate(webView: found.tab.browser.webView, cause: "handback")
        _ = TaskPageLedgerCore.noteHandback(&ledger, tabID: tabID)
        conv.taskPageLedger = ledger
        store.save(conv)
        revision &+= 1
        return .success(ledger)
    }

    @discardableResult
    func markKept(conversationID: UUID, store: ConversationStore, tabID: UUID, keep: Bool)
        -> Result<TaskPageLedgerCore.Ledger, ServiceFailure> {
        guard var conv = store.conversation(for: conversationID) else { return .failure(.conversationNotFound) }
        var ledger = conv.taskPageLedger ?? TaskPageLedgerCore.Ledger(conversationID: conversationID)
        guard TaskPageLedgerCore.entry(for: tabID, in: ledger) != nil else { return .failure(.tabNotFound) }
        TaskPageLedgerCore.markKept(&ledger, tabID: tabID, keep: keep)
        conv.taskPageLedger = ledger
        store.save(conv)
        revision &+= 1
        return .success(ledger)
    }

    // MARK: - Finish plan / execute

    func finishPlan(conversationID: UUID, store: ConversationStore,
                    keep: Set<UUID> = [], now: Date = Date()) -> TaskPageLedgerCore.FinishPlan {
        let ledger = snapshot(conversationID: conversationID, store: store)
        let plan = TaskPageLedgerCore.finishPlan(ledger: ledger, liveTabs: allLiveTabRefs(),
                                                 keep: keep, now: now)
        pendingPlans[conversationID] = PendingPlan(plan: plan, keep: keep,
                                                   expiresAt: now.addingTimeInterval(planTTL))
        return plan
    }

    func executeFinish(conversationID: UUID, store: ConversationStore, planID: UUID,
                       keep: Set<UUID>? = nil, confirm: Bool,
                       now: Date = Date()) -> Result<FinishReceipt, ServiceFailure> {
        guard confirm else { return .failure(.confirmRequired) }
        guard var pending = pendingPlans[conversationID] else { return .failure(.planNotFound) }
        guard pending.plan.planID == planID else { return .failure(.planNotFound) }
        guard now <= pending.expiresAt else {
            pendingPlans.removeValue(forKey: conversationID)
            return .failure(.stalePlan)
        }
        let keepSet = keep ?? pending.keep
        let ledger = snapshot(conversationID: conversationID, store: store, markOrphans: false)
        let fresh = TaskPageLedgerCore.finishPlan(ledger: ledger, liveTabs: allLiveTabRefs(),
                                                  keep: keepSet, now: pending.plan.createdAt)
        guard fresh.signature == pending.plan.signature else { return .failure(.stalePlan) }

        var closed = Set<UUID>()
        var failed: [(tabID: UUID, reason: String)] = []
        for item in pending.plan.items where item.action == .close {
            guard let found = findTab(item.tabID) else {
                failed.append((item.tabID, "tab-not-found"))
                continue
            }
            guard found.manager.tabs.count > 1 else {
                // Never close the last tab of a window (closing it closes the window).
                failed.append((item.tabID, "last-tab-in-window"))
                continue
            }
            guard let index = found.manager.tabs.firstIndex(where: { $0.id == item.tabID }) else {
                failed.append((item.tabID, "tab-not-found"))
                continue
            }
            found.manager.closeTab(at: index)
            if !found.manager.tabs.contains(where: { $0.id == item.tabID }) {
                closed.insert(item.tabID)
            } else {
                failed.append((item.tabID, "close-failed"))
            }
        }
        mutate(conversationID: conversationID, store: store) { ledger in
            TaskPageLedgerCore.applyFinish(pending.plan, to: &ledger, closedIDs: closed, now: now)
        }
        pendingPlans.removeValue(forKey: conversationID)
        let closedList = pending.plan.items.filter { $0.action == .close && closed.contains($0.tabID) }.map(\.tabID)
        return .success(FinishReceipt(plan: pending.plan, closedIDs: closedList,
                                      keptIDs: pending.plan.keepIDs, failed: failed))
    }

    // MARK: - Tool hooks

    private static let toolGateBypass: Set<String> = [
        "newTab", "openWindow", "listTabs", "listWindows", "listContainers", "listProfiles",
    ]
    private static let observeTools: Set<String> = ["getPageSnapshot", "readTab", "getPageText", "navigate"]

    private func targetTab(manager: TabManager?, args: [String: Any]) -> Tab? {
        if let index = args["index"] as? Int, let manager, manager.tabs.indices.contains(index) {
            return manager.tabs[index]
        }
        return manager?.selectedTab
    }

    /// Returns an `Error: ...` string when the ledger forbids this tool call.
    func blockedToolError(session: AgentSessionStore?, manager: TabManager?,
                          args: [String: Any], toolName: String) -> String? {
        guard !Self.toolGateBypass.contains(toolName),
              let session, let cid = session.conversationId,
              let ledger = session.conversationStore.conversation(for: cid)?.taskPageLedger,
              let tab = targetTab(manager: manager, args: args),
              let entry = TaskPageLedgerCore.entry(for: tab.id, in: ledger) else { return nil }
        if entry.state == .userTakeover {
            return "Error: page-taken-over — this page is being used by the user; ask them to hand it back or use another tab"
        }
        return nil
    }

    func recordToolOutcome(session: AgentSessionStore?, manager: TabManager?,
                           toolName: String, preTabIDs: Set<UUID>,
                           targetTabID: UUID?, result: String) {
        guard !result.hasPrefix("Error:"),
              let session, let cid = session.conversationId,
              var conv = session.conversationStore.conversation(for: cid) else { return }
        var ledger = conv.taskPageLedger ?? TaskPageLedgerCore.Ledger(conversationID: cid)
        let before = ledger
        let now = Date()
        let afterTabs = manager?.tabs ?? []
        let afterIDs = Set(afterTabs.map(\.id))
        for newID in afterIDs.subtracting(preTabIDs) {
            if let tab = afterTabs.first(where: { $0.id == newID }) {
                _ = TaskPageLedgerCore.noteAgentOpenedTab(&ledger, tabID: newID, url: tab.urlString, at: now)
            }
        }
        for closedID in preTabIDs.subtracting(afterIDs) {
            TaskPageLedgerCore.noteTabClosed(&ledger, tabID: closedID, at: now)
        }
        if let targetTabID, let tab = afterTabs.first(where: { $0.id == targetTabID }) {
            switch toolName {
            case "navigate":
                _ = TaskPageLedgerCore.noteAgentUsedExistingTab(&ledger, tabID: targetTabID,
                                                               url: tab.urlString, at: now)
                TaskPageLedgerCore.noteNavigated(&ledger, tabID: targetTabID, url: tab.urlString, at: now)
            case "switchTab", "duplicateTab":
                _ = TaskPageLedgerCore.noteAgentUsedExistingTab(&ledger, tabID: targetTabID,
                                                               url: tab.urlString, at: now)
            default:
                if Self.observeTools.contains(toolName),
                   TaskPageLedgerCore.entry(for: targetTabID, in: ledger)?.needsReobserve == true {
                    TaskPageLedgerCore.noteObserved(&ledger, tabID: targetTabID, at: now)
                }
            }
        }
        guard ledger != before else { return }
        ledger.updatedAt = now
        conv.taskPageLedger = ledger
        session.conversationStore.save(conv)
        revision &+= 1
    }
}
