import Foundation

/// 工程 LUT 体检、缺失 LUT 重链与失效引用清除服务（v0.9.40 V-12）。
@MainActor
enum VideoLUTHealthService {
    struct ServiceError: Error, Equatable {
        var code: String
        var message: String
    }

    nonisolated struct RefStatus: Sendable {
        var status: String
        var errorCode: String?
        var title: String?
        var dimension: Int?
    }

    struct HealthOutcome {
        var entries: [VideoLUTHealthCore.HealthEntry]
        var summary: VideoLUTHealthCore.Summary
    }

    struct PreviewOutcome {
        var folder: String
        var items: [VideoLUTHealthCore.RelinkItem]
        var healthSummary: VideoLUTHealthCore.Summary
        var scannedFiles: Int
        var truncatedScan: Bool
    }

    nonisolated private struct CandidateScan: Sendable {
        var byName: [String: [VideoLUTHealthCore.Candidate]]
        var scannedFiles: Int
        var truncated: Bool
    }

    nonisolated private struct CandidateValidation: Sendable {
        var errorCode: String?
        var title: String?
        var dimension: Int?
    }

    // MARK: - Messages

    static func message(for code: String) -> String {
        switch code {
        case "invalid-input": return String(localized: "The LUT request is invalid.")
        case "folder-not-found": return String(localized: "Folder not found.")
        case "not-directory": return String(localized: "The selected path is not a folder.")
        case "mapping-conflict": return String(localized: "Each source LUT can appear only once.")
        case "lut-not-found": return String(localized: "The LUT reference is no longer used by this project.")
        case "lut-ok": return String(localized: "This LUT is healthy and does not need repair.")
        case "candidate-missing": return String(localized: "The selected LUT file does not exist.")
        case "candidate-invalid": return String(localized: "The selected LUT file is not a valid .cube file.")
        case "apply-failed": return String(localized: "Could not relink the selected LUT references.")
        case "confirm-required": return String(localized: "Confirmation is required to clear missing LUT references.")
        case "no-session": return String(localized: "No VideoPro editor is active.")
        default: return code
        }
    }

