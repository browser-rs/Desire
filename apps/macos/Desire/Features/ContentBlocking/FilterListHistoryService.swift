import Foundation

/// 过滤订阅历史本机存储（v0.9.42 B-13）。
///
/// 位置 `StorageRoot/filter-history/<listID>/<entryID>/{meta.json,rules.txt}`；
/// 版本目录原子写+回读校验；损坏/缺文件只标 invalid，不影响当前列表或其它版本。
nonisolated enum FilterListHistoryService {
    struct StoredVersion: Equatable, Sendable {
        var id: String
        var meta: FilterListHistoryCore.VersionMeta?
        var data: Data?
        var valid: Bool
        var errorCode: String?
    }

    private static func rootDirectory() -> URL {
        StorageRoot.directory.appendingPathComponent("filter-history", isDirectory: true)
    }

    static func directory(for listID: String) -> URL? {
        guard FilterListHistoryCore.validListID(listID) else { return nil }
        return rootDirectory().appendingPathComponent(listID, isDirectory: true)
    }

    static func rawFileData(listID: String) -> Data? {
        guard let dir = directory(for: listID) else { return nil }
        let url = dir.appendingPathComponent("current.raw", isDirectory: false)
        return try? Data(contentsOf: url)
    }

    private static func rootEntryDirectories(listID: String) -> [URL] {
        guard let dir = directory(for: listID) else { return [] }
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey],
                                                      options: [.skipsHiddenFiles]) else { return [] }
        return urls.filter { url in
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            return isDir && FilterListHistoryCore.validID(url.lastPathComponent)
        }
    }

    static func versions(for listID: String) -> [StoredVersion] {
        var rows: [StoredVersion] = []
        for entry in rootEntryDirectories(listID: listID) {
            let id = entry.lastPathComponent
            let metaURL = entry.appendingPathComponent("meta.json")
            let rawURL = entry.appendingPathComponent("rules.txt")
            guard let metaData = try? Data(contentsOf: metaURL),
                  let meta = FilterListHistoryCore.decodeMeta(metaData) else {
                rows.append(StoredVersion(id: id, meta: nil, data: nil, valid: false,
                                          errorCode: "invalid-history"))
                continue
            }
            guard meta.id == id else {
                rows.append(StoredVersion(id: id, meta: nil, data: nil, valid: false,
                                          errorCode: "invalid-history"))
                continue
            }
            guard let rawData = try? Data(contentsOf: rawURL) else {
                rows.append(StoredVersion(id: id, meta: meta, data: nil, valid: false,
                                          errorCode: "invalid-history"))
                continue
            }
            if FilterListHistoryCore.validate(meta: meta, rawData: rawData) {
                rows.append(StoredVersion(id: id, meta: meta, data: rawData, valid: true, errorCode: nil))
            } else {
                rows.append(StoredVersion(id: id, meta: meta, data: nil, valid: false,
                                          errorCode: "invalid-history"))
            }
        }
        return rows.sorted { a, b in
            let da = a.meta?.capturedAt ?? FilterListHistoryCore.parseID(a.id) ?? .distantPast
            let db = b.meta?.capturedAt ?? FilterListHistoryCore.parseID(b.id) ?? .distantPast
            if da != db { return da > db }
            return a.id > b.id
        }
    }

    static func version(listID: String, entryID: String) -> StoredVersion? {
        versions(for: listID).first { $0.id == entryID }
    }

    private static func prune(listID: String) {
        let fm = FileManager.default
        let rows = versions(for: listID)
        let valid = rows.filter { $0.valid && $0.meta != nil }
        var kept: [StoredVersion] = []
        var total = 0
        for row in valid {
            let bytes = row.data?.count ?? 0
            if kept.count >= FilterListHistoryCore.maxVersionsPerList { break }
            if !kept.isEmpty && total + bytes > FilterListHistoryCore.maxHistoryTotalBytes { break }
            kept.append(row)
            total += bytes
        }
        let keptIDs = Set(kept.map(\.id))
        for row in valid where !keptIDs.contains(row.id) {
            if let dir = directory(for: listID) {
                try? fm.removeItem(at: dir.appendingPathComponent(row.id, isDirectory: true))
            }
        }
    }

    static func capture(listID: String, rawData: Data, reason: String, sourceHost: String,
                        ruleCount: Int?, now: Date = Date())
        -> Result<FilterListHistoryCore.CaptureResult, FilterListHistoryCore.Failure> {
        guard FilterListHistoryCore.validListID(listID) else { return .failure(.invalidInput) }
        guard !rawData.isEmpty, rawData.count <= FilterListHistoryCore.maxRawBytes,
              let text = String(data: rawData, encoding: .utf8) else {
            return .failure(rawData.count > FilterListHistoryCore.maxRawBytes ? .tooLarge : .invalidUTF8)
        }
        let sha = FilterListHistoryCore.sha256Hex(rawData)
        // 相同原始内容不重复保存；复用已有有效版本（不伪造新时间）。
        if let existing = versions(for: listID).first(where: {
            $0.valid && $0.meta?.sha256 == sha && $0.meta?.bytes == rawData.count && $0.meta != nil
        }), let meta = existing.meta {
            return .success(.init(meta: meta, created: false))
        }
        let stats = FilterListHistoryCore.rawStats(text)
        let id = FilterListHistoryCore.makeID(reason: reason, now: now)
        let meta = FilterListHistoryCore.VersionMeta(
            id: id, capturedAt: now, reason: reason,
            sourceHost: sourceHost.lowercased(), bytes: rawData.count,
            lineCount: stats.lineCount, ruleLineCount: stats.ruleLineCount,
            sha256: sha, ruleCount: ruleCount)
        guard let metaData = FilterListHistoryCore.metaJSON(meta) else {
            return .failure(.invalidMeta)
        }
        guard let listDir = directory(for: listID) else { return .failure(.invalidInput) }
        let fm = FileManager.default
        let temp = listDir.appendingPathComponent(".\(id).tmp-\(UUID().uuidString)", isDirectory: true)
        let final = listDir.appendingPathComponent(id, isDirectory: true)
        do {
            try fm.createDirectory(at: listDir, withIntermediateDirectories: true)
            guard !fm.fileExists(atPath: final.path) else { return .failure(.verificationFailed) }
            try fm.createDirectory(at: temp, withIntermediateDirectories: true)
            let metaURL = temp.appendingPathComponent("meta.json")
            let rawURL = temp.appendingPathComponent("rules.txt")
            try metaData.write(to: metaURL, options: .atomic)
            try rawData.write(to: rawURL, options: .atomic)
            let readMeta = try Data(contentsOf: metaURL)
            let readRaw = try Data(contentsOf: rawURL)
            guard readRaw == rawData, readMeta == metaData,
                  let decoded = FilterListHistoryCore.decodeMeta(readMeta),
                  FilterListHistoryCore.validate(meta: decoded, rawData: readRaw) else {
                try? fm.removeItem(at: temp)
                return .failure(.verificationFailed)
            }
            try fm.moveItem(at: temp, to: final)
            prune(listID: listID)
            return .success(.init(meta: meta, created: true))
        } catch {
            try? fm.removeItem(at: temp)
            return .failure(.writeFailed)
        }
    }

    static func removeEntry(listID: String, entryID: String) {
        guard FilterListHistoryCore.validListID(listID),
              FilterListHistoryCore.validID(entryID),
              let dir = directory(for: listID) else { return }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(entryID, isDirectory: true))
    }

    static func clear(listID: String) -> Bool {
        guard FilterListHistoryCore.validListID(listID),
              let dir = directory(for: listID) else { return false }
        try? FileManager.default.removeItem(at: dir)
        return true
    }
}
