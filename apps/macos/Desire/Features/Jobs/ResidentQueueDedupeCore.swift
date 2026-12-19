import CryptoKit
import Foundation

/// 待跑队列同源去重与来源积压上限纯逻辑（v0.9.41 W-13，Foundation-only）。
///
/// 只针对仍在 pending 的条目：同 dedupeKey 去重；同 sourceKey 最多 5 条；
/// 全局 50 上限不变。出队/运行中的任务不在此队列，不用本机制冒充全局至多一次。
nonisolated enum ResidentQueueDedupeCore {
    static let perSourcePendingCap = 5
    static let dedupeKeyMaxLength = 128
    static let sourceKeyMaxLength = 128

    enum Decision: Equatable, Sendable {
        case enqueue
        case duplicate(existingID: UUID)
        case queueFull
        case sourceQueueLimit
    }

    struct EntryKey: Equatable, Sendable {
        var id: UUID
        var sourceKey: String?
        var dedupeKey: String?

        init(id: UUID, sourceKey: String? = nil, dedupeKey: String? = nil) {
            self.id = id
            self.sourceKey = sourceKey
            self.dedupeKey = dedupeKey
        }
    }

    /// trim 空白/换行；空字符串 = nil；保留大小写（不做 lowercase 以免键碰撞）。
    static func normalized(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 长度分隔 SHA-256；key 中不含 prompt 明文。
    static func requestKey(taskName: String, prompt: String, origin: String) -> String {
        var data = Data()
        for part in [taskName, prompt, origin] {
            let bytes = Data(part.utf8)
            var length = UInt64(bytes.count).bigEndian
            withUnsafeBytes(of: &length) { data.append(contentsOf: $0) }
            data.append(bytes)
        }
        let digest = SHA256.hash(data: data)
        return "rq-" + digest.map { String(format: "%02x", $0) }.joined()
    }

    static func sourceKey(taskName: String, origin: String) -> String {
        let task = normalized(taskName) ?? "untitled"
        let originValue = normalized(origin) ?? "unknown"
        return String("\(originValue):\(task)".prefix(sourceKeyMaxLength))
    }

    static func decide(current: [EntryKey], cap: Int, perSourceCap: Int,
                       sourceKey: String?, dedupeKey: String?) -> Decision {
        if let dedupeKey, !dedupeKey.isEmpty,
           let existing = current.first(where: { $0.dedupeKey == dedupeKey }) {
            return .duplicate(existingID: existing.id)
        }
        if current.count >= max(0, cap) { return .queueFull }
        if let sourceKey, !sourceKey.isEmpty {
            let count = current.filter { $0.sourceKey == sourceKey }.count
            if count >= max(0, perSourceCap) { return .sourceQueueLimit }
        }
        return .enqueue
    }

    static func countsBySource(_ entries: [EntryKey]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for entry in entries {
            guard let key = entry.sourceKey, !key.isEmpty else { continue }
            counts[key, default: 0] += 1
        }
        return counts
    }
}
