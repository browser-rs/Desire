import Foundation

/// 扩展后台事件的有界待投递队列（v0.9.18 ①-1，Foundation-only）。
///
/// background 被闲置拆除/重建的窗口里，commands/contextMenus/alarms/storage
/// 等事件不能丢；这里只保存事件名与序列化 payload，TTL 30s、每插件 50 条、
/// 单条 payload 16KB。过期/超限只记计数，不阻塞调用方。
nonisolated enum ExtensionEventQueueCore {
    struct Entry: Codable, Equatable, Sendable {
        var id: UUID
        var pluginID: UUID
        var event: String
        var payloadJSON: String
        var enqueuedAt: Date

        init(id: UUID = UUID(), pluginID: UUID, event: String,
             payloadJSON: String, enqueuedAt: Date) {
            self.id = id
            self.pluginID = pluginID
            self.event = event
            self.payloadJSON = payloadJSON
            self.enqueuedAt = enqueuedAt
        }
    }

    struct Config: Equatable, Sendable {
        var ttl: TimeInterval = 30
        var capPerPlugin: Int = 50
        var maxPayloadBytes: Int = 16 * 1024

        static let `default` = Config()
    }

    struct EnqueueResult: Equatable, Sendable {
        var accepted: Bool
        var dropped: Int
    }

    /// 入队；超限时淘汰该插件最旧的一条（不是整批拒绝）。
    static func enqueue(_ queue: inout [Entry], pluginID: UUID, event: String,
                        payloadJSON: String, now: Date = Date(),
                        config: Config = .default) -> EnqueueResult {
        let name = event.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              payloadJSON.utf8.count <= config.maxPayloadBytes else {
            return EnqueueResult(accepted: false, dropped: 0)
        }
        dropExpired(&queue, now: now, config: config)
        var dropped = 0
        var count = queue.filter { $0.pluginID == pluginID }.count
        while count >= max(1, config.capPerPlugin) {
            guard let index = queue.firstIndex(where: { $0.pluginID == pluginID }) else {
                break
            }
            queue.remove(at: index)
            dropped += 1
            count -= 1
        }
        queue.append(Entry(pluginID: pluginID, event: name,
                           payloadJSON: payloadJSON, enqueuedAt: now))
        return EnqueueResult(accepted: true, dropped: dropped)
    }

    /// 取出某插件的某事件（FIFO），并从队列移除。
    static func take(_ queue: inout [Entry], pluginID: UUID, event: String,
                     now: Date = Date(), config: Config = .default) -> [Entry] {
        dropExpired(&queue, now: now, config: config)
        let name = event.trimmingCharacters(in: .whitespacesAndNewlines)
        let taken = queue.filter { $0.pluginID == pluginID && $0.event == name }
        queue.removeAll { $0.pluginID == pluginID && $0.event == name }
        return taken
    }

    /// 取出某插件的全部待投递事件（重建后的兜底 flush），FIFO。
    static func takeAll(_ queue: inout [Entry], pluginID: UUID,
                        now: Date = Date(), config: Config = .default) -> [Entry] {
        dropExpired(&queue, now: now, config: config)
        let taken = queue.filter { $0.pluginID == pluginID }
        queue.removeAll { $0.pluginID == pluginID }
        return taken
    }

    static func pendingCount(_ queue: [Entry], pluginID: UUID,
                             now: Date = Date(), config: Config = .default) -> Int {
        queue.filter {
            $0.pluginID == pluginID
                && now.timeIntervalSince($0.enqueuedAt) <= config.ttl
        }.count
    }

    static func pendingCounts(_ queue: [Entry], now: Date = Date(),
                              config: Config = .default) -> [UUID: Int] {
        var out: [UUID: Int] = [:]
        for entry in queue
        where now.timeIntervalSince(entry.enqueuedAt) <= config.ttl {
            out[entry.pluginID, default: 0] += 1
        }
        return out
    }

    @discardableResult
    static func dropExpired(_ queue: inout [Entry], now: Date = Date(),
                            config: Config = .default) -> Int {
        let before = queue.count
        queue.removeAll { now.timeIntervalSince($0.enqueuedAt) > config.ttl }
        return before - queue.count
    }
}
