import Foundation

/// 混音快照纯逻辑（v0.9.30 ⑤-1，Foundation-only，进 harness）：
/// 名称/数量/增益校验、捕获当前 audio/video 轨、保存/更新/重命名/删除/应用
/// 的纯 Project 变换。应用按 track UUID 匹配，缺失轨计数、新轨保持、仅 text
/// 轨忽略；无变化返回原 Project（Store 不新增 undo）。
nonisolated enum VideoMixSnapshotCore {
    static let maxSnapshots = 12
    static let maxNameLength = 60

    enum Failure: Error, Equatable, Sendable {
        case nameRequired
        case nameTooLong
        case duplicateName
        case tooManySnapshots
        case snapshotNotFound
        case invalidGain(UUID?)

        var code: String {
            switch self {
            case .nameRequired: return "name-required"
            case .nameTooLong: return "name-too-long"
            case .duplicateName: return "duplicate-name"
            case .tooManySnapshots: return "too-many-snapshots"
            case .snapshotNotFound: return "snapshot-not-found"
            case .invalidGain: return "invalid-gain"
            }
        }

        var message: String {
            switch self {
            case .nameRequired: return "snapshot name is required"
            case .nameTooLong: return "snapshot name is too long (max \(VideoMixSnapshotCore.maxNameLength))"
            case .duplicateName: return "a mix snapshot with this name already exists"
            case .tooManySnapshots: return "too many mix snapshots (max \(VideoMixSnapshotCore.maxSnapshots))"
            case .snapshotNotFound: return "mix snapshot not found"
            case .invalidGain: return "mix snapshot contains an invalid track gain"
            }
        }
    }

    static func validatedName(_ raw: String) -> Result<String, Failure> {
        let cleaned = raw.unicodeScalars.map { scalar -> Character in
            scalar.value < 0x20 || scalar.value == 0x7F ? " " : Character(String(scalar))
        }
        let collapsed = String(cleaned).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !collapsed.isEmpty else { return .failure(.nameRequired) }
        guard collapsed.count <= maxNameLength else { return .failure(.nameTooLong) }
        return .success(collapsed)
    }

    /// 捕获当前工程所有 audio/video 轨（含视频伴音）；text 轨不捕获。
    static func captureTrackStates(project: TimelineCore.Project) -> [VideoMixTrackState] {
        project.tracks.compactMap { track in
            guard track.kind == .audio || track.kind == .video else { return nil }
            let gain = TimelineCore.clampTrackGainDB(track.gainDB ?? 0)
            return VideoMixTrackState(trackID: track.id,
                                      muted: track.muted,
                                      solo: track.solo == true,
                                      gainDB: abs(gain) < 0.0001 ? 0 : gain)
        }
    }

    /// 同名不自动覆盖：无 replacingID 时重名拒绝；显式 replacingID 才更新已有方案。
    static func saveSnapshot(project: TimelineCore.Project, name: String,
                             replacingID: UUID? = nil, now: Date = Date())
        -> Result<(project: TimelineCore.Project, snapshot: VideoMixSnapshot), Failure> {
        let resolvedName: String
        switch validatedName(name) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): resolvedName = value
        }
        let collection = project.mixSnapshots ?? VideoMixSnapshotCollection()
        var entries = collection.entries
        let valid = collection.snapshots
        let snapshot: VideoMixSnapshot
        if let replacingID {
            guard let index = entries.firstIndex(where: { entry in
                if case .snapshot(let existing) = entry { return existing.id == replacingID }
                return false
            }), let existing = valid.first(where: { $0.id == replacingID }) else {
                return .failure(.snapshotNotFound)
            }
            if valid.contains(where: { $0.id != replacingID && $0.name == resolvedName }) {
                return .failure(.duplicateName)
            }
            snapshot = VideoMixSnapshot(id: replacingID, name: resolvedName,
                                        createdAt: existing.createdAt,
                                        tracks: captureTrackStates(project: project))
            entries[index] = .snapshot(snapshot)
        } else {
            if valid.contains(where: { $0.name == resolvedName }) {
                return .failure(.duplicateName)
            }
            guard valid.count < maxSnapshots else { return .failure(.tooManySnapshots) }
            snapshot = VideoMixSnapshot(name: resolvedName, createdAt: now,
                                        tracks: captureTrackStates(project: project))
            entries.append(.snapshot(snapshot))
        }
        var updated = project
        updated.mixSnapshots = VideoMixSnapshotCollection(entries: entries)
        return .success((updated, snapshot))
    }

    static func renameSnapshot(project: TimelineCore.Project, snapshotID: UUID, name: String)
        -> Result<TimelineCore.Project, Failure> {
        let resolvedName: String
        switch validatedName(name) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): resolvedName = value
        }
        guard let collection = project.mixSnapshots,
              let index = collection.entries.firstIndex(where: { entry in
                  if case .snapshot(let existing) = entry { return existing.id == snapshotID }
                  return false
              }), case .snapshot(var snapshot) = collection.entries[index] else {
            return .failure(.snapshotNotFound)
        }
        if collection.snapshots.contains(where: { $0.id != snapshotID && $0.name == resolvedName }) {
            return .failure(.duplicateName)
        }
        guard snapshot.name != resolvedName else { return .success(project) }
        snapshot.name = resolvedName
        var entries = collection.entries
        entries[index] = .snapshot(snapshot)
        var updated = project
        updated.mixSnapshots = VideoMixSnapshotCollection(entries: entries)
        return .success(updated)
    }

    static func removeSnapshot(project: TimelineCore.Project, snapshotID: UUID)
        -> Result<TimelineCore.Project, Failure> {
        guard let collection = project.mixSnapshots,
              let index = collection.entries.firstIndex(where: { entry in
                  if case .snapshot(let existing) = entry { return existing.id == snapshotID }
                  return false
              }) else {
            return .failure(.snapshotNotFound)
        }
        var entries = collection.entries
        entries.remove(at: index)
        var updated = project
        updated.mixSnapshots = entries.isEmpty ? nil : VideoMixSnapshotCollection(entries: entries)
        return .success(updated)
    }

    struct ApplyResult: Equatable, Sendable {
        let project: TimelineCore.Project
        let appliedTrackIDs: [UUID]
        let missingTrackIDs: [UUID]
        let ignoredTrackIDs: [UUID]
        let unchangedCount: Int
    }

    /// 完整校验后一次应用：坏增益整次拒绝无部分写；缺失轨计数不新建；
    /// 仅 text 轨忽略；新轨保持当前设置；false/0 规范回 nil。
    static func applySnapshot(project: TimelineCore.Project, snapshotID: UUID)
        -> Result<ApplyResult, Failure> {
        guard let snapshot = project.mixSnapshots?.snapshots.first(where: { $0.id == snapshotID }) else {
            return .failure(.snapshotNotFound)
        }
        for state in snapshot.tracks {
            guard state.gainDB.isFinite,
                  state.gainDB >= TimelineCore.minTrackGainDB,
                  state.gainDB <= TimelineCore.maxTrackGainDB else {
                return .failure(.invalidGain(state.trackID))
            }
        }
        var updated = project
        var applied: [UUID] = []
        var missing: [UUID] = []
        var ignored: [UUID] = []
        var unchanged = 0
        for state in snapshot.tracks {
            guard let index = updated.tracks.firstIndex(where: { $0.id == state.trackID }) else {
                missing.append(state.trackID)
                continue
            }
            let track = updated.tracks[index]
            guard track.kind == .audio || track.kind == .video else {
                ignored.append(state.trackID)
                continue
            }
            let currentGainRaw = TimelineCore.clampTrackGainDB(track.gainDB ?? 0)
            let currentGain = abs(currentGainRaw) < 0.0001 ? 0 : currentGainRaw
            if track.muted == state.muted
                && (track.solo == true) == state.solo
                && abs(currentGain - state.gainDB) < 0.0001 {
                unchanged += 1
                continue
            }
            updated.tracks[index].muted = state.muted
            updated.tracks[index].solo = state.solo ? true : nil
            updated.tracks[index].gainDB = abs(state.gainDB) < 0.0001 ? nil : state.gainDB
            applied.append(state.trackID)
        }
        if applied.isEmpty {
            return .success(ApplyResult(project: project, appliedTrackIDs: [],
                                        missingTrackIDs: missing,
                                        ignoredTrackIDs: ignored,
                                        unchangedCount: unchanged))
        }
        return .success(ApplyResult(project: updated, appliedTrackIDs: applied,
                                    missingTrackIDs: missing, ignoredTrackIDs: ignored,
                                    unchangedCount: unchanged))
    }
}
