import CryptoKit
import Foundation

/// 混音方案跨项目迁移纯逻辑（v0.9.42 V-14，Foundation-only）。
///
/// 包只含方案/轨道描述符（名称/类型/顺序/静音/独奏/增益），不含媒体路径、
/// 片段、UUID 或音频；导入按名称/类型映射到目标轨道，冲突 rename/skip/replace，
/// 应用只改方案库（一次 commit/undo），不动当前轨道混音或未知 opaque 条目。
nonisolated enum VideoMixTransferCore {
    static let schema = "desire-video-mix/1"
    static let maxFileBytes = 1024 * 1024
    static let maxSnapshots = 12
    static let maxTracksPerSnapshot = 128
    static let maxPlanAge: TimeInterval = 600
    static let maxNameLength = 60
    static let maxTrackNameLength = 128

    enum Failure: String, Swift.Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidPack = "invalid-pack"
        case unsupportedSchema = "unsupported-schema"
        case fileTooLarge = "file-too-large"
        case emptySnapshot = "empty-snapshot"
        case noSnapshotSelected = "no-snapshot-selected"
        case planNotFound = "plan-not-found"
        case planExpired = "plan-expired"
        case planStale = "plan-stale"
        case mappingRequired = "mapping-required"
        case mappingConflict = "mapping-conflict"
        case confirmRequired = "confirm-required"
        case tooManySnapshots = "too-many-snapshots"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case verifyFailed = "verify-failed"
    }

    enum ConflictPolicy: String, Codable, Sendable {
        case rename
        case skip
        case replace
    }

    struct PortableTrack: Codable, Equatable, Sendable {
        var name: String
        var kind: String
        var order: Int
        var muted: Bool
        var solo: Bool
        var gainDB: Double
    }

    struct PortableSnapshot: Codable, Equatable, Sendable {
        var name: String
        var tracks: [PortableTrack]
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String
        var exportedAt: Date
        var snapshots: [PortableSnapshot]
    }

    struct Mapping: Hashable, Sendable {
        var snapshotIndex: Int
        var trackIndex: Int
        var targetTrackID: UUID
    }

    struct PreviewTrack: Equatable, Sendable {
        var trackIndex: Int
        var portableName: String
        var kind: String
        var state: String       // matched-name | matched-index | ambiguous | unmatched
        var candidateTrackIDs: [UUID]
        var proposedTrackID: UUID?
    }

    struct PreviewSnapshot: Equatable, Sendable {
        var index: Int
        var name: String
        var status: String      // ready | mapping-required | name-conflict | too-many
        var conflictExistingID: UUID?
        var tracks: [PreviewTrack]
    }

    struct Plan: Equatable, Sendable {
        var id: UUID
        var createdAt: Date
        var expiresAt: Date
        var packSHA256: String
        var pack: Pack
        var snapshots: [PreviewSnapshot]
        var existingCount: Int
        var projectSignature: String
    }

    struct ApplyResult: Equatable, Sendable {
        var project: TimelineCore.Project
        var changed: Bool
        var addedNames: [String]
        var renamedNames: [String]
        var replacedNames: [String]
        var skippedNames: [String]
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func cleanedText(_ raw: String, limit: Int) -> String {
        let scalars = raw.unicodeScalars.map { scalar -> Character in
            let v = scalar.value
            return (v < 0x20 || v == 0x7F) ? " " : Character(String(scalar))
        }
        let collapsed = String(scalars)
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return String(collapsed.prefix(max(0, limit)))
    }

    static func normalizedName(_ raw: String) -> String {
        cleanedText(raw, limit: maxTrackNameLength)
            .precomposedStringWithCanonicalMapping.lowercased()
    }

    private static func sanitizedTrackName(_ raw: String) -> String {
        cleanedText(raw, limit: maxTrackNameLength)
    }

    private static func trackOrdinals(_ project: TimelineCore.Project) -> [UUID: Int] {
        var counters: [String: Int] = [:]
        var out: [UUID: Int] = [:]
        for track in project.tracks {
            guard track.kind == .audio || track.kind == .video else { continue }
            let kind = track.kind == .audio ? "audio" : "video"
            let order = counters[kind, default: 0]
            counters[kind] = order + 1
            out[track.id] = order
        }
        return out
    }

    static func projectSignature(_ project: TimelineCore.Project) -> String {
        var parts: [String] = []
        for track in project.tracks {
            let kind: String
            switch track.kind {
            case .audio: kind = "audio"
            case .video: kind = "video"
            default: kind = "other"
            }
            parts.append("\(track.id.uuidString)|\(kind)|\(track.name)")
        }
        return sha256Hex(Data(parts.joined(separator: "\n").utf8))
    }

    static func portablePack(project: TimelineCore.Project, snapshotIDs: Set<UUID>,
                             now: Date = Date()) -> Result<Pack, Failure> {
        guard !snapshotIDs.isEmpty else { return .failure(.invalidInput) }
        let snapshots = project.mixSnapshots?.snapshots ?? []
        let selected = snapshots.filter { snapshotIDs.contains($0.id) }
        guard !selected.isEmpty else { return .failure(.noSnapshotSelected) }
        let tracksByID = Dictionary(uniqueKeysWithValues: project.tracks.map { ($0.id, $0) })
        let ordinals = trackOrdinals(project)
        var portableSnapshots: [PortableSnapshot] = []
        var seenNames = Set<String>()
        for snapshot in selected {
            let trimmed = cleanedText(snapshot.name, limit: maxNameLength)
            guard !trimmed.isEmpty, !seenNames.contains(trimmed) else {
                return .failure(.invalidPack)
            }
            seenNames.insert(trimmed)
            var tracks: [PortableTrack] = []
            for state in snapshot.tracks {
                guard let track = tracksByID[state.trackID],
                      track.kind == .audio || track.kind == .video else { continue }
                let kind = track.kind == .audio ? "audio" : "video"
                guard state.gainDB.isFinite,
                      state.gainDB >= TimelineCore.minTrackGainDB,
                      state.gainDB <= TimelineCore.maxTrackGainDB else {
                    return .failure(.invalidInput)
                }
                tracks.append(PortableTrack(
                    name: sanitizedTrackName(track.name), kind: kind,
                    order: ordinals[track.id] ?? 0,
                    muted: state.muted, solo: state.solo,
                    gainDB: abs(state.gainDB) < 0.0001 ? 0 : state.gainDB))
            }
            guard !tracks.isEmpty else { return .failure(.emptySnapshot) }
            guard tracks.count <= maxTracksPerSnapshot else { return .failure(.invalidInput) }
            portableSnapshots.append(PortableSnapshot(name: trimmed, tracks: tracks))
        }
        guard !portableSnapshots.isEmpty, portableSnapshots.count <= maxSnapshots else {
            return .failure(.tooManySnapshots)
        }
        // ISO-8601 包时间戳只保留到秒，避免回读校验因亚秒截断误判不等。
        let exportedAt = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
        return .success(Pack(schema: schema, exportedAt: exportedAt, snapshots: portableSnapshots))
    }

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }

    private static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static func encode(_ pack: Pack) -> Data? {
        try? encoder().encode(pack)
    }

    static func decode(_ data: Data) -> Result<Pack, Failure> {
        guard data.count <= maxFileBytes else { return .failure(.fileTooLarge) }
        guard let pack = try? decoder().decode(Pack.self, from: data) else {
            return .failure(.invalidPack)
        }
        guard pack.schema == schema else { return .failure(.unsupportedSchema) }
        guard !pack.snapshots.isEmpty, pack.snapshots.count <= maxSnapshots else {
            return .failure(pack.snapshots.isEmpty ? .emptySnapshot : .tooManySnapshots)
        }
        var seenNames = Set<String>()
        for snapshot in pack.snapshots {
            switch VideoMixSnapshotCore.validatedName(snapshot.name) {
            case .failure: return .failure(.invalidPack)
            case .success(let name):
                let key = normalizedName(name)
                guard !key.isEmpty, seenNames.insert(key).inserted else {
                    return .failure(.invalidPack)
                }
            }
            guard !snapshot.tracks.isEmpty, snapshot.tracks.count <= maxTracksPerSnapshot else {
                return .failure(.invalidPack)
            }
            for track in snapshot.tracks {
                guard track.kind == "audio" || track.kind == "video",
                      track.order >= 0, track.order <= 4096,
                      track.name.count <= maxTrackNameLength,
                      track.gainDB.isFinite,
                      track.gainDB >= TimelineCore.minTrackGainDB,
                      track.gainDB <= TimelineCore.maxTrackGainDB else {
                    return .failure(.invalidPack)
                }
            }
        }
        return .success(pack)
    }

    static func makePlan(pack: Pack, packSHA256: String, project: TimelineCore.Project,
                         now: Date = Date()) -> Plan {
        let existing = project.mixSnapshots?.snapshots ?? []
        var existingByName: [String: VideoMixSnapshot] = [:]
        for snapshot in existing where existingByName[normalizedName(snapshot.name)] == nil {
            existingByName[normalizedName(snapshot.name)] = snapshot
        }
        let audioTracks = project.tracks.filter { $0.kind == .audio }
        let videoTracks = project.tracks.filter { $0.kind == .video }
        func kindTracks(_ kind: String) -> [TimelineCore.Track] {
            kind == "audio" ? audioTracks : videoTracks
        }
        var projectedCount = existing.count
        var previewSnapshots: [PreviewSnapshot] = []
        for (index, snapshot) in pack.snapshots.enumerated() {
            let key = normalizedName(snapshot.name)
            let conflict = existingByName[key]
            var previewTracks: [PreviewTrack] = []
            var mappingRequired = false
            for (trackIndex, track) in snapshot.tracks.enumerated() {
                let targetTracks = kindTracks(track.kind)
                let normalized = normalizedName(track.name)
                var state = "unmatched"
                var candidates: [UUID] = []
                var proposed: UUID?
                if !normalized.isEmpty {
                    let matches = targetTracks.filter { normalizedName($0.name) == normalized }
                    if matches.count == 1 {
                        state = "matched-name"
                        proposed = matches[0].id
                    } else if matches.count > 1 {
                        state = "ambiguous"
                        candidates = matches.map(\.id)
                    }
                } else if track.order < targetTracks.count {
                    state = "matched-index"
                    proposed = targetTracks[track.order].id
                }
                if proposed == nil { mappingRequired = true }
                previewTracks.append(PreviewTrack(
                    trackIndex: trackIndex, portableName: track.name,
                    kind: track.kind, state: state,
                    candidateTrackIDs: candidates, proposedTrackID: proposed))
            }
            let status: String
            if conflict != nil {
                status = "name-conflict"
            } else if projectedCount >= maxSnapshots {
                status = "too-many"
            } else if mappingRequired {
                status = "mapping-required"
            } else {
                status = "ready"
            }
            if conflict == nil, status != "too-many" { projectedCount += 1 }
            previewSnapshots.append(PreviewSnapshot(
                index: index, name: snapshot.name, status: status,
                conflictExistingID: conflict?.id, tracks: previewTracks))
        }
        return Plan(
            id: UUID(), createdAt: now, expiresAt: now.addingTimeInterval(maxPlanAge),
            packSHA256: packSHA256, pack: pack, snapshots: previewSnapshots,
            existingCount: existing.count,
            projectSignature: projectSignature(project))
    }

    private static func uniqueRenamedName(_ base: String, used: Set<String>) -> String {
        let normalizedUsed = Set(used.map { normalizedName($0) })
        var candidate = String((base + " Imported").prefix(maxNameLength))
        var counter = 1
        while normalizedUsed.contains(normalizedName(candidate)) {
            counter += 1
            let suffix = " Imported \(counter)"
            let room = maxNameLength - suffix.count
            candidate = String(base.prefix(max(0, room))) + suffix
        }
        return candidate
    }

    static func apply(project: TimelineCore.Project, pack: Pack, plan: Plan,
                      mappings: [Mapping], selectedIndices: Set<Int>,
                      policy: ConflictPolicy, confirmReplace: Bool,
                      now: Date = Date()) -> Result<ApplyResult, Failure> {
        guard now <= plan.expiresAt else { return .failure(.planExpired) }
        guard projectSignature(project) == plan.projectSignature else { return .failure(.planStale) }
        guard !selectedIndices.isEmpty else { return .failure(.noSnapshotSelected) }
        guard selectedIndices.allSatisfy({ $0 >= 0 && $0 < pack.snapshots.count }) else {
            return .failure(.invalidInput)
        }
        let tracksByID = Dictionary(uniqueKeysWithValues: project.tracks.map { ($0.id, $0) })
        var explicit: [Int: [Int: UUID]] = [:]
        for mapping in mappings {
            explicit[mapping.snapshotIndex, default: [:]][mapping.trackIndex] = mapping.targetTrackID
        }

        var entries = project.mixSnapshots?.entries ?? []
        var validSnapshots = project.mixSnapshots?.snapshots ?? []
        var usedNames = Set(validSnapshots.map { normalizedName($0.name) })
        var addedNames: [String] = []
        var renamedNames: [String] = []
        var replacedNames: [String] = []
        var skippedNames: [String] = []
        var changed = false

        for index in selectedIndices.sorted() {
            let snapshot = pack.snapshots[index]
            let preview = plan.snapshots.first(where: { $0.index == index })
            let existingConflict = validSnapshots.first { normalizedName($0.name) == normalizedName(snapshot.name) }
            if existingConflict != nil {
                switch policy {
                case .skip:
                    skippedNames.append(snapshot.name)
                    continue
                case .replace:
                    if !confirmReplace { return .failure(.confirmRequired) }
                case .rename:
                    break
                }
            }
            // Resolve + validate every track mapping for this snapshot.
            var resolved: [VideoMixTrackState] = []
            var usedTargets = Set<UUID>()
            for (trackIndex, track) in snapshot.tracks.enumerated() {
                let previewTrack = preview?.tracks.first { $0.trackIndex == trackIndex }
                guard let targetID = explicit[index]?[trackIndex] ?? previewTrack?.proposedTrackID else {
                    return .failure(.mappingRequired)
                }
                guard let targetTrack = tracksByID[targetID],
                      let targetKind = targetTrack.kind == .audio ? "audio"
                        : (targetTrack.kind == .video ? "video" : nil),
                      targetKind == track.kind else {
                    return .failure(.mappingConflict)
                }
                guard usedTargets.insert(targetID).inserted else {
                    return .failure(.mappingConflict)
                }
                resolved.append(VideoMixTrackState(
                    trackID: targetID, muted: track.muted,
                    solo: track.solo, gainDB: track.gainDB))
            }
            if let conflict = existingConflict {
                if policy == .replace {
                    guard let entryIndex = entries.firstIndex(where: { entry in
                        if case .snapshot(let existing) = entry { return existing.id == conflict.id }
                        return false
                    }) else { return .failure(.mappingConflict) }
                    let replacement = VideoMixSnapshot(
                        id: conflict.id, name: conflict.name,
                        createdAt: conflict.createdAt, tracks: resolved)
                    entries[entryIndex] = .snapshot(replacement)
                    if let validIndex = validSnapshots.firstIndex(where: { $0.id == conflict.id }) {
                        validSnapshots[validIndex] = replacement
                    }
                    replacedNames.append(conflict.name)
                    changed = true
                    continue
                }
                let name = uniqueRenamedName(snapshot.name, used: usedNames)
                usedNames.insert(normalizedName(name))
                let created = VideoMixSnapshot(name: name, createdAt: now, tracks: resolved)
                entries.append(.snapshot(created))
                validSnapshots.append(created)
                renamedNames.append(name)
                changed = true
            } else {
                guard validSnapshots.count < maxSnapshots else {
                    return .failure(.tooManySnapshots)
                }
                let created = VideoMixSnapshot(name: snapshot.name, createdAt: now, tracks: resolved)
                usedNames.insert(normalizedName(snapshot.name))
                entries.append(.snapshot(created))
                validSnapshots.append(created)
                addedNames.append(snapshot.name)
                changed = true
            }
        }
        guard validSnapshots.count <= maxSnapshots else { return .failure(.tooManySnapshots) }
        var updated = project
        updated.mixSnapshots = entries.isEmpty ? nil : VideoMixSnapshotCollection(entries: entries)
        if !changed { updated = project }
        return .success(ApplyResult(
            project: updated, changed: changed,
            addedNames: addedNames, renamedNames: renamedNames,
            replacedNames: replacedNames, skippedNames: skippedNames))
    }
}
