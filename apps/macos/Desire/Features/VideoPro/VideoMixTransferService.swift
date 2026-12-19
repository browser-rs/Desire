import Foundation

/// 混音方案跨项目导出/预览/应用服务（v0.9.42 V-14）。
///
/// 导出 JSON 包不含媒体/片段/路径；预览只读内存计划（10 分钟、最多 8 个）；
/// 应用只改方案库并调用一次 `VideoEditorStore.commit`（一步 undo），不改当前混音。
@MainActor
enum VideoMixTransferService {
    struct ExportReceipt: Equatable, Sendable {
        var path: String
        var bytes: Int
        var sha256: String
        var snapshotCount: Int
        var trackCount: Int

        var bridgeJSON: [String: Any] {
            ["ok": true, "path": path, "bytes": bytes, "sha256": sha256,
             "snapshotCount": snapshotCount, "trackCount": trackCount]
        }
    }

    struct TargetTrack: Equatable, Sendable {
        var id: UUID
        var name: String
        var kind: String
        var order: Int
    }

    struct PreviewOutcome: Equatable, Sendable {
        var plan: VideoMixTransferCore.Plan
        var targetTracks: [TargetTrack]

        var bridgeJSON: [String: Any] {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let snapshots: [[String: Any]] = plan.snapshots.map { snapshot in
                var row: [String: Any] = [
                    "index": snapshot.index, "name": snapshot.name,
                    "status": snapshot.status,
                    "tracks": snapshot.tracks.map { track -> [String: Any] in
                        var t: [String: Any] = [
                            "trackIndex": track.trackIndex,
                            "portableName": track.portableName,
                            "kind": track.kind,
                            "state": track.state,
                            "candidateTrackIDs": track.candidateTrackIDs.map(\.uuidString),
                        ]
                        if let proposed = track.proposedTrackID {
                            t["proposedTrackID"] = proposed.uuidString
                        }
                        return t
                    },
                ]
                if let conflict = snapshot.conflictExistingID {
                    row["conflictExistingID"] = conflict.uuidString
                }
                return row
            }
            return [
                "ok": true,
                "planID": plan.id.uuidString,
                "createdAt": plan.createdAt.timeIntervalSince1970,
                "expiresAt": plan.expiresAt.timeIntervalSince1970,
                "expiresAtISO": iso.string(from: plan.expiresAt),
                "packSHA256": plan.packSHA256,
                "existingCount": plan.existingCount,
                "snapshots": snapshots,
                "targetTracks": targetTracks.map {
                    ["id": $0.id.uuidString, "name": $0.name, "kind": $0.kind, "order": $0.order]
                },
            ]
        }
    }

    struct ApplyReceipt: Equatable, Sendable {
        var changed: Bool
        var addedNames: [String]
        var renamedNames: [String]
        var replacedNames: [String]
        var skippedNames: [String]
        var undoSteps: Int

        var bridgeJSON: [String: Any] {
            ["ok": true, "changed": changed, "addedNames": addedNames,
             "renamedNames": renamedNames, "replacedNames": replacedNames,
             "skippedNames": skippedNames, "undoSteps": undoSteps]
        }
    }

    private static var plans: [UUID: VideoMixTransferCore.Plan] = [:]

