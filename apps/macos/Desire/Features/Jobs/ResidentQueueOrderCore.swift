import Foundation

/// 待跑队列手动排序与等待者唤醒顺序纯逻辑（v0.9.39 W-11，Foundation-only 进 harness）。
nonisolated enum ResidentQueueOrderCore {
    enum MoveDirection: String, Codable, CaseIterable, Equatable, Sendable {
        case up, down, top, bottom
    }

    struct Item: Equatable, Sendable {
        var id: UUID
        var priority: Int
        var enqueuedAt: Date

        init(id: UUID, priority: Int, enqueuedAt: Date) {
            self.id = id
            self.priority = priority
            self.enqueuedAt = enqueuedAt
        }
    }

    enum MoveError: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case entryNotFound = "entry-not-found"
        case entryRunning = "entry-running"
        case claimActive = "claim-active"
    }

    struct WaiterKey: Equatable, Sendable {
        var id: UUID
        var queueID: UUID?
        var seq: Int

        init(id: UUID, queueID: UUID?, seq: Int) {
            self.id = id
            self.queueID = queueID
            self.seq = seq
        }
    }

    static func ordered(_ items: [Item]) -> [Item] {
        items.sorted { a, b in
            if a.priority != b.priority { return a.priority < b.priority }
            if a.enqueuedAt != b.enqueuedAt { return a.enqueuedAt < b.enqueuedAt }
            return a.id.uuidString < b.id.uuidString
        }
    }

    static func moved(_ items: [Item], id: UUID,
                      direction: MoveDirection,
                      denied: [UUID: MoveError] = [:]) -> Result<[UUID: Int], MoveError> {
        guard items.contains(where: { $0.id == id }) else {
            return .failure(.entryNotFound)
        }
        if let error = denied[id] { return .failure(error) }
        let order = ordered(items)
        guard let index = order.firstIndex(where: { $0.id == id }) else {
            return .failure(.entryNotFound)
        }
        let destination: Int
        switch direction {
        case .up: destination = max(0, index - 1)
        case .down: destination = min(order.count - 1, index + 1)
        case .top: destination = 0
        case .bottom: destination = order.count - 1
        }
        var next = order
        let item = next.remove(at: index)
        next.insert(item, at: destination)
        var priorities: [UUID: Int] = [:]
        for (i, entry) in next.enumerated() {
            priorities[entry.id] = i
        }
        return .success(priorities)
    }

    static func wakeOrder(_ waiters: [WaiterKey], entries: [Item]) -> [WaiterKey] {
        let positions = Dictionary(uniqueKeysWithValues:
            ordered(entries).enumerated().map { ($1.id, $0 + 1) })
        func isMissing(_ waiter: WaiterKey) -> Bool {
            guard let queueID = waiter.queueID else { return false }
            return positions[queueID] == nil
        }
        return waiters.sorted { a, b in
            let am = isMissing(a), bm = isMissing(b)
            if am != bm { return am }
            if am && bm { return a.seq < b.seq }
            let ap = a.queueID.flatMap { positions[$0] }
            let bp = b.queueID.flatMap { positions[$0] }
            if let ap, let bp {
                if ap != bp { return ap < bp }
                return a.seq < b.seq
            }
            if ap != nil && bp == nil { return true }
            if ap == nil && bp != nil { return false }
            return a.seq < b.seq
        }
    }
}
