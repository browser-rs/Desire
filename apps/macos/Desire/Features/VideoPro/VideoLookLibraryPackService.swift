import Foundation

/// 全局 Look 库导入/导出包服务（v0.9.51 V-23）：目录包读写、LUT 资产安装/
/// 回滚、一步 undo；零网络，不触碰工程 `.dtl`。
@MainActor
enum VideoLookLibraryPackService {
    struct ExportReceipt {
        var path: String
        var lookCount: Int
        var lutCount: Int
        var packHash: String
        var bytes: Int
    }

    struct ApplyReceipt {
        var added: Int
        var renamed: Int
        var replaced: Int
        var skipped: Int
        var identical: Int
        var invalid: Int
        var undoAvailable: Bool
    }

    struct UndoReceipt {
        var restored: Int
        var removedLutFiles: Int
    }

    private struct Pending {
        var preview: VideoLookLibraryPackCore.Preview
        var manifest: VideoLookLibraryPackCore.Manifest
        var manifestData: Data
        var looksData: Data
        var looks: [VideoLookLibraryPackCore.PackLook]
        var lutData: [String: Data]
        var packURL: URL
        var expiresAt: Date
    }

    private struct LastReceipt {
        var beforeLooks: [TimelineCore.ColorLook]
        var appliedFingerprint: String
        var addedLutPaths: [String]
    }

    private static var pending: Pending?
    private static var lastReceipt: LastReceipt?
    private static let planTTL: TimeInterval = 600

    static var undoAvailable: Bool { lastReceipt != nil }

    static func resetForTesting() {
        pending = nil
        lastReceipt = nil
    }

