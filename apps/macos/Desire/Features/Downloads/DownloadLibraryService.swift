import Foundation

nonisolated private struct DownloadLibraryScanOutput: Sendable {
    var candidatesByName: [String: [DownloadLibraryCore.Candidate]]
    var scannedFiles: Int
    var truncated: Bool
}

/// 下载库批量重链与缺失记录清理服务（v0.9.40 B-11）。
///
/// 扫描/哈希只读；应用前全量校验、一次更新历史；绝不修改或删除磁盘文件。
@MainActor
enum DownloadLibraryService {
    struct LibraryError: Error, Equatable {
        var code: String
        var message: String
    }

    struct PreviewItem: Identifiable {
        var id: UUID
        var filename: String
        var oldPath: String?
        var state: DownloadLibraryCore.MatchState
        var reason: String?
        var candidate: DownloadLibraryCore.Candidate?
        var candidates: [DownloadLibraryCore.Candidate]
    }

    struct PreviewOutcome {
        var folder: String
        var generatedAt: Date
        var items: [PreviewItem]
        var summary: DownloadLibraryCore.Summary
    }

    struct AppliedItem: Equatable {
        var id: UUID
        var path: String
        var filename: String
        var state: String
    }

    struct ApplyOutcome {
        var applied: [AppliedItem]
    }

    struct ClearOutcome {
        var removed: [UUID]
        var remaining: Int
    }

    private struct ValidatedMapping {
        var id: UUID
        var path: String
        var filename: String
        var state: String
    }

    // MARK: - Messages / payloads

    static func message(for code: String) -> String {
        switch code {
        case "folder-not-found": return String(localized: "Folder not found.")
        case "not-directory": return String(localized: "The selected path is not a folder.")
        case "not-missing": return String(localized: "One of the selected records is not missing.")
        case "store-unavailable": return String(localized: "The download store is not ready.")
        default: return DownloadRelinkService.Outcome.message(code)
        }
    }

    static func failure(_ code: String) -> LibraryError {
        LibraryError(code: code, message: message(for: code))
    }

    static func failurePayload(_ code: String) -> [String: Any] {
        let message = message(for: code)
        return ["ok": false, "code": code, "error": "Error: \(code)", "message": message]
    }

    private static func errorPayload(_ error: LibraryError) -> [String: Any] {
        ["ok": false, "code": error.code, "error": "Error: \(error.code)",
         "message": error.message]
    }

    private static func candidateJSON(_ candidate: DownloadLibraryCore.Candidate) -> [String: Any] {
        var out: [String: Any] = ["path": candidate.path, "name": candidate.name]
        if let bytes = candidate.bytes { out["bytes"] = bytes }
        return out
    }

    private static func summaryJSON(_ summary: DownloadLibraryCore.Summary) -> [String: Any] {
        [
            "matched": summary.matched, "ambiguous": summary.ambiguous,
            "missing": summary.missing, "invalid": summary.invalid,
            "scannedFiles": summary.scannedFiles,
            "truncatedScan": summary.truncatedScan,
            "targetTruncated": summary.targetTruncated,
        ]
    }

    // MARK: - Preview

    static func preview(folder raw: String, store: DownloadStore) async -> Result<PreviewOutcome, LibraryError> {
        guard let folderPath = DownloadLibraryCore.normalizePath(raw) else {
            return .failure(failure("invalid-input"))
        }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: folderPath, isDirectory: &isDirectory) else {
            return .failure(failure("folder-not-found"))
        }
        guard isDirectory.boolValue else {
            return .failure(failure("not-directory"))
        }

        var targets: [DownloadLibraryCore.Target] = []
        var oldPaths: [UUID: String] = [:]
        var targetTruncated = false
        for item in store.downloads where item.state == .completed && !item.isPrivate {
            let exists = item.fileURL.map { fm.fileExists(atPath: $0.path) } ?? false
            guard !exists else { continue }
            if targets.count >= DownloadLibraryCore.maxTargets {
                targetTruncated = true
                break
            }
            targets.append(DownloadLibraryCore.Target(
                id: item.id, filename: item.filename,
                downloadedBytes: item.downloadedBytes, totalBytes: item.totalBytes,
                sha256: item.sha256))
            oldPaths[item.id] = item.fileURL?.path
        }
        let generatedAt = Date()
        if targets.isEmpty {
            return .success(PreviewOutcome(
                folder: folderPath, generatedAt: generatedAt, items: [],
                summary: DownloadLibraryCore.Summary(targetTruncated: targetTruncated)))
        }

