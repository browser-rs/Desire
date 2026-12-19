import Foundation

/// VideoPro 导出预设迁移包服务（v0.9.44 V-16）。
///
/// 导出只创建新的 `VideoPresetPack-<UTC>/` 目录（临时目录写两文件 → 回读 verify →
/// 改名，不覆盖既有目录、不改 Store）；预览/校验只读；应用先全量校验 + pack 未变 +
/// replace 确认，再原子替换 Store（`.bak` + 回读，失败保留旧库）。
@MainActor
enum VideoExportPresetPackageService {
    private static let fm = FileManager.default

    struct ExportReceipt: Equatable, Sendable {
        var path: String
        var directoryName: String
        var bytes: Int
        var manifestBytes: Int
        var sha256: String
        var count: Int
        var presetNames: [String]
        var exportedAt: Date

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "path": path,
                "directory": path,
                "name": directoryName,
                "schema": VideoExportPresetPackageCore.schema,
                "manifestSchema": VideoExportPresetPackageCore.manifestSchema,
                "bytes": bytes,
                "manifestBytes": manifestBytes,
                "sha256": sha256,
                "packHash": sha256,
                "count": count,
                "names": presetNames,
                "presets": presetNames,
                "exportedAt": exportedAt.timeIntervalSince1970,
            ]
        }
    }

    struct PreviewOutcome: Equatable, Sendable {
        var path: String
        var directoryName: String
        var packHash: String
        var plan: VideoExportPresetPackageCore.Plan
        var verified: Bool
        var warnings: [String]
        var count: Int
        var bytes: Int
        var sha256: String
        var packSchema: String
        var manifestSchema: String
        var existingCount: Int

        var bridgeJSON: [String: Any] {
            let incoming: [[String: Any]] = plan.items.map { item in
                var row: [String: Any] = [
                    "index": item.index,
                    "name": item.normalizedPreset.name,
                    "originalName": item.original.name,
                    "codec": item.normalizedPreset.codec,
                    "height": item.normalizedPreset.height,
                    "frameRate": item.normalizedPreset.frameRate,
                    "videoBitrateKbps": item.normalizedPreset.videoBitrateKbps,
                    "audioBitrateKbps": item.normalizedPreset.audioBitrateKbps,
                    "normalized": item.normalized,
                ]
                if item.original.name != item.normalizedPreset.name {
                    row["rawName"] = item.original.name
                }
                return row
            }
            let conflicts: [[String: Any]] = plan.items.compactMap { item in
                guard item.state != .new else { return nil }
                var row: [String: Any] = [
                    "index": item.index,
                    "name": item.normalizedPreset.name,
                    "state": item.state.rawValue,
                    "action": item.action.rawValue,
                    "finalName": item.finalName,
                ]
                if let existing = item.existingPreset {
                    row["existingID"] = existing.id.uuidString
                    row["existingName"] = existing.name
                    row["existingCodec"] = existing.codec.rawValue
                    row["existingHeight"] = existing.height
                    row["existingFrameRate"] = existing.frameRate
                    row["existingVideoBitrateKbps"] = existing.videoBitrateKbps
                    row["existingAudioBitrateKbps"] = existing.audioBitrateKbps
                }
                if item.state == .builtin && item.action == .blocked {
                    row["reason"] = VideoExportPresetPackageCore.Failure.builtinNameReserved.rawValue
                }
                return row
            }
            let actions: [[String: Any]] = plan.items.map { item in
                var row: [String: Any] = [
                    "index": item.index,
                    "name": item.normalizedPreset.name,
                    "state": item.state.rawValue,
                    "action": item.action.rawValue,
                    "finalName": item.finalName,
                    "normalized": item.normalized,
                ]
                if let existing = item.existingPreset {
                    row["existingID"] = existing.id.uuidString
                    row["existingName"] = existing.name
                }
                return row
            }
            let c = plan.counts
            return [
                "ok": true,
                "path": path,
                "directory": path,
                "name": directoryName,
                "packHash": packHash,
                "verified": verified,
                "warnings": warnings,
                "warningCount": warnings.count,
                "count": count,
                "bytes": bytes,
                "sha256": sha256,
                "schema": packSchema,
                "packSchema": packSchema,
                "manifestSchema": manifestSchema,
                "policy": plan.policy.rawValue,
                "conflictPolicy": plan.policy.rawValue,
                "existingCount": existingCount,
                "incoming": incoming,
                "conflicts": conflicts,
                "actions": actions,
                "summary": [
                    "total": c.total,
                    "add": c.add,
                    "rename": c.rename,
                    "skip": c.skip,
                    "replace": c.replace,
                    "blocked": c.blocked,
                    "conflicts": c.conflicts,
                    "builtinConflicts": c.builtinConflicts,
                    "normalized": c.normalized,
                ],
                "canApply": !plan.blocked,
                "requiresConfirm": plan.requiresConfirm,
            ]
        }
    }

    struct ApplyReceipt: Equatable, Sendable {
        var path: String
        var packHash: String
        var policy: VideoExportPresetPackageCore.ConflictPolicy
        var changed: Bool
        var addedNames: [String]
        var renamedNames: [String]
        var replacedNames: [String]
        var skippedNames: [String]
        var countsBefore: Int
        var countsAfter: Int
        var warnings: [String]

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "changed": changed,
                "path": path,
                "directory": path,
                "packHash": packHash,
                "policy": policy.rawValue,
                "conflictPolicy": policy.rawValue,
                "addedNames": addedNames,
                "renamedNames": renamedNames,
                "replacedNames": replacedNames,
                "skippedNames": skippedNames,
                "added": addedNames.count,
                "renamed": renamedNames.count,
                "replaced": replacedNames.count,
                "skipped": skippedNames.count,
                "counts": ["before": countsBefore, "after": countsAfter],
                "warnings": warnings,
                "warningCount": warnings.count,
            ]
        }
    }

    private struct LoadedPack {
        var directoryURL: URL
        var manifestData: Data?
        var presetsData: Data?
        var presetsOversize: Bool
        var extraFiles: [String]
        var verify: VideoExportPresetPackageCore.VerifyResult

        var directoryName: String { directoryURL.lastPathComponent }
    }

    // MARK: - Failure / messages

    static func failurePayload(_ failure: VideoExportPresetPackageCore.Failure) -> [String: Any] {
        ["ok": false, "code": failure.rawValue, "error": "Error: \(failure.rawValue)"]
    }

    static func message(for code: String) -> String {
        switch code {
        case "invalid-input":
            return String(localized: "The path or input is invalid.")
        case "invalid-pack":
            return String(localized: "The preset pack is not valid.")
        case "invalid-preset":
            return String(localized: "A preset name or field is invalid.")
        case "invalid-codec":
            return String(localized: "A preset codec is not supported.")
        case "invalid-range":
            return String(localized: "A preset value is outside the allowed range.")
        case "duplicate-name":
            return String(localized: "The preset pack contains duplicate preset names.")
        case "pack-too-large":
            return String(localized: "The preset pack is larger than 1 MB.")
        case "too-many-presets":
            return String(localized: "The preset pack contains too many presets.")
        case "unsupported-schema":
            return String(localized: "The preset pack schema is not supported.")
        case "builtin-name-reserved":
            return String(localized: "Built-in preset names cannot be replaced.")
        case "output-exists":
            return String(localized: "The output folder already exists.")
        case "write-failed":
            return String(localized: "Could not write the preset pack.")
        case "confirm-required":
            return String(localized: "Replacing existing presets requires confirmation.")
        case "pack-changed":
            return String(localized: "The preset pack changed after preview.")
        case "verification-failed":
            return String(localized: "The preset pack could not be verified.")
        case "missing-file":
            return String(localized: "A required preset pack file is missing.")
        case "bytes-mismatch":
            return String(localized: "The preset pack size does not match its manifest.")
        case "sha-mismatch":
            return String(localized: "The preset pack checksum does not match its manifest.")
        case "count-mismatch":
            return String(localized: "The preset pack count does not match its manifest.")
        case "invalid-manifest":
            return String(localized: "The preset pack manifest is invalid.")
        default:
            return String(localized: "The preset operation failed.")
        }
    }

    // MARK: - Path / file helpers

    private static func normalizedPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    nonisolated static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    private static func readRegularFile(_ url: URL, maxBytes: Int) -> (data: Data?, oversize: Bool) {
        if isSymlink(url) { return (nil, false) }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return (nil, false)
        }
        if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
           let size = values.fileSize, size > maxBytes {
            return (nil, true)
        }
        guard let data = try? Data(contentsOf: url) else { return (nil, false) }
        if data.count > maxBytes { return (nil, true) }
        return (data, false)
    }

    private static func loadPack(path raw: String)
        -> Result<LoadedPack, VideoExportPresetPackageCore.Failure> {
        guard let path = normalizedPath(raw) else { return .failure(.invalidInput) }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        if isSymlink(url) { return .failure(.invalidInput) }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
            return .failure(.invalidInput)
        }
        let names = (try? fm.contentsOfDirectory(atPath: path)) ?? []
        let known: Set<String> = [
            VideoExportPresetPackageCore.presetsFileName,
            VideoExportPresetPackageCore.manifestFileName,
        ]
        let extra = names.filter { !known.contains($0) }.sorted()
        let manifestURL = url.appendingPathComponent(VideoExportPresetPackageCore.manifestFileName)
        let presetsURL = url.appendingPathComponent(VideoExportPresetPackageCore.presetsFileName)
        let (manifestData, manifestOversize) = readRegularFile(
            manifestURL, maxBytes: VideoExportPresetPackageCore.maxPackBytes)
        let manifestForVerify: Data? = manifestOversize ? Data() : manifestData
        let (presetsData, presetsOversize) = readRegularFile(
            presetsURL, maxBytes: VideoExportPresetPackageCore.maxPackBytes)
        let verify = VideoExportPresetPackageCore.verify(
            manifestData: manifestForVerify, presetsData: presetsData,
            extraFiles: extra, presetsOversize: presetsOversize)
        return .success(LoadedPack(
            directoryURL: url, manifestData: manifestForVerify, presetsData: presetsData,
            presetsOversize: presetsOversize, extraFiles: extra, verify: verify))
    }

    private static func verifyPayload(_ result: VideoExportPresetPackageCore.VerifyResult,
                                      path: String) -> [String: Any] {
        var out: [String: Any] = [
            "ok": result.ok,
            "verified": result.ok,
            "path": path,
            "directory": path,
            "name": URL(fileURLWithPath: path).lastPathComponent,
            "warnings": result.warnings,
            "warningCount": result.warnings.count,
            "extraFiles": result.extraFiles,
            "errorCount": result.errors.count,
            "issues": result.errors.map { ["code": $0.rawValue] },
        ]
        if let schema = result.manifestSchema { out["manifestSchema"] = schema }
        if let packSchema = result.packSchema {
            out["schema"] = packSchema
            out["packSchema"] = packSchema
        }
        if let count = result.count { out["count"] = count }
        if let bytes = result.bytes { out["bytes"] = bytes }
        if let sha = result.sha256 { out["sha256"] = sha; out["packHash"] = sha }
        if !result.ok, let primary = result.primaryError {
            out["ok"] = false
            out["verified"] = false
            out["code"] = primary.rawValue
            out["error"] = "Error: \(primary.rawValue)"
        }
        return out
    }

    // MARK: - Export

    static func export(directory raw: String, now: Date = Date())
        -> Result<ExportReceipt, VideoExportPresetPackageCore.Failure> {
        guard let parentPath = normalizedPath(raw) else { return .failure(.invalidInput) }
        let parentURL = URL(fileURLWithPath: parentPath, isDirectory: true)
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: parentURL.path, isDirectory: &isDir), isDir.boolValue else {
            return .failure(.invalidInput)
        }
        let directoryName = VideoExportPresetPackageCore.packageDirectoryName(now: now)
        let finalURL = parentURL.appendingPathComponent(directoryName, isDirectory: true)
        if fm.fileExists(atPath: finalURL.path) || isSymlink(finalURL) {
            return .failure(.outputExists)
        }
        let storePresets = VideoExportPresetStore.shared.presets.map {
            VideoExportPresetPackageCore.packPreset(from: $0)
        }
        let normalized: [VideoExportPresetPackageCore.NormalizedPreset]
        switch VideoExportPresetPackageCore.validatedPresets(storePresets) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): normalized = value
        }
        let presets = normalized.map(\.packPreset)
        guard let presetsData = VideoExportPresetPackageCore.encodePack(presets, exportedAt: now) else {
            return .failure(.writeFailed)
        }
        guard presetsData.count <= VideoExportPresetPackageCore.maxPackBytes else {
            return .failure(.packTooLarge)
        }
        let sha = VideoExportPresetPackageCore.sha256Hex(presetsData)
        let manifest = VideoExportPresetPackageCore.Manifest(
            schema: VideoExportPresetPackageCore.manifestSchema,
            createdAt: now,
            presetsFile: VideoExportPresetPackageCore.presetsFileName,
            bytes: presetsData.count,
            sha256: sha,
            count: presets.count)
        guard let manifestData = VideoExportPresetPackageCore.encodeManifest(manifest) else {
            return .failure(.writeFailed)
        }
        let tempURL = parentURL.appendingPathComponent(
            ".\(directoryName).tmp-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tempURL, withIntermediateDirectories: true)
            let presetsURL = tempURL.appendingPathComponent(VideoExportPresetPackageCore.presetsFileName)
            let manifestURL = tempURL.appendingPathComponent(VideoExportPresetPackageCore.manifestFileName)
            try presetsData.write(to: presetsURL, options: .atomic)
            try manifestData.write(to: manifestURL, options: .atomic)
            let readPresets = try Data(contentsOf: presetsURL)
            let readManifest = try Data(contentsOf: manifestURL)
            guard readPresets == presetsData, readManifest == manifestData else {
                try? fm.removeItem(at: tempURL)
                return .failure(.verificationFailed)
            }
            let verify = VideoExportPresetPackageCore.verify(
                manifestData: readManifest, presetsData: readPresets, extraFiles: [])
            guard verify.ok, verify.warnings.isEmpty else {
                try? fm.removeItem(at: tempURL)
                return .failure(verify.primaryError ?? .verificationFailed)
            }
            if fm.fileExists(atPath: finalURL.path) || isSymlink(finalURL) {
                try? fm.removeItem(at: tempURL)
                return .failure(.outputExists)
            }
            try fm.moveItem(at: tempURL, to: finalURL)
        } catch {
            try? fm.removeItem(at: tempURL)
            return .failure(.writeFailed)
        }
        return .success(ExportReceipt(
            path: finalURL.path, directoryName: directoryName,
            bytes: presetsData.count, manifestBytes: manifestData.count,
            sha256: sha, count: presets.count,
            presetNames: presets.map(\.name), exportedAt: now))
    }

    // MARK: - Verify (read-only)

    static func verify(path raw: String) -> [String: Any] {
        switch loadPack(path: raw) {
        case .failure(let failure):
            return failurePayload(failure)
        case .success(let loaded):
            return verifyPayload(loaded.verify, path: loaded.directoryURL.path)
        }
    }

    // MARK: - Preview (read-only)

    static func preview(path raw: String,
                        policy: VideoExportPresetPackageCore.ConflictPolicy = .rename)
        -> Result<PreviewOutcome, VideoExportPresetPackageCore.Failure> {
        switch loadPack(path: raw) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let loaded):
            guard loaded.verify.ok,
                  let validated = loaded.verify.validated,
                  let presetsData = loaded.presetsData,
                  let manifest = loaded.verify.manifest else {
                return .failure(loaded.verify.primaryError ?? .verificationFailed)
            }
            let incoming = validated.map(\.packPreset)
            let existing = VideoExportPresetStore.shared.presets
            let plan: VideoExportPresetPackageCore.Plan
            switch VideoExportPresetPackageCore.conflictPlan(
                existing: existing, incoming: incoming, policy: policy) {
            case .failure(let failure):
                return .failure(failure)
            case .success(let value):
                plan = value
            }
            let packHash = loaded.verify.sha256 ?? VideoExportPresetPackageCore.sha256Hex(presetsData)
            return .success(PreviewOutcome(
                path: loaded.directoryURL.path,
                directoryName: loaded.directoryName,
                packHash: packHash,
                plan: plan,
                verified: true,
                warnings: loaded.verify.warnings,
                count: incoming.count,
                bytes: presetsData.count,
                sha256: manifest.sha256,
                packSchema: loaded.verify.packSchema ?? VideoExportPresetPackageCore.schema,
                manifestSchema: manifest.schema,
                existingCount: existing.count))
        }
    }

    // MARK: - Apply (atomic Store replace)

    static func apply(path raw: String,
                      policy: VideoExportPresetPackageCore.ConflictPolicy = .rename,
                      confirmReplace: Bool = false,
                      expectedPackHash: String? = nil)
        -> Result<ApplyReceipt, VideoExportPresetPackageCore.Failure> {
        if policy == .replace && !confirmReplace { return .failure(.confirmRequired) }
        switch loadPack(path: raw) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let loaded):
            if let expected = expectedPackHash?
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               !expected.isEmpty {
                let currentHash = loaded.presetsData.map {
                    VideoExportPresetPackageCore.sha256Hex($0)
                } ?? loaded.verify.sha256
                guard currentHash == expected else { return .failure(.packChanged) }
            }
            guard loaded.verify.ok, let validated = loaded.verify.validated else {
                return .failure(loaded.verify.primaryError ?? .verificationFailed)
            }
            let incoming = validated.map(\.packPreset)
            let store = VideoExportPresetStore.shared
            let existing = store.presets
            let plan: VideoExportPresetPackageCore.Plan
            switch VideoExportPresetPackageCore.conflictPlan(
                existing: existing, incoming: incoming, policy: policy) {
            case .failure(let failure):
                return .failure(failure)
            case .success(let value):
                plan = value
            }
            if plan.blocked { return .failure(.builtinNameReserved) }
            let next: [VideoExportPreset]
            switch VideoExportPresetPackageCore.applyPlan(existing: existing, plan: plan) {
            case .failure(let failure):
                return .failure(failure)
            case .success(let value):
                next = value
            }
            let changed = plan.counts.add + plan.counts.rename + plan.counts.replace > 0
            if changed {
                guard store.replacePresetsAtomically(next) else {
                    return .failure(.writeFailed)
                }
            }
            var addedNames: [String] = []
            var renamedNames: [String] = []
            var replacedNames: [String] = []
            var skippedNames: [String] = []
            for item in plan.items {
                switch item.action {
                case .add: addedNames.append(item.finalName)
                case .rename: renamedNames.append(item.finalName)
                case .replace: replacedNames.append(item.finalName)
                case .skip: skippedNames.append(item.normalizedPreset.name)
                case .blocked: break
                }
            }
            let packHash = loaded.verify.sha256
                ?? (loaded.presetsData.map { VideoExportPresetPackageCore.sha256Hex($0) } ?? "")
            return .success(ApplyReceipt(
                path: loaded.directoryURL.path,
                packHash: packHash,
                policy: policy,
                changed: changed,
                addedNames: addedNames,
                renamedNames: renamedNames,
                replacedNames: replacedNames,
                skippedNames: skippedNames,
                countsBefore: existing.count,
                countsAfter: store.presets.count,
                warnings: loaded.verify.warnings))
        }
    }
}
