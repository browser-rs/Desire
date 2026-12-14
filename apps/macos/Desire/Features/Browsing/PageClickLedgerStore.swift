import Combine
import Foundation

/// 点击账本宿主 Store（v0.9.24 ③-1）：按标签页内存保留最近 30 次主框架点击；
/// 不落盘、关标签即清、值永不记录。跨导航保留。
@MainActor
final class PageClickLedgerStore: ObservableObject {
    static let shared = PageClickLedgerStore()

    @Published private(set) var ledgers: [UUID: [PageClickLedgerCore.Entry]] = [:]

    private init() {}

    func entries(for tabID: UUID) -> [PageClickLedgerCore.Entry] {
        ledgers[tabID] ?? []
    }

    func count(for tabID: UUID) -> Int {
        ledgers[tabID]?.count ?? 0
    }

    @discardableResult
    func record(_ dict: [String: Any], tabID: UUID, fallbackURL: String? = nil) -> PageClickLedgerCore.Entry? {
        guard let entry = PageClickLedgerCore.entry(from: dict, fallbackURL: fallbackURL) else { return nil }
        let next = PageClickLedgerCore.appended(ledgers[tabID] ?? [], entry: entry)
        ledgers[tabID] = next
        return next.last
    }

    func clear(tabID: UUID) {
        ledgers.removeValue(forKey: tabID)
    }

    func drop(tabID: UUID) {
        ledgers.removeValue(forKey: tabID)
    }
}