    static func failurePayload(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)",
         "message": message(for: code)]
    }

    // MARK: - Analysis

    nonisolated private static func isSymlink(_ path: String) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil {
            return true
        }
        return (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isSymbolicLinkKey]))?
            .isSymbolicLink == true
    }

    nonisolated private static func analyzeReferences(
        _ refs: [VideoLUTHealthCore.Reference]) -> [String: RefStatus] {
        var out: [String: RefStatus] = [:]
        let fm = FileManager.default
        for ref in refs {
            let path = ref.pathKey
            var isDir: ObjCBool = false
            let exists = fm.fileExists(atPath: path, isDirectory: &isDir)
            if !exists {
                out[ref.pathKey] = RefStatus(status: "missing", errorCode: "missing-file")
                continue
            }
            if isDir.boolValue || isSymlink(path) || !fm.isReadableFile(atPath: path) {
                out[ref.pathKey] = RefStatus(status: "unreadable", errorCode: "unreadable")
                continue
            }
            do {
                let lut = try ColorGrading.loadLUT(path: path)
                out[ref.pathKey] = RefStatus(
                    status: "ok", errorCode: nil, title: lut.title,
                    dimension: lut.dimension)
            } catch {
                out[ref.pathKey] = RefStatus(status: "invalid", errorCode: "invalid-cube")
            }
        }
        return out
    }

    private static func currentRefs(store: VideoEditorStore)
        -> (refs: [VideoLUTHealthCore.Reference], truncated: Bool) {
        var inputs: [(id: UUID, lutPath: String)] = []
        for track in store.project.tracks {
            for clip in track.clips {
                if let grade = clip.colorGrade,
                   !grade.lutPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    inputs.append((clip.id, grade.lutPath))
                }
            }
        }
        return VideoLUTHealthCore.buildReferences(from: inputs)
    }

    static func health(store: VideoEditorStore) async -> HealthOutcome {
        let built = currentRefs(store: store)
        let refs = built.refs
        if refs.isEmpty {
            return HealthOutcome(entries: [], summary: VideoLUTHealthCore.Summary())
        }
        let statuses = await Task.detached(priority: .utility) {
            analyzeReferences(refs)
        }.value
        var entries: [VideoLUTHealthCore.HealthEntry] = []
        for ref in refs {
            let info = statuses[ref.pathKey]
                ?? RefStatus(status: "missing", errorCode: "missing-file")
            let status = VideoLUTHealthCore.Status(rawValue: info.status) ?? .missing
            entries.append(VideoLUTHealthCore.HealthEntry(
                pathKey: ref.pathKey, rawPath: ref.rawPath, clipIDs: ref.clipIDs,
                status: status, errorCode: info.errorCode,
                title: info.title, dimension: info.dimension))
        }
        let summary = VideoLUTHealthCore.summary(for: entries, truncated: built.truncated)
        return HealthOutcome(entries: entries, summary: summary)
    }

    private static func summaryJSON(_ summary: VideoLUTHealthCore.Summary) -> [String: Any] {
        [
            "total": summary.total, "ok": summary.ok, "missing": summary.missing,
            "invalid": summary.invalid, "unreadable": summary.unreadable,
            "affectedClips": summary.affectedClips, "truncated": summary.truncated,
        ]
    }

    private static func entryJSON(_ entry: VideoLUTHealthCore.HealthEntry) -> [String: Any] {
        var out: [String: Any] = [
            "path": entry.rawPath,
            "pathKey": entry.pathKey,
            "clipIDs": entry.clipIDs.map(\.uuidString),
            "clipCount": entry.clipIDs.count,
            "status": entry.status.rawValue,
        ]
        if let code = entry.errorCode { out["errorCode"] = code }
        if let title = entry.title { out["title"] = title }
        if let dimension = entry.dimension { out["dimension"] = dimension }
        return out
    }

    static func healthPayload(store: VideoEditorStore) async -> [String: Any] {
        let outcome = await health(store: store)
        return [
            "ok": true,
            "summary": summaryJSON(outcome.summary),
            "entries": outcome.entries.map(entryJSON),
        ]
    }

    // MARK: - Candidate scanning

    nonisolated private static func scanCandidates(
        folderPath: String, wantedNames: Set<String>) -> CandidateScan {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: folderPath).standardizedFileURL
        let rootComponents = root.pathComponents.count
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey,
                                         .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            return CandidateScan(byName: [:], scannedFiles: 0, truncated: false)
        }
        var byName: [String: [VideoLUTHealthCore.Candidate]] = [:]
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
                if isLink || depth >= VideoLUTHealthCore.maxScanDepth {
                    enumerator.skipDescendants()
                }
                continue
            }
            if isLink { continue }
            guard values?.isRegularFile == true,
                  depth <= VideoLUTHealthCore.maxScanDepth else { continue }
            scanned += 1
            if scanned > VideoLUTHealthCore.maxScanFiles {
                scanned = VideoLUTHealthCore.maxScanFiles
                truncated = true
                break
            }
            let name = url.lastPathComponent
            let lower = name.lowercased()
            guard lower.hasSuffix(".cube") else { continue }
            guard wantedNames.contains(lower)
                    || wantedNames.contains(VideoLUTHealthCore.logicalName(for: name).lowercased())
            else { continue }
            let path = url.standardizedFileURL.path
            if !fm.isReadableFile(atPath: path) {
                let candidate = VideoLUTHealthCore.Candidate(
                    path: path, name: name, error: "unreadable")
                byName[lower, default: []].append(candidate)
                continue
            }
            do {
                let lut = try ColorGrading.loadLUT(path: path)
                let candidate = VideoLUTHealthCore.Candidate(
                    path: path, name: name, title: lut.title,
                    dimension: lut.dimension, error: nil)
                byName[lower, default: []].append(candidate)
            } catch {
                let candidate = VideoLUTHealthCore.Candidate(
                    path: path, name: name, error: "invalid-cube")
                byName[lower, default: []].append(candidate)
            }
        }
        return CandidateScan(byName: byName, scannedFiles: scanned, truncated: truncated)
    }

    // MARK: - Preview

    static func preview(folder raw: String, store: VideoEditorStore) async
        -> Result<PreviewOutcome, ServiceError> {
        guard let folderPath = VideoLUTHealthCore.normalizePath(raw) else {
            return .failure(ServiceError(code: "invalid-input", message: message(for: "invalid-input")))
        }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: folderPath, isDirectory: &isDirectory) else {
            return .failure(ServiceError(code: "folder-not-found", message: message(for: "folder-not-found")))
        }
        guard isDirectory.boolValue else {
            return .failure(ServiceError(code: "not-directory", message: message(for: "not-directory")))
        }
        let outcome = await health(store: store)
        let unhealthy = outcome.entries.filter { $0.status != .ok }
        if unhealthy.isEmpty {
            return .success(PreviewOutcome(
                folder: folderPath, items: [], healthSummary: outcome.summary,
                scannedFiles: 0, truncatedScan: false))
        }
        var wanted: Set<String> = []
        for entry in unhealthy {
            let base = (entry.rawPath as NSString).lastPathComponent
            wanted.insert(base.lowercased())
            wanted.insert(VideoLUTHealthCore.logicalName(for: base).lowercased())
        }
        let scan = await Task.detached(priority: .utility) {
            scanCandidates(folderPath: folderPath, wantedNames: wanted)
        }.value
        var items: [VideoLUTHealthCore.RelinkItem] = []
        for entry in unhealthy {
            let base = (entry.rawPath as NSString).lastPathComponent
            let full = base.lowercased()
            let logical = VideoLUTHealthCore.logicalName(for: base).lowercased()
            var candidatesByPath: [String: VideoLUTHealthCore.Candidate] = [:]
            for candidate in scan.byName[full] ?? [] {
                candidatesByPath[candidate.path] = candidate
            }
            for candidate in scan.byName[logical] ?? [] {
                candidatesByPath[candidate.path] = candidate
            }
            let ref = VideoLUTHealthCore.Reference(
                pathKey: entry.pathKey, rawPath: entry.rawPath, clipIDs: entry.clipIDs)
            let matched = VideoLUTHealthCore.match(
                for: ref, candidates: Array(candidatesByPath.values))
            items.append(VideoLUTHealthCore.RelinkItem(
                pathKey: entry.pathKey, rawPath: entry.rawPath, clipIDs: entry.clipIDs,
                state: matched.0, candidate: matched.1,
                candidates: matched.2, reason: matched.3))
        }
        return .success(PreviewOutcome(
            folder: folderPath, items: items, healthSummary: outcome.summary,
            scannedFiles: scan.scannedFiles, truncatedScan: scan.truncated))
    }

    private static func candidateJSON(_ candidate: VideoLUTHealthCore.Candidate) -> [String: Any] {
        var out: [String: Any] = ["path": candidate.path, "name": candidate.name]
        if let title = candidate.title { out["title"] = title }
        if let dimension = candidate.dimension { out["dimension"] = dimension }
        if let error = candidate.error { out["error"] = error }
        return out
    }

    static func previewPayload(folder raw: String, store: VideoEditorStore) async -> [String: Any] {
        switch await preview(folder: raw, store: store) {
        case .failure(let error):
            return failurePayload(error.code)
        case .success(let outcome):
            let items: [[String: Any]] = outcome.items.map { item in
                var row: [String: Any] = [
                    "path": item.rawPath,
                    "pathKey": item.pathKey,
                    "clipIDs": item.clipIDs.map(\.uuidString),
                    "clipCount": item.clipIDs.count,
                    "state": item.state.rawValue,
                    "candidates": item.candidates.map(candidateJSON),
                ]
                if let candidate = item.candidate {
                    row["candidate"] = candidateJSON(candidate)
                }
                if let reason = item.reason { row["reason"] = reason }
                return row
            }
            var counts = ["matched": 0, "ambiguous": 0, "missing": 0, "invalid": 0]
            for item in outcome.items {
                counts[item.state.rawValue, default: 0] += 1
            }
            return [
                "ok": true,
                "folder": outcome.folder,
                "items": items,
                "summary": [
                    "matched": counts["matched"] ?? 0,
                    "ambiguous": counts["ambiguous"] ?? 0,
                    "missing": counts["missing"] ?? 0,
                    "invalid": counts["invalid"] ?? 0,
                    "scannedFiles": outcome.scannedFiles,
                    "truncatedScan": outcome.truncatedScan,
                ],
                "health": summaryJSON(outcome.healthSummary),
            ]
        }
    }

    // MARK: - Validate / Apply

    nonisolated private static func validateCandidatePaths(
        _ paths: [String]) -> [String: CandidateValidation] {
        var out: [String: CandidateValidation] = [:]
        let fm = FileManager.default
        for path in paths {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir) else {
                out[path] = CandidateValidation(errorCode: "candidate-missing")
                continue
            }
            if isDir.boolValue || isSymlink(path) || !fm.isReadableFile(atPath: path) {
                out[path] = CandidateValidation(errorCode: "candidate-invalid")
                continue
            }
            do {
                let lut = try ColorGrading.loadLUT(path: path)
                out[path] = CandidateValidation(
                    errorCode: nil, title: lut.title, dimension: lut.dimension)
            } catch {
                out[path] = CandidateValidation(errorCode: "candidate-invalid")
            }
        }
        return out
    }

    static func apply(mappings: [(fromPath: String, newPath: String)],
                      store: VideoEditorStore) async -> Result<[String: Any], ServiceError> {
        if let code = VideoLUTHealthCore.validateMappings(mappings) {
            return .failure(ServiceError(code: code, message: message(for: code)))
        }
        let healthOutcome = await health(store: store)
        var healthByKey: [String: VideoLUTHealthCore.HealthEntry] = [:]
        for entry in healthOutcome.entries { healthByKey[entry.pathKey] = entry }
        var normalized: [(from: String, new: String)] = []
        for mapping in mappings {
            guard let from = VideoLUTHealthCore.normalizePath(mapping.fromPath),
                  let new = VideoLUTHealthCore.normalizePath(mapping.newPath) else {
                return .failure(ServiceError(code: "invalid-input", message: message(for: "invalid-input")))
            }
            guard let entry = healthByKey[from] else {
                return .failure(ServiceError(code: "lut-not-found", message: message(for: "lut-not-found")))
            }
            guard entry.status != .ok else {
                return .failure(ServiceError(code: "lut-ok", message: message(for: "lut-ok")))
            }
            normalized.append((from, new))
        }
        let uniqueNew = Array(Set(normalized.map(\.new))).sorted()
        let validations = await Task.detached(priority: .utility) {
            validateCandidatePaths(uniqueNew)
        }.value
        var validationByPath: [String: CandidateValidation] = [:]
        for (path, info) in validations {
            if let code = info.errorCode {
                return .failure(ServiceError(code: code, message: message(for: code)))
            }
            validationByPath[path] = info
        }
        var managedBySource: [String: String] = [:]
        var managedInfoBySource: [String: CandidateValidation] = [:]
        for source in uniqueNew {
            let sourceURL = URL(fileURLWithPath: source)
            do {
                let managed = try ColorGrading.importLUT(from: sourceURL)
                _ = try ColorGrading.loadLUT(path: managed.path)
                managedBySource[source] = managed.path
                managedInfoBySource[source] = validations[source]
            } catch {
                return .failure(ServiceError(code: "apply-failed", message: message(for: "apply-failed")))
            }
        }
        var mappingByOld: [String: String] = [:]
        for item in normalized {
            guard let managed = managedBySource[item.new] else {
                return .failure(ServiceError(code: "apply-failed", message: message(for: "apply-failed")))
            }
            mappingByOld[item.from] = managed
        }
        let updatedClips = store.applyLUTRelinks(mappingByOldPath: mappingByOld)
        guard updatedClips > 0 else {
            return .failure(ServiceError(code: "apply-failed", message: message(for: "apply-failed")))
        }
        let applied: [[String: Any]] = normalized.map { item in
            let managed = managedBySource[item.new] ?? item.new
            let info = managedInfoBySource[item.new]
            let clipCount = healthByKey[item.from]?.clipIDs.count ?? 0
            var row: [String: Any] = [
                "fromPath": item.from,
                "newPath": managed,
                "clipCount": clipCount,
            ]
            if let title = info?.title { row["title"] = title }
            if let dimension = info?.dimension { row["dimension"] = dimension }
            return row
        }
        let after = await health(store: store).summary
        return .success([
            "ok": true,
            "applied": applied,
            "updatedClips": updatedClips,
            "summaryAfter": summaryJSON(after),
        ])
    }

    static func applyPayload(mappings: [(fromPath: String, newPath: String)],
                             store: VideoEditorStore) async -> [String: Any] {
        switch await apply(mappings: mappings, store: store) {
        case .failure(let error):
            return failurePayload(error.code)
        case .success(let payload):
            return payload
        }
    }

    // MARK: - Clear missing references

    static func clear(paths: [String], confirm: Bool, store: VideoEditorStore) async -> [String: Any] {
        guard confirm else { return failurePayload("confirm-required") }
        guard !paths.isEmpty else { return failurePayload("invalid-input") }
        var normalized: [String] = []
        var seen = Set<String>()
        for raw in paths {
            guard let path = VideoLUTHealthCore.normalizePath(raw) else {
                return failurePayload("invalid-input")
            }
            if seen.insert(path).inserted { normalized.append(path) }
        }
        let healthOutcome = await health(store: store)
        var healthByKey: [String: VideoLUTHealthCore.HealthEntry] = [:]
        for entry in healthOutcome.entries { healthByKey[entry.pathKey] = entry }
        var keys: Set<String> = []
        for path in normalized {
            guard let entry = healthByKey[path] else {
                return failurePayload("lut-not-found")
            }
            guard entry.status != .ok else {
                return failurePayload("lut-ok")
            }
            keys.insert(path)
        }
        let updatedClips = store.clearLUTPaths(keys)
        guard updatedClips > 0 else { return failurePayload("apply-failed") }
        let after = await health(store: store).summary
        return [
            "ok": true,
            "cleared": Array(keys).sorted(),
            "updatedClips": updatedClips,
            "summaryAfter": summaryJSON(after),
        ]
    }
}
