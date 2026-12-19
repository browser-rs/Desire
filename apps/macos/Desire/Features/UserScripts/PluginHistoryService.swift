import Foundation
import os

/// 扩展历史本机存储与恢复事务（v0.9.43 B-14）。
///
/// 位置：`StorageRoot/plugin-history/<pluginID>/<entryID>/{meta.json,plugin.json,resources/}`。
/// 快照写入先落到同目录 `.tmp-<uuid>`，逐文件回读校验后原子 rename；恢复先捕获
/// 当前为 `before-restore`，资源目录临时写入 + 备份旧目录，失败回滚，零半更新。
@MainActor
final class PluginHistoryService {
    static let shared = PluginHistoryService()
    private init() {}

    struct Entry: Identifiable, Equatable, Sendable {
        var id: String
        var meta: PluginHistoryCore.EntryMeta?
        var valid: Bool
        var errorCode: String?
    }

    struct RestoreReceipt: Equatable, Sendable {
        var pluginID: UUID
        var entryID: String
        var restoredVersion: String
        var resourceFileCount: Int
        var resourcesBytes: Int
        var restoredAt: Date
        var beforeRestoreEntryID: String?
        var historyEntryID: String?
    }

    // MARK: - Paths / encoding

    private var rootDirectory: URL {
        StorageRoot.directory.appendingPathComponent("plugin-history", isDirectory: true)
    }

    private func pluginDirectory(_ pluginID: UUID) -> URL {
        rootDirectory.appendingPathComponent(pluginID.uuidString, isDirectory: true)
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        JSONDecoder()
    }

    // MARK: - Resource scanning

    private struct ScannedResource {
        var relativePath: String
        var size: Int
        var sha256: String
        var data: Data
    }

    private struct ResourceScan {
        var files: [ScannedResource]
        var manifest: [String: String]
        var sizes: [String: Int]
        var totalBytes: Int

        static let empty = ResourceScan(files: [], manifest: [:], sizes: [:], totalBytes: 0)
    }

    private struct LoadedSnapshot {
        var meta: PluginHistoryCore.EntryMeta
        var plugin: Plugin
        var resourcesDir: URL?
        var files: [ScannedResource]
        var manifest: [String: String]
        var sizes: [String: Int]
        var totalBytes: Int
    }

    private enum TransactionError: Error {
        case failed
        case verifyFailed
    }

    /// 读取插件当前资源目录（无资源/目录缺失返回空清单；符号链接/路径穿越/
    /// 超限返回失败，绝不跟随逃逸路径）。
    private func loadCurrentResources(for plugin: Plugin)
        -> Result<ResourceScan, PluginHistoryCore.Failure> {
        guard let raw = plugin.resourcesPath, !raw.isEmpty else {
            return .success(.empty)
        }
        guard PluginHistoryCore.isValidResourcePath(raw) else {
            return .failure(.invalidInput)
        }
        guard let dir = PluginResources.directory(for: raw) else {
            return .success(.empty)
        }
        return scanResources(directory: dir)
    }

    private func scanResources(directory: URL)
        -> Result<ResourceScan, PluginHistoryCore.Failure> {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir),
              isDir.boolValue else {
            return .failure(.invalidInput)
        }
        if (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            return .failure(.invalidInput)
        }
        var files: [ScannedResource] = []
        var total = 0
        var failure: PluginHistoryCore.Failure?