        let wanted = Set(targets.map { $0.filename.lowercased() })
        let scan = await Task.detached(priority: .utility) {
            scanFolder(folderPath: folderPath, wantedNames: wanted)
        }.value

        var pathInUse = Set<String>()
        for item in store.downloads where item.state == .completed && !item.isPrivate {
            if let path = item.fileURL?.path,
               let normalized = DownloadLibraryCore.normalizePath(path) {
                pathInUse.insert(normalized)
            }
        }

        var items: [PreviewItem] = []
        var summary = DownloadLibraryCore.Summary(
            scannedFiles: scan.scannedFiles, truncatedScan: scan.truncated,
            targetTruncated: targetTruncated)
        for target in targets {
            let candidates = scan.candidatesByName[target.filename.lowercased()] ?? []
            var result = DownloadLibraryCore.match(
                target: target, candidates: candidates, pathInUse: pathInUse)
            if result.state == .matched, let candidate = result.candidate {
                let checked = await validateMatched(target: target, candidate: candidate)
                if checked.0 == .matched {
                    result.reason = checked.1
                } else {
                    result = DownloadLibraryCore.MatchResult(
                        state: checked.0, reason: checked.1)
                }
            }
            switch result.state {
            case .matched: summary.matched += 1
            case .ambiguous: summary.ambiguous += 1
            case .missing: summary.missing += 1
            case .invalid: summary.invalid += 1
            }
            items.append(PreviewItem(
                id: target.id, filename: target.filename, oldPath: oldPaths[target.id],
                state: result.state, reason: result.reason,
                candidate: result.candidate, candidates: result.candidates))
        }
        let outcome = PreviewOutcome(
            folder: folderPath, generatedAt: generatedAt, items: items, summary: summary)
        return .success(outcome)
    }

    nonisolated private static func scanFolder(folderPath: String,
                                               wantedNames: Set<String>) -> DownloadLibraryScanOutput {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: folderPath).standardizedFileURL
        let rootComponents = root.pathComponents.count
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey,
                                         .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            return DownloadLibraryScanOutput(candidatesByName: [:], scannedFiles: 0, truncated: false)
        }
        var byName: [String: [DownloadLibraryCore.Candidate]] = [:]
        var scanned = 0
        var truncated = false
        while let url = enumerator.nextObject() as? URL {
            if Task.isCancelled { break }
            let depth = url.standardizedFileURL.pathComponents.count - rootComponents
            let values = try? url.resourceValues(forKeys: [
                .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
            ])
            let isLink = values?.isSymbolicLink == true
            let isDirectory = values?.isDirectory == true
            if isDirectory {
                if isLink || depth >= DownloadLibraryCore.maxScanDepth {
                    enumerator.skipDescendants()
                }
                continue
            }
            if isLink { continue }
            guard values?.isRegularFile == true, depth <= DownloadLibraryCore.maxScanDepth else {
                continue
            }
            scanned += 1
            if scanned > DownloadLibraryCore.maxScanFiles {
                scanned = DownloadLibraryCore.maxScanFiles
                truncated = true
                break
            }
            let name = url.lastPathComponent
            let lowered = name.lowercased()
            guard wantedNames.contains(lowered) else { continue }
            let readable = fm.isReadableFile(atPath: url.path)
            let bytes = values?.fileSize.map { Int64($0) }
            let candidate = DownloadLibraryCore.Candidate(
                path: url.standardizedFileURL.path, name: name, bytes: bytes,
                regular: true, readable: readable, symlink: false)
            byName[lowered, default: []].append(candidate)
        }
        return DownloadLibraryScanOutput(
            candidatesByName: byName, scannedFiles: scanned, truncated: truncated)
    }

    private static func fileSize(path: String) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let number = attrs[.size] as? NSNumber else { return nil }
        return number.int64Value
    }

    private static func targetInfo(path: String) -> DownloadRelinkCore.Target {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        let exists = fm.fileExists(atPath: path, isDirectory: &isDir)
        guard exists else { return .init() }
        let attrs = try? fm.attributesOfItem(atPath: path)
        let type = attrs?[.type] as? FileAttributeType
        let symlink = type == .typeSymbolicLink
        let regular = type == .typeRegular || (type == nil && !isDir.boolValue)
        let readable = !isDir.boolValue && !symlink && regular
            && (try? FileHandle(forReadingFrom: URL(fileURLWithPath: path))) != nil
        return .init(exists: true, isDirectory: isDir.boolValue,
                     isSymlink: symlink, isReadable: readable)
    }

    private static func validateMatched(target: DownloadLibraryCore.Target,
                                        candidate: DownloadLibraryCore.Candidate) async
        -> (DownloadLibraryCore.MatchState, String?) {
        let baseline = DownloadRelinkCore.baseline(
            downloadedBytes: target.downloadedBytes, totalBytes: target.totalBytes,
            sha256: target.sha256)
        let hasDigest = DownloadVerificationCore.normalizedDigest(target.sha256) != nil
        var observation: DownloadRelinkCore.Observation?
        if hasDigest {
            switch await DownloadVerificationService.probe(path: candidate.path) {
            case .missing:
                observation = nil
            case .unreadable:
                observation = .unreadable
            case .present(let bytes, let sha256):
                observation = .present(bytes: bytes, sha256: sha256)
            }
        } else if let bytes = candidate.bytes ?? fileSize(path: candidate.path) {
            observation = .present(bytes: bytes, sha256: nil)
        }
        let info = targetInfo(path: candidate.path)
        switch DownloadRelinkCore.plan(
            path: candidate.path, baseline: baseline, observation: observation,
            oldFilePresent: false, replace: false, pathInUse: false, target: info) {
        case .failure(let error):
            return (.invalid, error.rawValue)
        case .success(let plan):
            return (.matched, plan.state.rawValue)
        }
    }

    static func previewPayload(folder raw: String, store: DownloadStore) async -> [String: Any] {
        switch await preview(folder: raw, store: store) {
        case .failure(let error):
            return errorPayload(error)
        case .success(let outcome):
            let items: [[String: Any]] = outcome.items.map { item in
                var row: [String: Any] = [
                    "id": item.id.uuidString,
                    "filename": item.filename,
                    "state": item.state.rawValue,
                    "candidates": item.candidates.map(candidateJSON),
                ]
                if let oldPath = item.oldPath { row["oldPath"] = oldPath }
                if let reason = item.reason { row["reason"] = reason }
                if let candidate = item.candidate {
                    row["candidate"] = candidateJSON(candidate)
                }
                return row
            }
            return [
                "ok": true,
                "folder": outcome.folder,
                "generatedAt": outcome.generatedAt.timeIntervalSince1970,
                "items": items,
                "summary": summaryJSON(outcome.summary),
            ]
        }
    }

    // MARK: - Apply

    static func apply(mappings: [(id: UUID, path: String)], store: DownloadStore) async
        -> Result<ApplyOutcome, LibraryError> {
        guard !mappings.isEmpty, mappings.count <= DownloadLibraryCore.maxTargets else {
            return .failure(failure("invalid-input"))
        }
        var seenIDs = Set<UUID>()
        var seenPaths = Set<String>()
        var normalized: [(id: UUID, path: String)] = []
        for mapping in mappings {
            guard seenIDs.insert(mapping.id).inserted,
                  let path = DownloadLibraryCore.normalizePath(mapping.path),
                  seenPaths.insert(path).inserted else {
                return .failure(failure("invalid-input"))
            }
            normalized.append((mapping.id, path))
        }
        let fm = FileManager.default
        var validated: [ValidatedMapping] = []
        for mapping in normalized {
            guard let item = store.downloads.first(where: { $0.id == mapping.id }) else {
                return .failure(failure("download-not-found"))
            }
            guard item.state == .completed, !item.isPrivate else {
                return .failure(failure("not-completed"))
            }
            if let oldURL = item.fileURL, fm.fileExists(atPath: oldURL.path) {
                return .failure(failure("file-still-present"))
            }
            let pathInUse = store.downloads.contains { other in
                guard other.id != item.id, other.state == .completed, !other.isPrivate,
                      let otherPath = other.fileURL?.path,
                      let otherNormalized = DownloadLibraryCore.normalizePath(otherPath) else {
                    return false
                }
                return otherNormalized == mapping.path
            }
            if pathInUse { return .failure(failure("path-in-use")) }

            let baseline = DownloadRelinkCore.baseline(
                downloadedBytes: item.downloadedBytes, totalBytes: item.totalBytes,
                sha256: item.sha256)
            let hasDigest = DownloadVerificationCore.normalizedDigest(item.sha256) != nil
            var observation: DownloadRelinkCore.Observation?
            if hasDigest {
                switch await DownloadVerificationService.probe(path: mapping.path) {
                case .missing:
                    observation = nil
                case .unreadable:
                    observation = .unreadable
                case .present(let bytes, let sha256):
                    observation = .present(bytes: bytes, sha256: sha256)
                }
            } else if let bytes = fileSize(path: mapping.path) {
                observation = .present(bytes: bytes, sha256: nil)
            }
            let info = targetInfo(path: mapping.path)
            switch DownloadRelinkCore.plan(
                path: mapping.path, baseline: baseline, observation: observation,
                oldFilePresent: false, replace: false, pathInUse: false, target: info) {
            case .failure(let error):
                return .failure(failure(error.rawValue))
            case .success(let plan):
                validated.append(ValidatedMapping(
                    id: mapping.id, path: plan.normalizedPath,
                    filename: plan.filename, state: plan.state.rawValue))
            }
        }
        let pairs = validated.map { item -> (id: UUID, url: URL) in
            (item.id, URL(fileURLWithPath: item.path))
        }
        let appliedCount = store.applyRelinkBatch(pairs)
        guard appliedCount == validated.count else {
            return .failure(failure("write-failed"))
        }
        let applied = validated.map {
            AppliedItem(id: $0.id, path: $0.path, filename: $0.filename, state: $0.state)
        }
        return .success(ApplyOutcome(applied: applied))
    }

    static func applyPayload(mappings: [(id: UUID, path: String)],
                             store: DownloadStore) async -> [String: Any] {
        switch await apply(mappings: mappings, store: store) {
        case .failure(let error):
            return errorPayload(error)
        case .success(let outcome):
            let rows: [[String: Any]] = outcome.applied.map { item in
                [
                    "id": item.id.uuidString, "path": item.path,
                    "filename": item.filename, "state": item.state,
                ]
            }
            return ["ok": true, "applied": rows, "count": rows.count]
        }
    }

    // MARK: - Clear missing records

    static func clearMissing(ids: [UUID]?, confirm: Bool,
                             store: DownloadStore) -> Result<ClearOutcome, LibraryError> {
        guard confirm else { return .failure(failure("confirm-required")) }
        let targetIDs: [UUID]
        if let ids {
            guard !ids.isEmpty else { return .failure(failure("invalid-input")) }
            var seen = Set<UUID>()
            var unique: [UUID] = []
            for id in ids where seen.insert(id).inserted {
                guard let item = store.downloads.first(where: { $0.id == id }) else {
                    return .failure(failure("download-not-found"))
                }
                guard item.state == .completed, !item.isPrivate else {
                    return .failure(failure("not-completed"))
                }
                guard !store.fileExists(item) else {
                    return .failure(failure("not-missing"))
                }
                unique.append(id)
            }
            targetIDs = unique
        } else {
            targetIDs = store.downloads.filter {
                $0.state == .completed && !$0.isPrivate && !store.fileExists($0)
            }.map(\.id)
        }
        guard !targetIDs.isEmpty else {
            return .success(ClearOutcome(removed: [], remaining: store.downloads.count))
        }
        let removedCount = store.removeMissingDownloads(ids: Set(targetIDs))
        guard removedCount == targetIDs.count else {
            return .failure(failure("write-failed"))
        }
        let remainingIDs = Set(store.downloads.map(\.id))
        let removed = targetIDs.filter { !remainingIDs.contains($0) }
        return .success(ClearOutcome(removed: removed, remaining: store.downloads.count))
    }

    static func clearPayload(ids: [UUID]?, confirm: Bool,
                             store: DownloadStore) -> [String: Any] {
        switch clearMissing(ids: ids, confirm: confirm, store: store) {
        case .failure(let error):
            return errorPayload(error)
        case .success(let outcome):
            return [
                "ok": true,
                "removed": outcome.removed.map(\.uuidString),
                "count": outcome.removed.count,
                "remaining": outcome.remaining,
            ]
        }
    }
}
