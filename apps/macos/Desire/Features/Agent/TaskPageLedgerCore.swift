import CryptoKit
import Foundation

/// Agent 任务页归属账本纯逻辑（v0.9.51 F-21，Foundation-only 进 harness）。
///
/// 只记录「Agent 本会话打开的标签」与「Agent 碰过/被接管的既有标签」；
/// 收尾（finish）只关闭 agent 自有且未被用户接触/接管/待重观察/显式保留的页，
/// 其余一律 keep —— 用户页永不自动关闭。本文件不做任何 UI/WebView 操作。
nonisolated enum TaskPageLedgerCore {
    static let schema = "desire-task-page-ledger/1"
    static let maxEntries = 64
    static let maxURLLength = 200

    enum Failure: Error, Equatable, Sendable {
        case invalidInput
        case ledgerFull
        case invalidState

        var code: String {
            switch self {
            case .invalidInput: return "invalid-input"
            case .ledgerFull: return "ledger-full"
            case .invalidState: return "invalid-state"
            }
        }
    }

    enum Actor: String, Codable, Equatable, Sendable {
        case agent, user
    }

    enum PageOwner: String, Codable, Equatable, Sendable {
        case agent, user
    }

    enum PageState: String, Codable, Equatable, Sendable {
        case active, userTakeover, finished, orphaned
    }

    struct Entry: Codable, Equatable, Sendable {
        var tabID: UUID
        var owner: PageOwner
        var state: PageState
        var openedByAgent: Bool
        var createdAt: Date
        var lastActor: Actor
        var lastURL: String?
        var keepOnFinish: Bool
        var userTouched: Bool
        var needsReobserve: Bool
        var finishedAt: Date?

        init(tabID: UUID, owner: PageOwner, state: PageState = .active,
             openedByAgent: Bool, createdAt: Date = Date(), lastActor: Actor = .agent,
             lastURL: String? = nil, keepOnFinish: Bool = false,
             userTouched: Bool = false, needsReobserve: Bool = false,
             finishedAt: Date? = nil) {
            self.tabID = tabID
            self.owner = owner
            self.state = state
            self.openedByAgent = openedByAgent
            self.createdAt = createdAt
            self.lastActor = lastActor
            self.lastURL = lastURL
            self.keepOnFinish = keepOnFinish
            self.userTouched = userTouched
            self.needsReobserve = needsReobserve
            self.finishedAt = finishedAt
        }

        private enum CodingKeys: String, CodingKey {
            case tabID, owner, state, openedByAgent, createdAt, lastActor, lastURL
            case keepOnFinish, userTouched, needsReobserve, finishedAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tabID = (try? c.decodeIfPresent(UUID.self, forKey: .tabID)) ?? UUID()
            owner = try c.decodeIfPresent(PageOwner.self, forKey: .owner) ?? .user
            state = try c.decodeIfPresent(PageState.self, forKey: .state) ?? .orphaned
            openedByAgent = try c.decodeIfPresent(Bool.self, forKey: .openedByAgent) ?? false
            createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
            lastActor = try c.decodeIfPresent(Actor.self, forKey: .lastActor) ?? .user
            lastURL = try c.decodeIfPresent(String.self, forKey: .lastURL)
            keepOnFinish = try c.decodeIfPresent(Bool.self, forKey: .keepOnFinish) ?? false
            userTouched = try c.decodeIfPresent(Bool.self, forKey: .userTouched) ?? false
            needsReobserve = try c.decodeIfPresent(Bool.self, forKey: .needsReobserve) ?? false
            finishedAt = try c.decodeIfPresent(Date.self, forKey: .finishedAt)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(tabID, forKey: .tabID)
            try c.encode(owner, forKey: .owner)
            try c.encode(state, forKey: .state)
            try c.encode(openedByAgent, forKey: .openedByAgent)
            try c.encode(createdAt, forKey: .createdAt)
            try c.encode(lastActor, forKey: .lastActor)
            try c.encodeIfPresent(lastURL, forKey: .lastURL)
            try c.encode(keepOnFinish, forKey: .keepOnFinish)
            try c.encode(userTouched, forKey: .userTouched)
            try c.encode(needsReobserve, forKey: .needsReobserve)
            try c.encodeIfPresent(finishedAt, forKey: .finishedAt)
        }
    }

    struct Ledger: Codable, Equatable, Sendable {
        var schema: String = TaskPageLedgerCore.schema
        var conversationID: UUID
        var entries: [Entry]
        var updatedAt: Date

        init(conversationID: UUID, entries: [Entry] = [], updatedAt: Date = Date()) {
            self.conversationID = conversationID
            self.entries = entries
            self.updatedAt = updatedAt
        }

        private enum CodingKeys: String, CodingKey {
            case schema, conversationID, entries, updatedAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = try c.decodeIfPresent(String.self, forKey: .schema) ?? TaskPageLedgerCore.schema
            conversationID = try c.decode(UUID.self, forKey: .conversationID)
            let raw = try c.decodeIfPresent([Entry].self, forKey: .entries) ?? []
            entries = Array(raw.prefix(TaskPageLedgerCore.maxEntries))
            updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        }
    }

    struct TabRef: Equatable, Sendable {
        var id: UUID
        var title: String
        var urlOriginPath: String?

        init(id: UUID, title: String, urlOriginPath: String? = nil) {
            self.id = id
            self.title = title
            self.urlOriginPath = urlOriginPath
        }
    }

    enum PlanAction: String, Codable, Equatable, Sendable {
        case close, keep, alreadyClosed, orphaned
    }

    struct PlanItem: Equatable, Sendable {
        var tabID: UUID
        var title: String
        var action: PlanAction
        var reason: String
    }

    struct FinishPlan: Equatable, Sendable {
        var planID: UUID
        var signature: String
        var createdAt: Date
        var items: [PlanItem]

        var closeIDs: [UUID] { items.filter { $0.action == .close }.map(\.tabID) }
        var keepIDs: [UUID] { items.filter { $0.action == .keep }.map(\.tabID) }
    }

    // MARK: - URL sanitization

    /// Keeps only scheme://host[:port]/path (no query, fragment, userinfo) capped
    /// to `maxURLLength`; never persists full URLs that could carry tokens.
    static func sanitizedURL(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        var clean = "\(scheme)://\(host)"
        if let port = components.port,
           !((scheme == "http" && port == 80) || (scheme == "https" && port == 443)) {
            clean += ":\(port)"
        }
        let path = components.percentEncodedPath
        clean += path.isEmpty ? "/" : path
        return String(clean.prefix(maxURLLength))
    }

    // MARK: - Helpers

    private static func index(of tabID: UUID, in ledger: Ledger) -> Int? {
        ledger.entries.firstIndex { $0.tabID == tabID }
    }

    private static func pruneIfNeeded(_ ledger: inout Ledger) {
        while ledger.entries.count > maxEntries {
            if let idx = ledger.entries.firstIndex(where: { $0.state == .finished || $0.state == .orphaned }) {
                ledger.entries.remove(at: idx)
            } else {
                break
            }
        }
    }

    private static func appendEntry(_ entry: Entry, to ledger: inout Ledger) -> Failure? {
        if ledger.entries.count >= maxEntries {
            pruneIfNeeded(&ledger)
        }
        guard ledger.entries.count < maxEntries else { return .ledgerFull }
        ledger.entries.append(entry)
        return nil
    }

    // MARK: - Events

    static func noteAgentOpenedTab(_ ledger: inout Ledger, tabID: UUID, url: String?,
                                   at: Date = Date()) -> Failure? {
        let safe = sanitizedURL(url)
        if let idx = index(of: tabID, in: ledger) {
            ledger.entries[idx].lastURL = safe ?? ledger.entries[idx].lastURL
            ledger.entries[idx].lastActor = .agent
            if ledger.entries[idx].state != .userTakeover {
                ledger.entries[idx].state = .active
            }
            ledger.updatedAt = at
            return nil
        }
        let entry = Entry(tabID: tabID, owner: .agent, state: .active, openedByAgent: true,
                          createdAt: at, lastActor: .agent, lastURL: safe)
        if let failure = appendEntry(entry, to: &ledger) { return failure }
        ledger.updatedAt = at
        return nil
    }

    static func noteAgentUsedExistingTab(_ ledger: inout Ledger, tabID: UUID, url: String?,
                                         at: Date = Date()) -> Failure? {
        let safe = sanitizedURL(url)
        if let idx = index(of: tabID, in: ledger) {
            ledger.entries[idx].lastURL = safe ?? ledger.entries[idx].lastURL
            ledger.entries[idx].lastActor = .agent
            ledger.updatedAt = at
            return nil
        }
        let entry = Entry(tabID: tabID, owner: .user, state: .active, openedByAgent: false,
                          createdAt: at, lastActor: .agent, lastURL: safe)
        if let failure = appendEntry(entry, to: &ledger) { return failure }
        ledger.updatedAt = at
        return nil
    }

    static func noteUserTouched(_ ledger: inout Ledger, tabID: UUID, url: String? = nil,
                                at: Date = Date()) -> Failure? {
        if let idx = index(of: tabID, in: ledger) {
            ledger.entries[idx].userTouched = true
            ledger.entries[idx].lastActor = .user
            if let safe = sanitizedURL(url) { ledger.entries[idx].lastURL = safe }
            ledger.updatedAt = at
            return nil
        }
        var entry = Entry(tabID: tabID, owner: .user, state: .active, openedByAgent: false,
                          createdAt: at, lastActor: .user, lastURL: sanitizedURL(url))
        entry.userTouched = true
        if let failure = appendEntry(entry, to: &ledger) { return failure }
        ledger.updatedAt = at
        return nil
    }

    static func noteTakeover(_ ledger: inout Ledger, tabID: UUID, url: String?,
                             at: Date = Date()) -> Failure? {
        let safe = sanitizedURL(url)
        if let idx = index(of: tabID, in: ledger) {
            ledger.entries[idx].state = .userTakeover
            ledger.entries[idx].lastActor = .user
            if let safe { ledger.entries[idx].lastURL = safe }
            ledger.updatedAt = at
            return nil
        }
        let entry = Entry(tabID: tabID, owner: .user, state: .userTakeover, openedByAgent: false,
                          createdAt: at, lastActor: .user, lastURL: safe)
        if let failure = appendEntry(entry, to: &ledger) { return failure }
        ledger.updatedAt = at
        return nil
    }

    /// Explicit handback (or Peek resolve): only valid from `userTakeover`.
    @discardableResult
    static func noteHandback(_ ledger: inout Ledger, tabID: UUID, at: Date = Date()) -> Bool {
        guard let idx = index(of: tabID, in: ledger), ledger.entries[idx].state == .userTakeover else {
            return false
        }
        ledger.entries[idx].state = .active
        ledger.entries[idx].needsReobserve = true
        ledger.entries[idx].lastActor = .agent
        ledger.updatedAt = at
        return true
    }

    static func noteObserved(_ ledger: inout Ledger, tabID: UUID, at: Date = Date()) {
        guard let idx = index(of: tabID, in: ledger) else { return }
        ledger.entries[idx].needsReobserve = false
        ledger.entries[idx].lastActor = .agent
        ledger.updatedAt = at
    }

    static func noteNavigated(_ ledger: inout Ledger, tabID: UUID, url: String?, at: Date = Date()) {
        guard let idx = index(of: tabID, in: ledger) else { return }
        if let safe = sanitizedURL(url) { ledger.entries[idx].lastURL = safe }
        ledger.entries[idx].needsReobserve = false
        ledger.entries[idx].lastActor = .agent
        ledger.updatedAt = at
    }

    static func noteTabClosed(_ ledger: inout Ledger, tabID: UUID, at: Date = Date()) {
        guard let idx = index(of: tabID, in: ledger) else { return }
        ledger.entries[idx].state = .finished
        ledger.entries[idx].finishedAt = at
        ledger.entries[idx].needsReobserve = false
        ledger.updatedAt = at
    }

    static func markKept(_ ledger: inout Ledger, tabID: UUID, keep: Bool, at: Date = Date()) {
        guard let idx = index(of: tabID, in: ledger) else { return }
        ledger.entries[idx].keepOnFinish = keep
        ledger.updatedAt = at
    }

    static func markOrphaned(_ ledger: inout Ledger, liveTabIDs: Set<UUID>, at: Date = Date()) {
        var changed = false
        for idx in ledger.entries.indices {
            if !liveTabIDs.contains(ledger.entries[idx].tabID),
               ledger.entries[idx].state != .finished,
               ledger.entries[idx].state != .orphaned {
                ledger.entries[idx].state = .orphaned
                ledger.entries[idx].needsReobserve = false
                changed = true
            }
        }
        if changed { ledger.updatedAt = at }
    }

    static func pruneFinished(_ ledger: inout Ledger, at: Date = Date()) {
        let before = ledger.entries.count
        pruneIfNeeded(&ledger)
        if ledger.entries.count != before { ledger.updatedAt = at }
    }

    static func entry(for tabID: UUID, in ledger: Ledger) -> Entry? {
        guard let idx = index(of: tabID, in: ledger) else { return nil }
        return ledger.entries[idx]
    }

    static func isTakeover(_ tabID: UUID, in ledger: Ledger) -> Bool {
        entry(for: tabID, in: ledger)?.state == .userTakeover
    }

    static func needsReobserve(_ tabID: UUID, in ledger: Ledger) -> Bool {
        entry(for: tabID, in: ledger)?.needsReobserve == true
    }

    // MARK: - Finish plan

    static func finishPlan(ledger: Ledger, liveTabs: [TabRef], keep: Set<UUID> = [],
                           now: Date = Date()) -> FinishPlan {
        let liveByID = Dictionary(liveTabs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var items: [PlanItem] = []
        for entry in ledger.entries {
            let live = liveByID[entry.tabID]
            let title = live?.title ?? ""
            if entry.state == .orphaned {
                items.append(PlanItem(tabID: entry.tabID, title: title, action: .orphaned,
                                      reason: "orphaned"))
                continue
            }
            if live == nil || entry.state == .finished {
                items.append(PlanItem(tabID: entry.tabID, title: title, action: .alreadyClosed,
                                      reason: "already-closed"))
                continue
            }
            if keep.contains(entry.tabID) || entry.keepOnFinish {
                items.append(PlanItem(tabID: entry.tabID, title: title, action: .keep,
                                      reason: "explicit-keep"))
                continue
            }
            if entry.owner == .user || !entry.openedByAgent {
                items.append(PlanItem(tabID: entry.tabID, title: title, action: .keep,
                                      reason: "user-owned"))
                continue
            }
            if entry.state == .userTakeover {
                items.append(PlanItem(tabID: entry.tabID, title: title, action: .keep,
                                      reason: "taken-over"))
                continue
            }
            if entry.userTouched || entry.lastActor == .user {
                items.append(PlanItem(tabID: entry.tabID, title: title, action: .keep,
                                      reason: "user-touched"))
                continue
            }
            if entry.needsReobserve {
                items.append(PlanItem(tabID: entry.tabID, title: title, action: .keep,
                                      reason: "handed-back-needs-reobserve"))
                continue
            }
            if entry.openedByAgent && entry.owner == .agent && entry.state == .active {
                items.append(PlanItem(tabID: entry.tabID, title: title, action: .close,
                                      reason: "agent-opened"))
                continue
            }
            items.append(PlanItem(tabID: entry.tabID, title: title, action: .keep,
                                  reason: "user-owned"))
        }
        let signature = planSignature(items: items, ledger: ledger)
        return FinishPlan(planID: UUID(), signature: signature, createdAt: now, items: items)
    }

    static func planSignature(items: [PlanItem], ledger: Ledger) -> String {
        let head = "\(ledger.conversationID.uuidString)|\(ledger.updatedAt.timeIntervalSince1970)"
        let lines = items
            .map { "\($0.tabID.uuidString)|\($0.action.rawValue)|\($0.reason)" }
            .joined(separator: "\n")
        let data = Data((head + "\n" + lines).utf8)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Recomputes a fresh plan for the same inputs and compares signatures.
    static func isPlanCurrent(_ plan: FinishPlan, ledger: Ledger, liveTabs: [TabRef],
                              keep: Set<UUID> = []) -> Bool {
        let fresh = finishPlan(ledger: ledger, liveTabs: liveTabs, keep: keep, now: plan.createdAt)
        return fresh.signature == plan.signature
    }

    /// Applies the plan's bookkeeping after actual tab closes succeed:
    /// closed IDs become finished, kept IDs are marked keepOnFinish.
    static func applyFinish(_ plan: FinishPlan, to ledger: inout Ledger,
                            closedIDs: Set<UUID>, now: Date = Date()) {
        for item in plan.items {
            guard let idx = index(of: item.tabID, in: ledger) else { continue }
            switch item.action {
            case .close:
                if closedIDs.contains(item.tabID) {
                    ledger.entries[idx].state = .finished
                    ledger.entries[idx].finishedAt = now
                }
            case .keep:
                ledger.entries[idx].keepOnFinish = true
            case .alreadyClosed:
                if ledger.entries[idx].state != .orphaned {
                    ledger.entries[idx].state = .finished
                }
            case .orphaned:
                ledger.entries[idx].state = .orphaned
            }
        }
        ledger.updatedAt = now
        pruneIfNeeded(&ledger)
    }

    static func encode(_ ledger: Ledger) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(ledger)
    }

    static func decode(_ data: Data) -> Ledger? {
        guard let ledger = try? JSONDecoder().decode(Ledger.self, from: data),
              ledger.schema == schema else { return nil }
        return ledger
    }
}