        func walk(_ dir: URL, prefix: String, depth: Int) {
            if failure != nil { return }
            guard depth <= 64 else {
                failure = .invalidInput
                return
            }
            let names: [String]
            do {
                names = try fm.contentsOfDirectory(atPath: dir.path).sorted()
            } catch {
                failure = .historyWriteFailed
                return
            }
            for name in names {
                if failure != nil { return }
                let relative = prefix.isEmpty ? name : "\(prefix)/\(name)"
                guard PluginHistoryCore.isValidResourcePath(relative) else {
                    failure = .invalidInput
                    return
                }
                let child = dir.appendingPathComponent(name)
                guard let values = try? child.resourceValues(forKeys: [
                    .isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .fileSizeKey
                ]) else {
                    failure = .historyWriteFailed
                    return
                }
                if values.isSymbolicLink == true {
                    failure = .invalidInput
                    return
                }
                if values.isDirectory == true {
                    walk(child, prefix: relative, depth: depth + 1)
                    continue
                }
                guard values.isRegularFile == true else {
                    failure = .invalidInput
                    return
                }
                let declaredSize = values.fileSize ?? 0
                if declaredSize < 0 {
                    failure = .invalidInput
                    return
                }
                if files.count >= PluginHistoryCore.maxResourceFiles {
                    failure = .resourcesTooLarge
                    return
                }
                if total > PluginHistoryCore.maxSnapshotBytes - declaredSize {
                    failure = .resourcesTooLarge
                    return
                }
                guard let data = try? Data(contentsOf: child) else {
                    failure = .historyWriteFailed
                    return
                }
                let actualSize = data.count
                if total > PluginHistoryCore.maxSnapshotBytes - actualSize {
                    failure = .resourcesTooLarge
                    return
                }
                total += actualSize
                files.append(ScannedResource(
                    relativePath: relative, size: actualSize,
                    sha256: PluginHistoryCore.sha256Hex(data), data: data))
            }
        }

