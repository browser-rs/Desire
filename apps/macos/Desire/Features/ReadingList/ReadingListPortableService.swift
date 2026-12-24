import Foundation

/// 阅读列表迁移/导入导出服务（v0.9.52 B-25）。
///
/// 导出全部/当前筛选/仅未读为 `.desire-readinglist`（JSON）或 Netscape HTML；
/// 导入前只读预览（new/duplicate/conflict/invalid），确认后一次原子替换并记录
/// 一层内存 undo。只搬运标题/链接/保存与已读状态/摘要/标签；零网络、不碰离线副本。
@MainActor
enum ReadingListPortableService {
    struct ExportReceipt {
        var path: String
        var count: Int
        var bytes: Int
        var sha256: String
        var format: String
    }

    struct ApplyReceipt {
        var added: Int
        var replaced: Int
        var skipped: Int
        var invalid: Int
        var undoAvailable: Bool
    }

    struct UndoReceipt {
        var restored: Int
        var count: Int
    }

    private struct PendingPlan {
        var plan: ReadingListPortableCore.Plan
        var pack: ReadingListPortableCore.Pack
        var packURL: URL
        var packHash: String
        var expiresAt: Date
    }

    private struct LastReceipt {
        var beforeItems: [ReadingListItem]
        var addedIDs: [UUID]
        var replacedIDs: [UUID]
    }

    private static var pendingPlan: PendingPlan?
    private static var lastReceipt: LastReceipt?
    private static let planTTL: TimeInterval = 600

    static var undoAvailable: Bool { lastReceipt != nil }

    static func resetForTesting() {
        pendingPlan = nil
        lastReceipt = nil
    }

    // MARK: - Conversion

