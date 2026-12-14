import Foundation

/// 阅读列表批量离线缓存的纯逻辑（v0.9.23 ①-1）：待缓存队列（跳过已缓存 /
/// 已删除 / 非法 URL、保序去重）、并发上限 2、失败重试一次、进度模型。
/// Foundation-only，进 tests/run.sh；真正的抓取在 `ReadingListCache`。
nonisolated enum ReadingListCacheCore {
    static let maxConcurrent = 2
    /// 首次失败后的额外重试次数（总尝试 = 1 + maxRetries）。
    static let maxRetries = 1
    static let defaultRetryDelaySeconds: Double = 0.6

    struct Progress: Equatable, Sendable {
        let total: Int
        var done: Int
        var failed: Int

        var pending: Int { max(0, total - done - failed) }
        var isFinished: Bool { pending == 0 }
        var fraction: Double { total > 0 ? Double(done + failed) / Double(total) : 1 }

        var dictionary: [String: Any] {
            ["total": total, "done": done, "failed": failed, "pending": pending]
        }
    }

    struct Candidate: Equatable, Sendable {
        let id: UUID
        let url: String
    }

    static func progress(total: Int, done: Int = 0, failed: Int = 0) -> Progress {
        let total = max(0, total)
        let done = min(max(0, done), total)
        let failed = min(max(0, failed), total - done)
        return Progress(total: total, done: done, failed: failed)
    }

    static func isCacheableURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }

    /// 待缓存队列：跳过已缓存 / 已删除 / 非 http(s) / 重复 id，保持传入顺序。
    static func pending(items: [(id: UUID, url: String, isCached: Bool)],
                        removed: Set<UUID> = []) -> [Candidate] {
        var seen = Set<UUID>()
        var out: [Candidate] = []
        for item in items {
            guard !item.isCached, !removed.contains(item.id),
                  seen.insert(item.id).inserted,
                  isCacheableURL(item.url) else { continue }
            out.append(Candidate(id: item.id, url: item.url))
        }
        return out
    }

    /// 已尝试 `attempts` 次后是否还应再试：首次失败（attempts = 1）→ 重试一次；
    /// 第二次仍失败（attempts = 2）→ 放弃。
    static func shouldRetry(attempts: Int) -> Bool {
        attempts >= 1 && attempts <= maxRetries
    }

    static func retryDelaySeconds(afterAttempt attempt: Int) -> Double {
        defaultRetryDelaySeconds * Double(max(1, attempt))
    }

    /// 当前还能开几个并发槽（active = 正在跑的，remaining = 队列里剩下的）。
    static func nextSlot(active: Int, remaining: Int) -> Int {
        min(max(0, maxConcurrent - max(0, active)), max(0, remaining))
    }

    static func advanced(_ progress: Progress, succeeded: Bool) -> Progress {
        if succeeded {
            return Progress(total: progress.total, done: progress.done + 1,
                            failed: progress.failed)
        }
        return Progress(total: progress.total, done: progress.done,
                        failed: progress.failed + 1)
    }
}