        walk(directory, prefix: "", depth: 0)
        if let failure { return .failure(failure) }
        var manifest: [String: String] = [:]
        var sizes: [String: Int] = [:]
        for file in files {
            manifest[file.relativePath] = file.sha256
            sizes[file.relativePath] = file.size
        }
        return .success(ResourceScan(
            files: files, manifest: manifest, sizes: sizes, totalBytes: total))
    }

    private func isRegularFileNotSymlink(_ url: URL) -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return false
        }
        guard let values = try? url.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey
        ]) else { return false }
        return values.isRegularFile == true && values.isSymbolicLink != true
    }

    // MARK: - Snapshot loading

    private func loadSnapshot(pluginID: UUID, entryID: String)
        -> Result<LoadedSnapshot, PluginHistoryCore.Failure> {
        guard PluginHistoryCore.validateID(entryID) else { return .failure(.invalidID) }
        let fm = FileManager.default
        let entryDir = pluginDirectory(pluginID).appendingPathComponent(entryID, isDirectory: true)
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: entryDir.path, isDirectory: &isDir),
              isDir.boolValue else {
            return .failure(.historyNotFound)
        }
        if (try? entryDir.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            return .failure(.invalidHistory)
        }
        let metaURL = entryDir.appendingPathComponent("meta.json")
        let pluginURL = entryDir.appendingPathComponent("plugin.json")
        guard isRegularFileNotSymlink(metaURL), isRegularFileNotSymlink(pluginURL),
              let metaData = try? Data(contentsOf: metaURL),
              let meta = try? Self.decoder().decode(PluginHistoryCore.EntryMeta.self, from: metaData),
              meta.id == entryID, meta.pluginID == pluginID,
              let pluginData = try? Data(contentsOf: pluginURL),
              let plugin = try? Self.decoder().decode(Plugin.self, from: pluginData) else {
            return .failure(.invalidHistory)
        }
        let resourcesDir = entryDir.appendingPathComponent("resources", isDirectory: true)
        var scan = ResourceScan.empty
        var resourcesExist = false
        var resourcesIsDir: ObjCBool = false
        if fm.fileExists(atPath: resourcesDir.path, isDirectory: &resourcesIsDir) {
            guard resourcesIsDir.boolValue else { return .failure(.invalidHistory) }
            switch scanResources(directory: resourcesDir) {
            case .failure:
                return .failure(.invalidHistory)
            case .success(let scanned):
                scan = scanned
                resourcesExist = true
            }
        }
        if !resourcesExist, meta.resourceFileCount != 0 || meta.resourcesBytes != 0 {
            return .failure(.invalidHistory)
        }
        if PluginHistoryCore.validate(meta: meta, plugin: plugin,
                                      resourceFiles: scan.sizes) != nil {
            return .failure(.invalidHistory)
        }
        guard PluginHistoryCore.contentHash(plugin: plugin,
                                            resourceManifest: scan.manifest) == meta.contentHash else {
            return .failure(.invalidHistory)
        }
        let returnedDir = scan.files.isEmpty ? nil : resourcesDir
        return .success(LoadedSnapshot(
            meta: meta, plugin: plugin, resourcesDir: returnedDir,
            files: scan.files, manifest: scan.manifest, sizes: scan.sizes,
            totalBytes: scan.totalBytes))
    }

    // MARK: - Capture

    func capture(plugin: Plugin, reason: PluginHistoryCore.Reason, now: Date = Date())
        -> Result<String, PluginHistoryCore.Failure> {
        let scan: ResourceScan
        switch loadCurrentResources(for: plugin) {
        case .failure(let failure): return .failure(failure)
        case .success(let scanned): scan = scanned
        }
        if scan.totalBytes > PluginHistoryCore.maxSnapshotBytes {
            return .failure(.resourcesTooLarge)
        }
        guard let pluginData = try? Self.encoder().encode(plugin),
              pluginData.count <= PluginHistoryCore.maxSnapshotBytes - scan.totalBytes else {
            return .failure(.resourcesTooLarge)
        }
        let entryID = PluginHistoryCore.makeID(now: now)
        let meta = PluginHistoryCore.EntryMeta(
            id: entryID, pluginID: plugin.id, capturedAt: now, reason: reason,
            name: plugin.name, version: plugin.version,
            packageHash: plugin.packageHash, signatureVerified: plugin.signatureVerified,
            resourcesBytes: scan.totalBytes, resourceFileCount: scan.files.count,
            contentHash: PluginHistoryCore.contentHash(
                plugin: plugin, resourceManifest: scan.manifest))
        if let failure = PluginHistoryCore.validate(
            meta: meta, plugin: plugin, resourceFiles: scan.sizes) {
            return .failure(failure)
        }
        guard let metaData = try? Self.encoder().encode(meta) else {
            return .failure(.historyWriteFailed)
        }

        let fm = FileManager.default
        let pluginDir = pluginDirectory(plugin.id)
        let finalDir = pluginDir.appendingPathComponent(entryID, isDirectory: true)
        let tempDir = pluginDir.appendingPathComponent(".tmp-\(UUID().uuidString)",
                                                      isDirectory: true)
        do {
            try fm.createDirectory(at: pluginDir, withIntermediateDirectories: true)
            guard !fm.fileExists(atPath: finalDir.path) else {
                throw TransactionError.failed
            }
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
            try metaData.write(to: tempDir.appendingPathComponent("meta.json"),
                               options: .atomic)
            try pluginData.write(to: tempDir.appendingPathComponent("plugin.json"),
                                 options: .atomic)
            if !scan.files.isEmpty {
                let resourcesDir = tempDir.appendingPathComponent("resources", isDirectory: true)
                try fm.createDirectory(at: resourcesDir, withIntermediateDirectories: true)
                for file in scan.files {
                    let dest = resourcesDir.appendingPathComponent(file.relativePath)
                    try fm.createDirectory(at: dest.deletingLastPathComponent(),
                                           withIntermediateDirectories: true)
                    try file.data.write(to: dest, options: .atomic)
                    let readBack = try Data(contentsOf: dest)
                    guard readBack.count == file.size,
                          PluginHistoryCore.sha256Hex(readBack) == file.sha256 else {
                        throw TransactionError.verifyFailed
                    }
                }
            }
            let readMetaData = try Data(contentsOf: tempDir.appendingPathComponent("meta.json"))
            guard let readMeta = try? Self.decoder().decode(
                PluginHistoryCore.EntryMeta.self, from: readMetaData),
                readMeta.id == entryID,
                readMeta.pluginID == plugin.id,
                readMeta.reason == reason,
                readMeta.name == plugin.name,
                readMeta.version == plugin.version,
                readMeta.resourcesBytes == scan.totalBytes,
                readMeta.resourceFileCount == scan.files.count,
                readMeta.contentHash == meta.contentHash else {
                throw TransactionError.verifyFailed
            }
            let readPluginData = try Data(contentsOf: tempDir.appendingPathComponent("plugin.json"))
            guard let readPlugin = try? Self.decoder().decode(Plugin.self, from: readPluginData),
                  readPlugin.id == plugin.id else {
                throw TransactionError.verifyFailed
            }
            try fm.moveItem(at: tempDir, to: finalDir)
        } catch {
            try? fm.removeItem(at: tempDir)
            return .failure(.historyWriteFailed)
        }
        pruneAfterCapture()
        return .success(entryID)
    }

    private func pruneAfterCapture() {
        let fm = FileManager.default
        let root = rootDirectory
        guard let pluginDirs = try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]) else { return }
        var metas: [PluginHistoryCore.EntryMeta] = []
        var owners: [String: UUID] = [:]
        for pluginDir in pluginDirs {
            guard let pluginID = UUID(uuidString: pluginDir.lastPathComponent),
                  (try? pluginDir.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
                  let entryDirs = try? fm.contentsOfDirectory(
                      at: pluginDir, includingPropertiesForKeys: [.isDirectoryKey],
                      options: [.skipsHiddenFiles]) else { continue }
            for entryDir in entryDirs {
                let entryID = entryDir.lastPathComponent
                guard PluginHistoryCore.validateID(entryID),
                      (try? entryDir.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
                    continue
                }
                if case .success(let snap) = loadSnapshot(pluginID: pluginID, entryID: entryID) {
                    metas.append(snap.meta)
                    owners[snap.meta.id] = pluginID
                }
            }
        }
        guard !metas.isEmpty else { return }
        let totalBytes = metas.reduce(0) { $0 + max(0, $1.resourcesBytes) }
        let toRemove = PluginHistoryCore.prune(metas, totalBytes: totalBytes)
        for entryID in toRemove {
            guard let pluginID = owners[entryID] else { continue }
            let dir = pluginDirectory(pluginID).appendingPathComponent(entryID, isDirectory: true)
            do {
                try fm.removeItem(at: dir)
            } catch {
                Log.userScripts.warning("plugin history prune failed: \(entryID, privacy: .public)")
            }
        }
    }

    // MARK: - Queries

    func entries(for pluginID: UUID) -> [Entry] {
        let fm = FileManager.default
        let dir = pluginDirectory(pluginID)
        guard let urls = try? fm.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]) else { return [] }
        var out: [Entry] = []
        for url in urls {
            let entryID = url.lastPathComponent
            guard PluginHistoryCore.validateID(entryID),
                  (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
                continue
            }
            switch loadSnapshot(pluginID: pluginID, entryID: entryID) {
            case .success(let snap):
                out.append(Entry(id: entryID, meta: snap.meta, valid: true, errorCode: nil))
            case .failure(let failure):
                if failure == .historyNotFound { continue }
                var partial: PluginHistoryCore.EntryMeta?
                if let data = try? Data(contentsOf: url.appendingPathComponent("meta.json")),
                   let decoded = try? Self.decoder().decode(
                       PluginHistoryCore.EntryMeta.self, from: data),
                   decoded.id == entryID, decoded.pluginID == pluginID {
                    partial = decoded
                }
                out.append(Entry(id: entryID, meta: partial, valid: false,
                                 errorCode: "invalid-history"))
            }
        }
        return out.sorted { a, b in
            let da = a.meta?.capturedAt ?? PluginHistoryCore.parseIDDate(a.id) ?? .distantPast
            let db = b.meta?.capturedAt ?? PluginHistoryCore.parseIDDate(b.id) ?? .distantPast
            if da != db { return da > db }
            return a.id > b.id
        }
    }

    func snapshot(pluginID: UUID, entryID: String)
        -> Result<(PluginHistoryCore.EntryMeta, Plugin, URL?), PluginHistoryCore.Failure> {
        switch loadSnapshot(pluginID: pluginID, entryID: entryID) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let snap):
            return .success((snap.meta, snap.plugin, snap.resourcesDir))
        }
    }

    func diff(pluginID: UUID, entryID: String, current: Plugin)
        -> Result<PluginHistoryCore.DiffSummary, PluginHistoryCore.Failure> {
        guard current.id == pluginID else { return .failure(.pluginNotFound) }
        guard PluginHistoryCore.validateID(entryID) else { return .failure(.invalidID) }
        let snap: LoadedSnapshot
        switch loadSnapshot(pluginID: pluginID, entryID: entryID) {
        case .failure(let failure): return .failure(failure)
        case .success(let loaded): snap = loaded
        }
        let currentScan: ResourceScan
        switch loadCurrentResources(for: current) {
        case .failure(let failure): return .failure(failure)
        case .success(let scanned): currentScan = scanned
        }
        let summary = PluginHistoryCore.diff(
            current: current, snapshot: snap.plugin,
            currentResources: currentScan.sizes, snapshotResources: snap.sizes)
        return .success(summary)
    }

    func resourceSummary(for plugin: Plugin) -> (resourceFileCount: Int, resourcesBytes: Int) {
        switch loadCurrentResources(for: plugin) {
        case .success(let scan):
            return (scan.files.count, scan.totalBytes)
        case .failure:
            return (0, 0)
        }
    }

    // MARK: - Restore

    func restore(pluginID: UUID, entryID: String, confirm: Bool, now: Date = Date())
        -> Result<RestoreReceipt, PluginHistoryCore.Failure> {
        guard PluginHistoryCore.validateID(entryID) else { return .failure(.invalidID) }
        guard confirm else { return .failure(.confirmRequired) }
        guard let store = AppState.live?.pluginStore,
              let current = store.plugins.first(where: { $0.id == pluginID }) else {
            return .failure(.pluginNotFound)
        }
        let snap: LoadedSnapshot
        switch loadSnapshot(pluginID: pluginID, entryID: entryID) {
        case .failure(let failure): return .failure(failure)
        case .success(let loaded): snap = loaded
        }

        // 先捕获当前状态（before-restore）；失败则零改动中止。
        let beforeResult = capture(plugin: current, reason: .beforeRestore, now: now)
        let beforeID: String?
        switch beforeResult {
        case .failure(let failure): return .failure(failure)
        case .success(let id): beforeID = id
        }

        let fm = FileManager.default
        let baseDir = PluginResources.baseDirectory
        let targetName = current.id.uuidString
        let targetURL = baseDir.appendingPathComponent(targetName, isDirectory: true)
        let tempURL = baseDir.appendingPathComponent(".restore-\(UUID().uuidString)",
                                                     isDirectory: true)
        let snapshotHasResources = !snap.files.isEmpty
        var tempCreated = false

        if snapshotHasResources {
            do {
                try fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
                try fm.createDirectory(at: tempURL, withIntermediateDirectories: true)
                tempCreated = true
                for file in snap.files {
                    let dest = tempURL.appendingPathComponent(file.relativePath)
                    try fm.createDirectory(at: dest.deletingLastPathComponent(),
                                           withIntermediateDirectories: true)
                    try file.data.write(to: dest, options: .atomic)
                    let readBack = try Data(contentsOf: dest)
                    guard readBack.count == file.size,
                          PluginHistoryCore.sha256Hex(readBack) == file.sha256 else {
                        throw TransactionError.verifyFailed
                    }
                }
            } catch {
                if tempCreated { try? fm.removeItem(at: tempURL) }
                return .failure(.restoreFailed)
            }
        }

        var originals: [URL] = []
        func addOriginal(_ url: URL) {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
                return
            }
            let path = url.standardizedFileURL.path
            guard !originals.contains(where: { $0.standardizedFileURL.path == path }) else {
                return
            }
            originals.append(url)
        }
        addOriginal(targetURL)
        if let raw = current.resourcesPath, !raw.isEmpty,
           PluginHistoryCore.isValidResourcePath(raw),
           let currentResourcesDir = PluginResources.directory(for: raw) {
            addOriginal(currentResourcesDir)
        }

        var backups: [(original: URL, backup: URL)] = []
        var newTargetPlaced = false
        do {
            if !originals.isEmpty || snapshotHasResources {
                try fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
            }
            for original in originals {
                let backup = baseDir.appendingPathComponent(
                    ".restore-old-\(UUID().uuidString)", isDirectory: true)
                try fm.moveItem(at: original, to: backup)
                backups.append((original, backup))
            }
            if snapshotHasResources {
                guard !fm.fileExists(atPath: targetURL.path) else {
                    throw TransactionError.verifyFailed
                }
                try fm.moveItem(at: tempURL, to: targetURL)
                tempCreated = false
                newTargetPlaced = true
            }
        } catch {
            func rollbackResources() {
                if newTargetPlaced { try? fm.removeItem(at: targetURL) }
                for pair in backups.reversed() {
                    if fm.fileExists(atPath: pair.backup.path),
                       !fm.fileExists(atPath: pair.original.path) {
                        try? fm.moveItem(at: pair.backup, to: pair.original)
                    }
                }
                if tempCreated { try? fm.removeItem(at: tempURL) }
            }
            rollbackResources()
            return .failure(.restoreFailed)
        }

        var restored = PluginHistoryCore.restoredPlugin(snapshot: snap.plugin, current: current)
        restored.resourcesPath = snapshotHasResources ? targetName : nil

        guard store.plugins.contains(where: { $0.id == pluginID }) else {
            if newTargetPlaced { try? fm.removeItem(at: targetURL) }
            for pair in backups.reversed() {
                if fm.fileExists(atPath: pair.backup.path),
                   !fm.fileExists(atPath: pair.original.path) {
                    try? fm.moveItem(at: pair.backup, to: pair.original)
                }
            }
            if tempCreated { try? fm.removeItem(at: tempURL) }
            return .failure(.pluginNotFound)
        }
        store.update(restored)
        guard let updated = store.plugins.first(where: { $0.id == pluginID }) else {
            if newTargetPlaced { try? fm.removeItem(at: targetURL) }
            for pair in backups.reversed() {
                if fm.fileExists(atPath: pair.backup.path),
                   !fm.fileExists(atPath: pair.original.path) {
                    try? fm.moveItem(at: pair.backup, to: pair.original)
                }
            }
            store.update(current)
            return .failure(.restoreFailed)
        }

        PluginI18N.invalidate(resourcesPath: current.resourcesPath)
        PluginI18N.invalidate(resourcesPath: restored.resourcesPath)
        PluginI18N.invalidate(resourcesPath: targetName)
        for pair in backups {
            do {
                try fm.removeItem(at: pair.backup)
            } catch {
                Log.userScripts.warning("plugin history backup cleanup failed")
            }
        }

        var historyEntryID: String?
        switch capture(plugin: updated, reason: .restore,
                       now: now.addingTimeInterval(0.001)) {
        case .success(let id):
            historyEntryID = id
        case .failure(let failure):
            Log.userScripts.warning(
                "plugin history restore capture skipped: \(failure.rawValue, privacy: .public)")
        }
        return .success(RestoreReceipt(
            pluginID: pluginID, entryID: entryID,
            restoredVersion: updated.version,
            resourceFileCount: snap.meta.resourceFileCount,
            resourcesBytes: snap.meta.resourcesBytes,
            restoredAt: now, beforeRestoreEntryID: beforeID,
            historyEntryID: historyEntryID))
    }

    // MARK: - Clear / remove

    func clear(pluginID: UUID) -> Result<Int, PluginHistoryCore.Failure> {
        let fm = FileManager.default
        let dir = pluginDirectory(pluginID)
        guard fm.fileExists(atPath: dir.path) else { return .success(0) }
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        let removed = names.filter { PluginHistoryCore.validateID($0) }.count
        do {
            try fm.removeItem(at: dir)
            return .success(removed)
        } catch {
            return .failure(.writeFailed)
        }
    }

    func removeAll(for pluginID: UUID) {
        let dir = pluginDirectory(pluginID)
        guard FileManager.default.fileExists(atPath: dir.path) else { return }
        do {
            try FileManager.default.removeItem(at: dir)
        } catch {
            Log.userScripts.warning("plugin history cleanup failed: \(pluginID.uuidString, privacy: .public)")
        }
    }
}
