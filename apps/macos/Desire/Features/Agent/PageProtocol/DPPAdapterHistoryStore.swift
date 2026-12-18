import Foundation

/// DPP 适配包历史快照/回滚服务（v0.9.39 F-10）。
///
/// 目录：`StorageRoot/dpp-adapter-history/<safeName>/<entryID>/{manifest.json,adapter.json}`。
/// 覆盖前快照失败会 abort 替换；回滚需 confirm、校验 hash/decode/name/pin，
/// 先把当前版本快照为 pre-restore，回滚后默认禁用需显式启用。
@MainActor
enum DPPAdapterHistoryStore {
    static var root: URL {
        let dir = StorageRoot.directory.appendingPathComponent("dpp-adapter-history", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func adapterDirectory(_ name: String) -> URL {
        root.appendingPathComponent(FilePathing.sanitizeFileName(name), isDirectory: true)
    }

    static func entryDirectory(_ name: String, id: String) -> URL? {
        guard DPPAdapterHistoryCore.validateEntryID(id) else { return nil }
        return adapterDirectory(name).appendingPathComponent(id, isDirectory: true)
    }

    static func failure(_ code: String, _ extra: [String: Any] = [:]) -> [String: Any] {
        var out: [String: Any] = ["ok": false, "code": code, "error": "Error: \(code)"]
        for (k, v) in extra { out[k] = v }
        return out
    }

    private static func prune(adapterName: String) {
        let fm = FileManager.default
        let dir = adapterDirectory(adapterName)
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        let entries: [(id: String, date: Date)] = names.compactMap { name in
            guard DPPAdapterHistoryCore.validateEntryID(name) else { return nil }
            let attrs = try? fm.attributesOfItem(atPath: dir.appendingPathComponent(name).path)
            let mtime = (attrs?[.modificationDate] as? Date) ?? Date.distantPast
            return (name, DPPAdapterHistoryCore.parseDate(name) ?? mtime)
        }
        for stale in DPPAdapterHistoryCore.pruned(entries) {
            try? fm.removeItem(at: dir.appendingPathComponent(stale, isDirectory: true))
        }
    }

    /// 覆盖前给目标当前内容做快照；目标不存在返回 nil。失败必须 abort 调用方写入。
    enum SnapshotError: String, Error, Equatable {
        case backupFailed = "backup-failed"
    }

    static func snapshotBeforeReplace(adapterName: String, target: URL,
                                      reason: DPPAdapterHistoryCore.Reason,
                                      now: Date = Date()) -> Result<String?, SnapshotError> {
        let fm = FileManager.default
        guard DPPAdapterHistoryCore.validName(adapterName) else { return .failure(.backupFailed) }
        guard fm.fileExists(atPath: target.path) else { return .success(nil) }
        guard let data = try? Data(contentsOf: target),
              data.count > 0, data.count <= DPPAdapterHistoryCore.maxEntryBytes else {
            return .failure(.backupFailed)
        }
        let (adapter, _) = DPPAdapter.decode(data)
        let entryID = DPPAdapterHistoryCore.entryID(date: now)
        let dir = adapterDirectory(adapterName)
        let entryDir = dir.appendingPathComponent(entryID, isDirectory: true)
        let manifest = DPPAdapterHistoryCore.Manifest(
            adapterName: adapter?.name ?? adapterName,
            savedAt: now, reason: reason, adapterVersion: adapter?.version,
            packageHash: DPPAdapterHistoryCore.sha256Hex(data),
            bytes: data.count, sourceFile: target.lastPathComponent)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let manifestData = try? encoder.encode(manifest) else {
            return .failure(.backupFailed)
        }
        do {
            try fm.createDirectory(at: entryDir, withIntermediateDirectories: true)
            try manifestData.write(to: entryDir.appendingPathComponent("manifest.json"), options: .atomic)
            try data.write(to: entryDir.appendingPathComponent("adapter.json"), options: .atomic)
        } catch {
            try? fm.removeItem(at: entryDir)
            return .failure(.backupFailed)
        }
        prune(adapterName: adapterName)
        return .success(entryID)
    }

    private static func loadEntry(adapterName: String, entryID: String) -> (entry: DPPAdapterHistoryCore.EntryInfo,
                                                                           manifest: DPPAdapterHistoryCore.Manifest?,
                                                                           data: Data?) {
        let fm = FileManager.default
        let fallbackDate = DPPAdapterHistoryCore.parseDate(entryID) ?? Date.distantPast
        guard let dir = entryDirectory(adapterName, id: entryID),
              fm.fileExists(atPath: dir.path) else {
            return (.init(id: entryID, savedAt: fallbackDate, reason: "unknown",
                          adapterVersion: nil, bytes: 0, packageHash: "", valid: false,
                          invalidReason: "missing-entry"), nil, nil)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let manifestData = try? Data(contentsOf: dir.appendingPathComponent("manifest.json")),
              let manifest = try? decoder.decode(DPPAdapterHistoryCore.Manifest.self, from: manifestData) else {
            return (.init(id: entryID, savedAt: fallbackDate, reason: "unknown",
                          adapterVersion: nil, bytes: 0, packageHash: "", valid: false,
                          invalidReason: "invalid-manifest"), nil, nil)
        }
        if let reason = DPPAdapterHistoryCore.validateManifest(manifest) {
            return (.init(id: entryID, savedAt: manifest.savedAt, reason: manifest.reason,
                          adapterVersion: manifest.adapterVersion, bytes: manifest.bytes,
                          packageHash: manifest.packageHash, valid: false,
                          invalidReason: reason), manifest, nil)
        }
        guard manifest.adapterName == adapterName else {
            return (.init(id: entryID, savedAt: manifest.savedAt, reason: manifest.reason,
                          adapterVersion: manifest.adapterVersion, bytes: manifest.bytes,
                          packageHash: manifest.packageHash, valid: false,
                          invalidReason: "adapter-mismatch"), manifest, nil)
        }
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("adapter.json")) else {
            return (.init(id: entryID, savedAt: manifest.savedAt, reason: manifest.reason,
                          adapterVersion: manifest.adapterVersion, bytes: manifest.bytes,
                          packageHash: manifest.packageHash, valid: false,
                          invalidReason: "missing-adapter"), manifest, nil)
        }
        guard data.count == manifest.bytes else {
            return (.init(id: entryID, savedAt: manifest.savedAt, reason: manifest.reason,
                          adapterVersion: manifest.adapterVersion, bytes: data.count,
                          packageHash: manifest.packageHash, valid: false,
                          invalidReason: "size-mismatch"), manifest, data)
        }
        guard DPPAdapterHistoryCore.normalizedDigest(manifest.packageHash)
                == DPPAdapterHistoryCore.sha256Hex(data) else {
            return (.init(id: entryID, savedAt: manifest.savedAt, reason: manifest.reason,
                          adapterVersion: manifest.adapterVersion, bytes: data.count,
                          packageHash: manifest.packageHash, valid: false,
                          invalidReason: "hash-mismatch"), manifest, data)
        }
        let decoded = DPPAdapter.decode(data)
        guard let adapter = decoded.adapter, adapter.name == adapterName else {
            return (.init(id: entryID, savedAt: manifest.savedAt, reason: manifest.reason,
                          adapterVersion: manifest.adapterVersion, bytes: data.count,
                          packageHash: manifest.packageHash, valid: false,
                          invalidReason: "decode-failed"), manifest, data)
        }
        return (.init(id: entryID, savedAt: manifest.savedAt, reason: manifest.reason,
                      adapterVersion: manifest.adapterVersion ?? adapter.version,
                      bytes: data.count, packageHash: manifest.packageHash, valid: true,
                      invalidReason: nil), manifest, data)
    }

    /// 只读载入一条有效历史快照（v0.9.40 F-11 diff 用；不修改存储/启用状态）。
    static func validSnapshot(adapterName: String, entryID: String)
        -> (adapter: DPPAdapter?, manifest: DPPAdapterHistoryCore.Manifest?, code: String?) {
        guard DPPAdapterHistoryCore.validName(adapterName),
              DPPAdapterHistoryCore.validateEntryID(entryID) else {
            return (nil, nil, "invalid-input")
        }
        guard let dir = entryDirectory(adapterName, id: entryID),
              FileManager.default.fileExists(atPath: dir.path) else {
            return (nil, nil, "history-not-found")
        }
        let loaded = loadEntry(adapterName: adapterName, entryID: entryID)
        guard loaded.entry.valid, let manifest = loaded.manifest,
              let data = loaded.data else {
            return (nil, nil, "invalid-backup")
        }
        let decoded = DPPAdapter.decode(data)
        guard let adapter = decoded.adapter, adapter.name == adapterName else {
            return (nil, nil, "invalid-backup")
        }
        return (adapter, manifest, nil)
    }

    static func history(adapterName: String) -> [String: Any] {
        guard DPPAdapterHistoryCore.validName(adapterName) else {
            return failure("invalid-input")
        }
        let fm = FileManager.default
        let dir = adapterDirectory(adapterName)
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        var entries: [DPPAdapterHistoryCore.EntryInfo] = []
        for name in names where DPPAdapterHistoryCore.validateEntryID(name) {
            var isDir: ObjCBool = false
            let path = dir.appendingPathComponent(name).path
            guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { continue }
            entries.append(loadEntry(adapterName: adapterName, entryID: name).entry)
        }
        entries.sort { a, b in
            a.savedAt != b.savedAt ? a.savedAt > b.savedAt : a.id > b.id
        }
        return ["ok": true, "name": adapterName,
                "entries": entries.map(\.bridgeJSON),
                "invalidCount": entries.filter { !$0.valid }.count]
    }

    static func restore(adapterName: String, entryID: String, confirm: Bool) -> [String: Any] {
        guard confirm else { return failure("confirm-required") }
        guard DPPAdapterHistoryCore.validName(adapterName),
              DPPAdapterHistoryCore.validateEntryID(entryID) else {
            return failure("invalid-input")
        }
        guard let dir = entryDirectory(adapterName, id: entryID),
              FileManager.default.fileExists(atPath: dir.path) else {
            return failure("history-not-found")
        }
        let loaded = loadEntry(adapterName: adapterName, entryID: entryID)
        guard let manifest = loaded.manifest, let data = loaded.data, loaded.entry.valid else {
            return failure("invalid-backup")
        }
        let decoded = DPPAdapter.decode(data)
        guard let adapter = decoded.adapter, adapter.name == adapterName else {
            return failure("invalid-backup")
        }
        let pinned = DPPAdapterTrustStore.shared.pinnedVersion(adapter: adapterName)
        if let pinned {
            let version = manifest.adapterVersion ?? adapter.version ?? 0
            guard version > pinned else {
                return failure("version-pinned", ["pinned": pinned, "version": version])
            }
        }
        let store = DPPAdapterStore.shared
        let target = DPPAdapterStore.directory.appendingPathComponent(
            store.fileNameForAdapter(adapterName) ?? "\(adapterName).json")
        if FileManager.default.fileExists(atPath: target.path) {
            if case .failure(let error) = snapshotBeforeReplace(
                adapterName: adapterName, target: target, reason: .preRestore) {
                return failure(error.rawValue)
            }
        }
        do {
            try store.replaceWithRestoredAdapter(data: data, adapterName: adapterName)
        } catch {
            return failure("write-failed")
        }
        var out: [String: Any] = ["ok": true, "restored": true, "name": adapterName,
                                  "historyID": entryID, "needsEnable": true,
                                  "enabled": false]
        if let version = manifest.adapterVersion ?? adapter.version { out["version"] = version }
        return out
    }

    static func removeAll(adapterName: String) {
        guard DPPAdapterHistoryCore.validName(adapterName) else { return }
        try? FileManager.default.removeItem(at: adapterDirectory(adapterName))
    }
}