    private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
    }

    private static func appVersion() -> String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.9.51"
    }

    private static func lutDataMap(for looks: [TimelineCore.ColorLook]) -> Result<[String: Data], VideoLookLibraryPackCore.Failure> {
        var out: [String: Data] = [:]
        for look in looks {
            let raw = look.grade.lutPath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { continue }
            let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardizedFileURL
            guard !isSymlink(url) else { return .failure(.symlinkRejected) }
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else { return .failure(.lutMissing) }
            guard let data = try? Data(contentsOf: url), !data.isEmpty else { return .failure(.lutMissing) }
            guard data.count <= VideoLookLibraryPackCore.maxLutBytes else { return .failure(.lutTooLarge) }
            let sha = VideoLookLibraryPackCore.sha256Hex(data)
            out[raw] = data
            out[url.path] = data
            out[sha] = data
        }
        return .success(out)
    }

    private static func existingLooks() -> [VideoLookLibraryPackCore.ExistingLook] {
        VideoLookLibraryStore.shared.snapshotForPack.compactMap { look in
            var sha: String?
            let raw = look.grade.lutPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if !raw.isEmpty {
                let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardizedFileURL
                if let data = try? Data(contentsOf: url) { sha = VideoLookLibraryPackCore.sha256Hex(data) }
            }
            return .init(id: look.id, name: look.name, grade: look.grade, lutSHA256: sha)
        }
    }

    // MARK: - Export

    static func export(toParent parent: URL, overwrite: Bool = false,
                       now: Date = Date()) -> Result<ExportReceipt, VideoLookLibraryPackCore.Failure> {
        let store = VideoLookLibraryStore.shared
        let looks = store.snapshotForPack
        guard !looks.isEmpty else { return .failure(.emptyLibrary) }
        let lutMap: [String: Data]
        switch lutDataMap(for: looks) {
        case .success(let value): lutMap = value
        case .failure(let failure): return .failure(failure)
        }
        let built: (VideoLookLibraryPackCore.Manifest, [VideoLookLibraryPackCore.PackLook], [String: Data])
        switch VideoLookLibraryPackCore.makePack(looks: looks, appVersion: appVersion(),
                                                 lutData: lutMap, now: now) {
        case .success(let value): built = value
        case .failure(let failure): return .failure(failure)
        }
        let (manifest, packLooks, lutData) = built
        guard let manifestData = VideoLookLibraryPackCore.encode(manifest),
              manifestData.count <= VideoLookLibraryPackCore.maxManifestBytes else {
            return .failure(.packTooLarge)
        }
        guard let looksData = VideoLookLibraryPackCore.encode(packLooks),
              looksData.count <= VideoLookLibraryPackCore.maxLooksJSONBytes else {
            return .failure(.looksTooLarge)
        }
        let fm = FileManager.default
        let stamp = Self.timestamp(now)
        let target = parent.appendingPathComponent("DesireLookLibrary-\(stamp)", isDirectory: true)
        if fm.fileExists(atPath: target.path) {
            if !overwrite { return .failure(.fileExists) }
            if isSymlink(target) { return .failure(.symlinkRejected) }
            try? fm.removeItem(at: target)
        }
        let temp = parent.appendingPathComponent(".DesireLookLibrary-\(UUID().uuidString).tmp", isDirectory: true)
        do {
            try fm.createDirectory(at: temp.appendingPathComponent("luts", isDirectory: true),
                                   withIntermediateDirectories: true)
            try manifestData.write(to: temp.appendingPathComponent("manifest.json"), options: .atomic)
            try looksData.write(to: temp.appendingPathComponent("looks.json"), options: .atomic)
            for (sha, data) in lutData {
                try data.write(to: temp.appendingPathComponent("luts/\(sha).cube"), options: .atomic)
            }
            // Read back + verify hashes before publishing.
            guard (try? Data(contentsOf: temp.appendingPathComponent("manifest.json"))) == manifestData,
                  (try? Data(contentsOf: temp.appendingPathComponent("looks.json"))) == looksData else {
                try? fm.removeItem(at: temp)
                return .failure(.writeFailed)
            }
            for (sha, data) in lutData {
                guard let back = try? Data(contentsOf: temp.appendingPathComponent("luts/\(sha).cube")),
                      back == data else {
                    try? fm.removeItem(at: temp)
                    return .failure(.writeFailed)
                }
            }
            try fm.moveItem(at: temp, to: target)
            let totalBytes = manifestData.count + looksData.count + lutData.values.reduce(0) { $0 + $1.count }
            return .success(ExportReceipt(path: target.path, lookCount: packLooks.count,
                                          lutCount: lutData.count, packHash: manifest.packHash,
                                          bytes: totalBytes))
        } catch {
            try? fm.removeItem(at: temp)
            return .failure(.writeFailed)
        }
    }

    private static func timestamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }

    // MARK: - Preview

    static func preview(packURL: URL, now: Date = Date())
        -> Result<VideoLookLibraryPackCore.Preview, VideoLookLibraryPackCore.Failure> {
        let fm = FileManager.default
        guard fm.fileExists(atPath: packURL.path), !isSymlink(packURL) else {
            return .failure(.pathInvalid)
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: packURL.path, isDirectory: &isDir), isDir.boolValue else {
            return .failure(.pathInvalid)
        }
        let manifestURL = packURL.appendingPathComponent("manifest.json")
        let looksURL = packURL.appendingPathComponent("looks.json")
        guard !isSymlink(manifestURL), !isSymlink(looksURL),
              let manifestData = try? Data(contentsOf: manifestURL),
              let looksData = try? Data(contentsOf: looksURL) else {
            return .failure(.readFailed)
        }
        guard manifestData.count <= VideoLookLibraryPackCore.maxManifestBytes else {
            return .failure(.packTooLarge)
        }
        guard looksData.count <= VideoLookLibraryPackCore.maxLooksJSONBytes else {
            return .failure(.looksTooLarge)
        }
        guard let manifest = VideoLookLibraryPackCore.decode(VideoLookLibraryPackCore.Manifest.self, from: manifestData),
              let looks = VideoLookLibraryPackCore.decode([VideoLookLibraryPackCore.PackLook].self, from: looksData) else {
            return .failure(.invalidManifest)
        }
        let lutsDir = packURL.appendingPathComponent("luts", isDirectory: true)
        if fm.fileExists(atPath: lutsDir.path) && isSymlink(lutsDir) {
            return .failure(.symlinkRejected)
        }
        var lutData: [String: Data] = [:]
        for ref in manifest.luts {
            if let failure = VideoLookLibraryPackCore.validateLutFileName(ref.fileName, sha256: ref.sha256) {
                return .failure(failure)
            }
            let fileURL = lutsDir.appendingPathComponent(ref.fileName)
            guard !isSymlink(fileURL) else { return .failure(.symlinkRejected) }
            guard fm.fileExists(atPath: fileURL.path) else { continue } // row marked invalid by Core
            guard let data = try? Data(contentsOf: fileURL) else { return .failure(.readFailed) }
            guard data.count <= VideoLookLibraryPackCore.maxLutBytes else { return .failure(.lutTooLarge) }
            lutData[ref.sha256] = data
        }
        let existing = existingLooks()
        let previewResult: VideoLookLibraryPackCore.Preview
        switch VideoLookLibraryPackCore.makePreview(manifest: manifest, looksData: looksData,
                                                    lutData: lutData, existing: existing, now: now) {
        case .success(let value): previewResult = value
        case .failure(let failure): return .failure(failure)
        }
        pending = Pending(preview: previewResult, manifest: manifest, manifestData: manifestData,
                          looksData: looksData, looks: looks, lutData: lutData,
                          packURL: packURL, expiresAt: now.addingTimeInterval(planTTL))
        return .success(previewResult)
    }

    // MARK: - Apply

    static func apply(planID: UUID, confirm: Bool, confirmReplace: Bool = false,
                      resolutions: [Int: String] = [:],
                      expectedPackHash: String? = nil, now: Date = Date())
        -> Result<ApplyReceipt, VideoLookLibraryPackCore.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        guard let pending, pending.preview.planID == planID else { return .failure(.planNotFound) }
        guard now <= pending.expiresAt else {
            Self.pending = nil
            return .failure(.stalePlan)
        }
        guard expectedPackHash == nil || expectedPackHash == pending.manifest.packHash else {
            return .failure(.stalePlan)
        }
        // Re-verify pack files haven't changed since preview.
        guard let manifestNow = try? Data(contentsOf: pending.packURL.appendingPathComponent("manifest.json")),
              manifestNow == pending.manifestData,
              let looksNow = try? Data(contentsOf: pending.packURL.appendingPathComponent("looks.json")),
              looksNow == pending.looksData else {
            Self.pending = nil
            return .failure(.stalePlan)
        }
        let existing = existingLooks()
        guard VideoLookLibraryPackCore.fingerprint(existing) == pending.preview.libraryFingerprint else {
            Self.pending = nil
            return .failure(.stalePlan)
        }
        if resolutions.values.contains("replace"), !confirmReplace {
            return .failure(.replaceConfirmRequired)
        }
        let plan: VideoLookLibraryPackCore.ApplyPlan
        switch VideoLookLibraryPackCore.makeApplyPlan(preview: pending.preview, looks: pending.looks,
                                                      existing: existing, decisions: resolutions, now: now) {
        case .success(let value): plan = value
        case .failure(let failure): return .failure(failure)
        }
        let store = VideoLookLibraryStore.shared
        let fm = FileManager.default
        let beforeLooks = store.snapshotForPack
        let managedDir = store.lutDirectory
        var addedLutURLs: [URL] = []
        // 1) Install LUT assets (temp -> verify -> atomic move), tracking newly created files.
        do {
            try fm.createDirectory(at: managedDir, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            for sha in plan.lutSHAsToInstall {
                guard let data = pending.lutData[sha] else { return .failure(.lutMissing) }
                let target = managedDir.appendingPathComponent("\(sha).cube")
                if isSymlink(target) { return .failure(.symlinkRejected) }
                if fm.fileExists(atPath: target.path) {
                    guard let existingData = try? Data(contentsOf: target),
                          VideoLookLibraryPackCore.sha256Hex(existingData) == sha else {
                        return .failure(.lutInvalid)
                    }
                    continue
                }
                let temp = managedDir.appendingPathComponent(".lut-\(sha)-\(UUID().uuidString).tmp")
                try data.write(to: temp, options: .atomic)
                guard let back = try? Data(contentsOf: temp),
                      VideoLookLibraryPackCore.sha256Hex(back) == sha else {
                    try? fm.removeItem(at: temp)
                    return .failure(.writeFailed)
                }
                try fm.moveItem(at: temp, to: target)
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
                addedLutURLs.append(target)
            }
        } catch {
            for url in addedLutURLs { try? fm.removeItem(at: url) }
            return .failure(.writeFailed)
        }
        // 2) Build next looks.
        var nextLooks = beforeLooks
        var addedLookIDs: [UUID] = []
        for item in plan.items {
            var grade = item.look.grade
            if let sha = item.look.lutSHA256 {
                grade.lutPath = managedDir.appendingPathComponent("\(sha).cube").path
            }
            switch item.action {
            case "add", "rename":
                let look = TimelineCore.ColorLook(id: UUID(), name: item.finalName, grade: grade,
                                                  createdAt: now, updatedAt: now)
                nextLooks.append(look)
                addedLookIDs.append(look.id)
            case "replace":
                guard let existingID = item.existingID,
                      let idx = nextLooks.firstIndex(where: { $0.id == existingID }) else {
                    for url in addedLutURLs { try? fm.removeItem(at: url) }
                    return .failure(.stalePlan)
                }
                nextLooks[idx].name = item.finalName
                nextLooks[idx].grade = grade
                nextLooks[idx].updatedAt = now
            default:
                break
            }
        }
        let afterFingerprint = VideoLookLibraryPackCore.fingerprint(existingLooksFrom(nextLooks))
        switch store.replaceAllForPackApply(nextLooks) {
        case .failure:
            for url in addedLutURLs { try? fm.removeItem(at: url) }
            _ = store.replaceAllForPackApply(beforeLooks)
            return .failure(.writeFailed)
        case .success:
            break
        }
        lastReceipt = LastReceipt(beforeLooks: beforeLooks,
                                  appliedFingerprint: afterFingerprint,
                                  addedLutPaths: addedLutURLs.map(\.path))
        Self.pending = nil
        _ = addedLookIDs
        return .success(ApplyReceipt(added: plan.added, renamed: plan.renamed,
                                     replaced: plan.replaced, skipped: plan.skipped,
                                     identical: plan.identical, invalid: plan.invalid,
                                     undoAvailable: lastReceipt != nil))
    }

    private static func existingLooksFrom(_ looks: [TimelineCore.ColorLook]) -> [VideoLookLibraryPackCore.ExistingLook] {
        looks.map { look in
            var sha: String?
            let raw = look.grade.lutPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if !raw.isEmpty {
                let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardizedFileURL
                if let data = try? Data(contentsOf: url) { sha = VideoLookLibraryPackCore.sha256Hex(data) }
            }
            return .init(id: look.id, name: look.name, grade: look.grade, lutSHA256: sha)
        }
    }

    // MARK: - Undo

    static func undo() -> Result<UndoReceipt, VideoLookLibraryPackCore.Failure> {
        guard let receipt = lastReceipt else { return .failure(.undoUnavailable) }
        let current = existingLooks()
        guard VideoLookLibraryPackCore.fingerprint(current) == receipt.appliedFingerprint else {
            return .failure(.undoStale)
        }
        let store = VideoLookLibraryStore.shared
        switch store.replaceAllForPackApply(receipt.beforeLooks) {
        case .failure:
            return .failure(.writeFailed)
        case .success:
            break
        }
        let referenced = Set(receipt.beforeLooks.map { $0.grade.lutPath }.filter { !$0.isEmpty })
        let fm = FileManager.default
        var removed = 0
        for path in receipt.addedLutPaths where !referenced.contains(path) {
            if (try? fm.removeItem(atPath: path)) != nil { removed += 1 }
        }
        lastReceipt = nil
        return .success(UndoReceipt(restored: receipt.beforeLooks.count, removedLutFiles: removed))
    }
}
