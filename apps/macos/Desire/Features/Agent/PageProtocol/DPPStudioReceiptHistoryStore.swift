import Combine
import Foundation
import os

/// Studio 本地执行回执历史存储（v0.9.37 F-08）。
/// 本地 `StorageRoot/dpp/studio-receipts.json`；原子写 + `.bak`；不进同步。
@MainActor
final class DPPStudioReceiptHistoryStore: ObservableObject {
    static let shared = DPPStudioReceiptHistoryStore()

    @Published private(set) var receipts: [DPPStudioReceiptHistoryCore.StoredReceipt] = []
    @Published private(set) var loadWarning: String?

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                                    category: "dpp-studio-history")

    private static var fileURL: URL {
        StorageRoot.directory
            .appendingPathComponent("dpp", isDirectory: true)
            .appendingPathComponent("studio-receipts.json")
    }

    private init() {
        load()
    }

    private func load() {
        let url = Self.fileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            receipts = []
            loadWarning = nil
            return
        }
        guard let data = try? Data(contentsOf: url),
              let decoded = DPPStudioReceiptHistoryCore.decode(data) else {
            receipts = []
            loadWarning = "corrupt-history-file"
            return
        }
        receipts = Array(decoded.prefix(DPPStudioReceiptHistoryCore.maxEntries))
        loadWarning = nil
    }

    @discardableResult
    func record(_ receipt: DPPStudioExecutionCore.Receipt) -> DPPStudioReceiptHistoryCore.StoredReceipt {
        let stored = DPPStudioReceiptHistoryCore.stored(from: receipt)
        receipts = DPPStudioReceiptHistoryCore.append(stored, to: receipts)
        persist()
        return stored
    }

    func reload() {
        load()
    }

    func clear() -> Bool {
        receipts = []
        loadWarning = nil
        return persist()
    }

    @discardableResult
    private func persist() -> Bool {
        guard let data = DPPStudioReceiptHistoryCore.encode(receipts) else { return false }
        let fm = FileManager.default
        let url = Self.fileURL
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            if fm.fileExists(atPath: url.path) {
                let bak = url.appendingPathExtension("bak")
                try? fm.removeItem(at: bak)
                try? fm.copyItem(at: url, to: bak)
            }
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            Self.log.error("studio receipt history persist failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func bridgeList(limit: Int) -> [String: Any] {
        let capped = max(1, min(limit, DPPStudioReceiptHistoryCore.maxEntries))
        return ["ok": true,
                "count": min(capped, receipts.count),
                "total": receipts.count,
                "loadWarning": loadWarning ?? NSNull(),
                "receipts": Array(receipts.prefix(capped)).map(\.bridgeJSON)]
    }
}