    private static func appVersion() -> String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.9.52"
    }

    private static func store() -> ReadingListStore {
        if let store = AppState.live?.readingListStore { return store }
        return ReadingListStore()
    }

    private static func portableEntry(from item: ReadingListItem) -> ReadingListPortableCore.Entry {
        ReadingListPortableCore.Entry(
            title: item.title, url: item.url, savedDate: item.savedDate,
            isRead: item.isRead, summary: item.summary, tags: item.tagList)
    }

    private static func existingItems(from items: [ReadingListItem]) -> [ReadingListPortableCore.ExistingItem] {
        items.map { item in
            ReadingListPortableCore.ExistingItem(
                id: item.id, title: item.title, url: item.url,
                isRead: item.isRead, summary: item.summary, tags: item.tagList)
        }
    }

    private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
    }

    // MARK: - Export

    static func export(to rawURL: URL, scope: ReadingListPortableCore.Scope,
                       format: ReadingListPortableCore.Format,
                       query: String = "", filter: ReadingListFilter = .all,
                       tag: String? = nil, overwrite: Bool = false) -> Result<ExportReceipt, ReadingListPortableCore.Failure> {
        let store = store()
        let target: URL
        switch format {
        case .json:
            var url = rawURL
            if url.pathExtension.isEmpty {
                url = url.appendingPathExtension(ReadingListPortableCore.fileExtension)
            }
            guard url.pathExtension.lowercased() == ReadingListPortableCore.fileExtension else {
                return .failure(.pathInvalid)
            }
            target = url
        case .html:
            target = rawURL
        }
        guard !isSymlink(target) else { return .failure(.pathInvalid) }
        let fm = FileManager.default
        if fm.fileExists(atPath: target.path), !overwrite {
            return .failure(.fileExists)
        }
        let selected: [ReadingListItem]
        switch scope {
        case .all:
            selected = store.items
        case .unread:
            selected = store.items.filter { !$0.isRead }
        case .filtered:
            let cached = Set(store.items.filter { store.cacheURL(for: $0.id) != nil }.map(\.id))
            selected = ReadingListFilter.apply(store.items, query: query, filter: filter,
                                               cachedIDs: cached, tag: tag)
        }
        let rawEntries = selected.map(portableEntry(from:))
        // 说明：导出允许空结果（写出空包/空 HTML），便于表达"当前筛选为空"。
        let data: Data
        let entries: [ReadingListPortableCore.Entry]
        if format == .json {
            if rawEntries.isEmpty {
                let empty = ReadingListPortableCore.Pack(
                    createdAt: Date(), appVersion: appVersion(), count: 0, items: [],
                    checksum: ReadingListPortableCore.checksum(for: []) ?? "")
                entries = []
                guard let encoded = ReadingListPortableCore.encode(empty),
                      encoded.count <= ReadingListPortableCore.maxBytes else {
                    return .failure(.writeFailed)
                }
                data = encoded
            } else {
                switch ReadingListPortableCore.makePack(items: rawEntries, appVersion: appVersion()) {
                case .success(let pack):
                    guard let encoded = ReadingListPortableCore.encode(pack),
                          encoded.count <= ReadingListPortableCore.maxBytes else {
                        return .failure(.packTooLarge)
                    }
                    entries = pack.items
                    data = encoded
                case .failure(let failure):
                    return .failure(failure)
                }
            }
        } else {
            let sanitized = rawEntries.map { ReadingListPortableCore.sanitizedEntry($0) }
            entries = sanitized
            data = Data(ReadingListPortableCore.encodeHTML(sanitized).utf8)
        }
        do {
            let dir = target.deletingLastPathComponent()
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let temp = dir.appendingPathComponent(".readinglist-\(UUID().uuidString).tmp")
            try data.write(to: temp, options: .atomic)
            guard let readBack = try? Data(contentsOf: temp), readBack == data else {
                try? fm.removeItem(at: temp)
                return .failure(.writeFailed)
            }
            if fm.fileExists(atPath: target.path) {
                _ = try fm.replaceItemAt(target, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: target)
            }
            return .success(ExportReceipt(
                path: target.path, count: entries.count, bytes: data.count,
                sha256: ReadingListPortableCore.sha256Hex(data), format: format.rawValue))
        } catch {
            return .failure(.writeFailed)
        }
    }

    // MARK: - Preview

    static func preview(packURL rawURL: URL, now: Date = Date()) -> Result<ReadingListPortableCore.Plan, ReadingListPortableCore.Failure> {
        guard !isSymlink(rawURL), FileManager.default.fileExists(atPath: rawURL.path) else {
            return .failure(.pathInvalid)
        }
        guard let data = try? Data(contentsOf: rawURL) else { return .failure(.readFailed) }
        guard data.count <= ReadingListPortableCore.maxBytes else { return .failure(.packTooLarge) }
        let pack: ReadingListPortableCore.Pack
        let isHTML = rawURL.pathExtension.lowercased() == ReadingListPortableCore.htmlExtension
            || rawURL.pathExtension.lowercased() == "htm"
        if isHTML {
            guard let text = String(data: data, encoding: .utf8) else { return .failure(.readFailed) }
            let parsed = ReadingListPortableCore.parseHTML(text)
            guard !parsed.isEmpty else { return .failure(.emptyPack) }
            switch ReadingListPortableCore.makePack(items: parsed, appVersion: appVersion(), now: now) {
            case .success(let value): pack = value
            case .failure(let failure): return .failure(failure)
            }
        } else {
            switch ReadingListPortableCore.decode(data: data) {
            case .success(let value): pack = value
            case .failure(let failure): return .failure(failure)
            }
        }
        let packHash = ReadingListPortableCore.sha256Hex(data)
        let existing = existingItems(from: store().items)
        let plan = ReadingListPortableCore.makePlan(pack: pack, packHash: packHash,
                                                    existing: existing, now: now)
        pendingPlan = PendingPlan(plan: plan, pack: pack, packURL: rawURL, packHash: packHash,
                                  expiresAt: now.addingTimeInterval(planTTL))
        return .success(plan)
    }

    // MARK: - Apply

    static func apply(planID: UUID, confirm: Bool,
                      resolutions: [Int: String] = [:],
                      now: Date = Date()) -> Result<ApplyReceipt, ReadingListPortableCore.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        guard let pending = pendingPlan, pending.plan.planID == planID else {
            return .failure(.planNotFound)
        }
        guard now <= pending.expiresAt else {
            pendingPlan = nil
            return .failure(.stalePlan)
        }
        guard !isSymlink(pending.packURL), let data = try? Data(contentsOf: pending.packURL) else {
            pendingPlan = nil
            return .failure(.stalePlan)
        }
        // 字节级哈希校验（JSON 与 HTML 同一口径）：文件在预览后被改动即 stale。
        guard ReadingListPortableCore.sha256Hex(data) == pending.packHash else {
            pendingPlan = nil
            return .failure(.stalePlan)
        }
        // 重新解码/解析并确认内容与预览时一致。
        if let text = String(data: data, encoding: .utf8),
           pending.packURL.pathExtension.lowercased() == "html" || pending.packURL.pathExtension.lowercased() == "htm" {
            let parsed = ReadingListPortableCore.parseHTML(text)
            guard !parsed.isEmpty,
                  case .success(let rebuilt) = ReadingListPortableCore.makePack(
                    items: parsed, appVersion: appVersion(), now: now),
                  rebuilt.items == pending.pack.items else {
                pendingPlan = nil
                return .failure(.stalePlan)
            }
            return applyResolved(pending: pending, pack: pending.pack,
                                 resolutions: resolutions, now: now)
        }
        guard case .success(let pack) = ReadingListPortableCore.decode(data: data) else {
            pendingPlan = nil
            return .failure(.stalePlan)
        }
        return applyResolved(pending: pending, pack: pack, resolutions: resolutions, now: now)
    }

    private static func applyResolved(pending: PendingPlan, pack: ReadingListPortableCore.Pack,
                                      resolutions: [Int: String],
                                      now: Date) -> Result<ApplyReceipt, ReadingListPortableCore.Failure> {
        let store = store()
        let current = store.items
        let existing = existingItems(from: current)
        guard ReadingListPortableCore.storeFingerprint(existing) == pending.plan.storeFingerprint else {
            pendingPlan = nil
            return .failure(.stalePlan)
        }
        let fresh = ReadingListPortableCore.makePlan(pack: pack, packHash: pending.packHash,
                                                     existing: existing, now: now)
        guard fresh.entries.map({ "\($0.index)|\($0.status.rawValue)|\($0.code ?? "")|\($0.existingID?.uuidString ?? "")" })
            == pending.plan.entries.map({ "\($0.index)|\($0.status.rawValue)|\($0.code ?? "")|\($0.existingID?.uuidString ?? "")" }) else {
            pendingPlan = nil
            return .failure(.stalePlan)
        }
        let parsed: [Int: ReadingListPortableCore.Resolution]
        switch ReadingListPortableCore.parseResolutions(resolutions, plan: pending.plan) {
        case .success(let value): parsed = value
        case .failure(let failure): return .failure(failure)
        }
        let updates: [ReadingListPortableCore.Update]
        switch ReadingListPortableCore.updates(plan: pending.plan, pack: pack, resolutions: parsed) {
        case .success(let value): updates = value
        case .failure(let failure): return .failure(failure)
        }

        let beforeItems = current
        var next = current
        var addedIDs: [UUID] = []
        var replacedIDs: [UUID] = []
        for update in updates {
            switch update.action {
            case "add":
                let entry = ReadingListPortableCore.sanitizedEntry(update.entry)
                let id = UUID()
                let item = ReadingListItem(
                    id: id, title: entry.title, url: entry.url,
                    savedDate: entry.savedDate ?? now, isRead: entry.isRead)
                var mutable = item
                mutable.summary = entry.summary
                mutable.tags = entry.tags.isEmpty ? nil : entry.tags
                mutable.updatedAt = now
                next.append(mutable)
                addedIDs.append(id)
            case "replace":
                if let existingID = update.existingID,
                   let idx = next.firstIndex(where: { $0.id == existingID }) {
                    let entry = ReadingListPortableCore.sanitizedEntry(update.entry)
                    // 只更新 title/tags/summary；保留 id/isRead/progress/cachedFile/savedDate。
                    next[idx].title = entry.title
                    next[idx].tags = entry.tags.isEmpty ? nil : entry.tags
                    next[idx].summary = entry.summary
                    next[idx].updatedAt = now
                    replacedIDs.append(existingID)
                }
            default:
                break
            }
        }
        let sortedNext = next.sorted { $0.savedDate > $1.savedDate }
        guard store.replaceAllForPortableApply(sortedNext) else {
            return .failure(.applyFailed)
        }
        lastReceipt = LastReceipt(beforeItems: beforeItems, addedIDs: addedIDs, replacedIDs: replacedIDs)
        pendingPlan = nil
        var skipped = 0, invalid = 0
        for entry in pending.plan.entries {
            switch entry.status {
            case .duplicate: skipped += 1
            case .conflict:
                if parsed[entry.index] == nil || parsed[entry.index] == .skip { skipped += 1 }
            case .invalid: invalid += 1
            case .new: break
            }
        }
        return .success(ApplyReceipt(
            added: addedIDs.count, replaced: replacedIDs.count, skipped: skipped,
            invalid: invalid, undoAvailable: lastReceipt != nil))
    }

    // MARK: - Undo

    static func undo() -> Result<UndoReceipt, ReadingListPortableCore.Failure> {
        guard let receipt = lastReceipt else { return .failure(.undoUnavailable) }
        guard store().replaceAllForPortableApply(receipt.beforeItems) else {
            return .failure(.applyFailed)
        }
        lastReceipt = nil
        return .success(UndoReceipt(restored: receipt.addedIDs.count + receipt.replacedIDs.count,
                                    count: receipt.beforeItems.count))
    }
}
