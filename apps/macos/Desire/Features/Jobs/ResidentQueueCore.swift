import Foundation

/// 常驻作业队列/并发选择的纯逻辑（v0.9.16 ④-1，Foundation-only）。
///
/// 旧 runner 是单槽：第二个 job 直接失败；这里只做“排队 + 按空槽启动 +
/// 恢复候选选择”，真正的 session/租约/账本在 Store 层。
nonisolated enum ResidentQueueCore {
    struct Entry: Codable, Equatable, Sendable {
        var id: UUID
        var name: String
        /// 越小越先；同值按 enqueuedAt。
        var priority: Int
        var enqueuedAt: Date
        /// 恢复场景的到期时间；nil = 新入队/立即可跑。
        var resumeAt: Date?

        init(id: UUID = UUID(), name: String, priority: Int = 0,
             enqueuedAt: Date = Date(), resumeAt: Date? = nil) {
            self.id = id
            self.name = name
            self.priority = priority
            self.enqueuedAt = enqueuedAt
            self.resumeAt = resumeAt
        }
    }

    struct DrainResult: Equatable, Sendable {
        var start: [Entry]
        var remaining: [Entry]
    }

    static let defaultMaxConcurrent = 2
    static let hardMaxConcurrent = 3

    /// 设置值钳制：缺省 2，范围 1–3。
    static func clampConcurrency(_ raw: Int?) -> Int {
        guard let raw else { return defaultMaxConcurrent }
        return min(hardMaxConcurrent, max(1, raw))
    }

    /// 按空槽启动队列：FIFO（priority 小优先，同 priority 按 enqueuedAt）。
    /// `running` 是已在跑的作业数；只启动 `maxConcurrent - running` 个。
    static func drain(running: Int, maxConcurrent: Int,
                      pending: [Entry], now: Date = Date()) -> DrainResult {
        let cap = clampConcurrency(maxConcurrent)
        let free = max(0, cap - max(0, running))
        let ready = pending
            .filter { ($0.resumeAt ?? now) <= now }
            .sorted {
                if $0.priority != $1.priority { return $0.priority < $1.priority }
                if $0.enqueuedAt != $1.enqueuedAt { return $0.enqueuedAt < $1.enqueuedAt }
                return $0.id.uuidString < $1.id.uuidString
            }
        let start = Array(ready.prefix(free))
        let startIDs = Set(start.map(\.id))
        let remaining = pending
            .filter { !startIDs.contains($0.id) }
            .sorted {
                if $0.priority != $1.priority { return $0.priority < $1.priority }
                if $0.enqueuedAt != $1.enqueuedAt { return $0.enqueuedAt < $1.enqueuedAt }
                return $0.id.uuidString < $1.id.uuidString
            }
        return DrainResult(start: start, remaining: remaining)
    }

    /// 一次唤醒恢复：在空槽内选最早到期的候选；`resumeAt` 为 nil 视为立即。
    static func resumeSelection(candidates: [Entry], running: Int,
                                maxConcurrent: Int, now: Date = Date())
        -> [Entry] {
        let cap = clampConcurrency(maxConcurrent)
        let free = max(0, cap - max(0, running))
        guard free > 0 else { return [] }
        return candidates
            .filter { ($0.resumeAt ?? now) <= now }
            .sorted {
                let lhs = $0.resumeAt ?? .distantPast
                let rhs = $1.resumeAt ?? .distantPast
                if lhs != rhs { return lhs < rhs }
                return $0.id.uuidString < $1.id.uuidString
            }
            .prefix(free)
            .map { $0 }
    }

    /// 队首最早的下一次唤醒时间；空队列返回 nil。
    static func nextWake(candidates: [Entry], now: Date = Date()) -> Date? {
        candidates
            .compactMap(\.resumeAt)
            .filter { $0 > now }
            .min()
    }

    /// 队列持久化（原子写在 Store 层；这里只编解码）。
    static func encode(_ entries: [Entry]) -> Data? {
        try? JSONEncoder().encode(entries)
    }

    static func decode(_ data: Data) -> [Entry]? {
        try? JSONDecoder().decode([Entry].self, from: data)
    }
}