    private static func failure(_ error: VideoMixTransferCore.Failure) -> [String: Any] {
        ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)"]
    }

    private static func targetTracks(for project: TimelineCore.Project) -> [TargetTrack] {
        var audioOrder = 0
        var videoOrder = 0
        var out: [TargetTrack] = []
        for track in project.tracks {
            if track.kind == .audio {
                out.append(TargetTrack(id: track.id, name: track.name, kind: "audio", order: audioOrder))
                audioOrder += 1
            } else if track.kind == .video {
                out.append(TargetTrack(id: track.id, name: track.name, kind: "video", order: videoOrder))
                videoOrder += 1
            }
        }
        return out
    }

    private static func validateOutputFile(_ raw: String) -> Result<URL, VideoMixTransferCore.Failure> {
        let trimmed = (raw as NSString).expandingTildeInPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.invalidInput) }
        let url = URL(fileURLWithPath: trimmed).standardizedFileURL
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) { return .failure(.outputExists) }
        let parent = url.deletingLastPathComponent()
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &isDir), isDir.boolValue,
              (try? parent.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true else {
            return .failure(.invalidInput)
        }
        if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            return .failure(.invalidInput)
        }
        return .success(url)
    }

    static func export(path raw: String, snapshotIDs: [UUID]?,
                       store: VideoEditorStore, now: Date = Date())
        -> Result<ExportReceipt, VideoMixTransferCore.Failure> {
        let packIDs = snapshotIDs ?? store.mixSnapshots.map(\.id)
        let ids = Set(packIDs)
        guard !ids.isEmpty else { return .failure(.noSnapshotSelected) }
        let pack: VideoMixTransferCore.Pack
        switch VideoMixTransferCore.portablePack(project: store.project, snapshotIDs: ids, now: now) {
        case .failure(let error): return .failure(error)
        case .success(let value): pack = value
        }
        guard let data = VideoMixTransferCore.encode(pack), data.count <= VideoMixTransferCore.maxFileBytes else {
            return .failure(.fileTooLarge)
        }
        let url: URL
        switch validateOutputFile(raw) {
        case .failure(let error): return .failure(error)
        case .success(let value): url = value
        }
        let parent = url.deletingLastPathComponent()
        let temp = parent.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        let fm = FileManager.default
        do {
            try data.write(to: temp, options: .atomic)
            let read = try Data(contentsOf: temp)
            guard read == data,
                  case .success(let decoded) = VideoMixTransferCore.decode(read),
                  decoded == pack else {
                try? fm.removeItem(at: temp)
                return .failure(.verifyFailed)
            }
            guard !fm.fileExists(atPath: url.path) else {
                try? fm.removeItem(at: temp)
                return .failure(.outputExists)
            }
            try fm.moveItem(at: temp, to: url)
            let trackCount = pack.snapshots.reduce(0) { $0 + $1.tracks.count }
            return .success(ExportReceipt(
                path: url.path, bytes: data.count,
                sha256: VideoMixTransferCore.sha256Hex(data),
                snapshotCount: pack.snapshots.count, trackCount: trackCount))
        } catch {
            try? fm.removeItem(at: temp)
            let ns = error as NSError
            if let code = ns.userInfo[NSLocalizedDescriptionKey] as? String,
               code == "output-exists" {
                return .failure(.outputExists)
            }
            return .failure(.writeFailed)
        }
    }

    static func preview(path raw: String, store: VideoEditorStore,
                        now: Date = Date())
        -> Result<PreviewOutcome, VideoMixTransferCore.Failure> {
        let trimmed = (raw as NSString).expandingTildeInPath
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.invalidInput) }
        let url = URL(fileURLWithPath: trimmed, isDirectory: false).standardizedFileURL
        guard let values = try? url.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
            values.isRegularFile == true, values.isSymbolicLink != true else {
            return .failure(.invalidInput)
        }
        if let size = values.fileSize, size > VideoMixTransferCore.maxFileBytes {
            return .failure(.fileTooLarge)
        }
        guard let data = try? Data(contentsOf: url) else { return .failure(.invalidInput) }
        guard data.count <= VideoMixTransferCore.maxFileBytes else { return .failure(.fileTooLarge) }
        let pack: VideoMixTransferCore.Pack
        switch VideoMixTransferCore.decode(data) {
        case .failure(let error): return .failure(error)
        case .success(let value): pack = value
        }
        let sha = VideoMixTransferCore.sha256Hex(data)
        let plan = VideoMixTransferCore.makePlan(
            pack: pack, packSHA256: sha, project: store.project, now: now)
        prunePlans(now: now)
        if plans.count >= 8, let oldest = plans.values.min(by: { $0.createdAt < $1.createdAt }) {
            plans.removeValue(forKey: oldest.id)
        }
        plans[plan.id] = plan
        return .success(PreviewOutcome(plan: plan, targetTracks: targetTracks(for: store.project)))
    }

    static func apply(planID: UUID, mappings: [VideoMixTransferCore.Mapping],
                      selectedIndices: Set<Int>?, policy: VideoMixTransferCore.ConflictPolicy,
                      confirmReplace: Bool, store: VideoEditorStore, now: Date = Date())
        -> Result<ApplyReceipt, VideoMixTransferCore.Failure> {
        prunePlans(now: now)
        guard let plan = plans[planID] else { return .failure(.planNotFound) }
        guard now <= plan.expiresAt else {
            plans.removeValue(forKey: planID)
            return .failure(.planExpired)
        }
        let selected = selectedIndices ?? Set(plan.pack.snapshots.indices)
        switch VideoMixTransferCore.apply(
            project: store.project, pack: plan.pack, plan: plan,
            mappings: mappings, selectedIndices: selected,
            policy: policy, confirmReplace: confirmReplace, now: now) {
        case .failure(let error):
            if error == .planExpired { plans.removeValue(forKey: planID) }
            return .failure(error)
        case .success(let result):
            plans.removeValue(forKey: planID)
            if result.changed {
                store.commit(result.project)
            }
            return .success(ApplyReceipt(
                changed: result.changed, addedNames: result.addedNames,
                renamedNames: result.renamedNames, replacedNames: result.replacedNames,
                skippedNames: result.skippedNames, undoSteps: result.changed ? 1 : 0))
        }
    }

    private static func prunePlans(now: Date) {
        for (id, plan) in plans where now > plan.expiresAt {
            plans.removeValue(forKey: id)
        }
    }

    static func failurePayload(_ error: VideoMixTransferCore.Failure) -> [String: Any] {
        failure(error)
    }
}
