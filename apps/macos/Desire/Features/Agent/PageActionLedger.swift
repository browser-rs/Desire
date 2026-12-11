import Foundation

/// 破坏性动作账本（v0.9.17 ③-2）：只在内存、环形 100 条。
/// 记录时间/工具/目标/命中词/用户决定；不存页面正文，不落盘。
@MainActor
final class PageActionLedger {
    static let shared = PageActionLedger()

    struct Row: Identifiable, Equatable, Sendable {
        let id = UUID()
        let at: Date
        let tool: String
        let target: String
        let phrase: String
        let decision: String
    }

    static let cap = 100

    private(set) var rows: [Row] = []

    func record(tool: String, target: String, phrase: String, decision: String) {
        rows.insert(Row(at: Date(), tool: tool,
                        target: String(target.prefix(160)),
                        phrase: String(phrase.prefix(80)),
                        decision: decision), at: 0)
        if rows.count > Self.cap {
            rows.removeLast(rows.count - Self.cap)
        }
    }

    func clear() {
        rows.removeAll()
    }
}
