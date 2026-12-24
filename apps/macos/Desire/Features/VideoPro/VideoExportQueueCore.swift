import Foundation

/// VideoPro 导出队列持久化纯逻辑（v0.9.53 V-25，Foundation-only 进 harness）。
///
/// schema `desire-video-export-queue/1`：entry 状态 + 受限工程快照（≤1.5MB/条、≤20 条）。
/// 启动加载时把 `queued`/`running` 改成 `interrupted`（**不自动重跑**）；`failed` 保留
/// 供 `retry`，`interrupted`/`cancelled` 可 `requeue`（需 payload）；清理孤儿 payload。
nonisolated enum VideoExportQueueCore {
    static let schema = "desire-video-export-queue/1"
    static let maxEntries = 20
    static let maxPayloadBytes = 1_500_000
    static let maxFileBytes = 12_000_000

    enum Failure: String, Error, Equatable, Sendable {
        case invalidPack = "invalid-pack"
        case unsupportedSchema = "unsupported-schema"
        case tooLarge = "too-large"

        var code: String { rawValue }

        var message: String {
            switch self {
            case .invalidPack: return String(localized: "The export queue file is invalid.")
            case .unsupportedSchema: return String(localized: "The export queue file uses an unsupported schema.")
            case .tooLarge: return String(localized: "The export queue file is too large.")
            }
        }
    }

    struct PersistedEntry: Codable, Equatable, Sendable {
        var id: UUID
        var title: String
        var destination: String
        var state: String // queued | running | done | failed | cancelled | interrupted
        var progress: Double? = nil
        var errorCode: String? = nil
        var stage: String? = nil
        var guidance: String? = nil
        var retryable: Bool? = nil
        var issues: [String]? = nil
        var attempts: Int = 1
        var retryOf: UUID? = nil
        var retriedBy: UUID? = nil
        var verified: Bool = false
        var rangeStart: Double? = nil
        var rangeEnd: Double? = nil
        var presetName: String = ""
        var payloadOmitted: Bool = false

        private enum CodingKeys: String, CodingKey {
            case id, title, destination, state, progress, errorCode, stage, guidance,
                 retryable, issues, attempts, retryOf, retriedBy, verified,
                 rangeStart, rangeEnd, presetName, payloadOmitted
        }

        init(id: UUID, title: String, destination: String, state: String,
             progress: Double? = nil, errorCode: String? = nil, stage: String? = nil,
             guidance: String? = nil, retryable: Bool? = nil, issues: [String]? = nil,
             attempts: Int = 1, retryOf: UUID? = nil, retriedBy: UUID? = nil,
             verified: Bool = false, rangeStart: Double? = nil, rangeEnd: Double? = nil,
             presetName: String = "", payloadOmitted: Bool = false) {
            self.id = id
            self.title = title
            self.destination = destination
            self.state = state
            self.progress = progress
            self.errorCode = errorCode
            self.stage = stage
            self.guidance = guidance
            self.retryable = retryable
            self.issues = issues
            self.attempts = attempts
            self.retryOf = retryOf
            self.retriedBy = retriedBy
            self.verified = verified
            self.rangeStart = rangeStart
            self.rangeEnd = rangeEnd
            self.presetName = presetName
            self.payloadOmitted = payloadOmitted
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
            destination = (try? c.decodeIfPresent(String.self, forKey: .destination)) ?? ""
            state = (try? c.decodeIfPresent(String.self, forKey: .state)) ?? "queued"
            progress = try? c.decodeIfPresent(Double.self, forKey: .progress)
            errorCode = try? c.decodeIfPresent(String.self, forKey: .errorCode)
            stage = try? c.decodeIfPresent(String.self, forKey: .stage)
            guidance = try? c.decodeIfPresent(String.self, forKey: .guidance)
            retryable = try? c.decodeIfPresent(Bool.self, forKey: .retryable)
            issues = try? c.decodeIfPresent([String].self, forKey: .issues)
            attempts = (try? c.decodeIfPresent(Int.self, forKey: .attempts)) ?? 1
            retryOf = try? c.decodeIfPresent(UUID.self, forKey: .retryOf)
            retriedBy = try? c.decodeIfPresent(UUID.self, forKey: .retriedBy)
            verified = (try? c.decodeIfPresent(Bool.self, forKey: .verified)) ?? false
            rangeStart = try? c.decodeIfPresent(Double.self, forKey: .rangeStart)
            rangeEnd = try? c.decodeIfPresent(Double.self, forKey: .rangeEnd)
            presetName = (try? c.decodeIfPresent(String.self, forKey: .presetName)) ?? ""
            payloadOmitted = (try? c.decodeIfPresent(Bool.self, forKey: .payloadOmitted)) ?? false
        }
    }

    struct PersistedPreset: Codable, Equatable, Sendable {
        var name: String
        var codec: String
        var height: Int
        var frameRate: Int
        var videoBitrateKbps: Int
        var audioBitrateKbps: Int

        private enum CodingKeys: String, CodingKey {
            case name, codec, height, frameRate, videoBitrateKbps, audioBitrateKbps
        }

        init(name: String, codec: String, height: Int, frameRate: Int,
             videoBitrateKbps: Int, audioBitrateKbps: Int) {
            self.name = name
            self.codec = codec
            self.height = height
            self.frameRate = frameRate
            self.videoBitrateKbps = videoBitrateKbps
            self.audioBitrateKbps = audioBitrateKbps
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            codec = (try? c.decodeIfPresent(String.self, forKey: .codec)) ?? "h264"
            height = (try? c.decodeIfPresent(Int.self, forKey: .height)) ?? 1080
            frameRate = (try? c.decodeIfPresent(Int.self, forKey: .frameRate)) ?? 0
            videoBitrateKbps = (try? c.decodeIfPresent(Int.self, forKey: .videoBitrateKbps)) ?? 8000
            audioBitrateKbps = (try? c.decodeIfPresent(Int.self, forKey: .audioBitrateKbps)) ?? 128
        }
    }

    struct PersistedPayload: Codable, Equatable, Sendable {
        var projectJSON: String? = nil
        var preset: PersistedPreset
        var destination: String
        var rangeStart: Double? = nil
        var rangeEnd: Double? = nil

        private enum CodingKeys: String, CodingKey {
            case projectJSON, preset, destination, rangeStart, rangeEnd
        }

        init(projectJSON: String?, preset: PersistedPreset, destination: String,
             rangeStart: Double? = nil, rangeEnd: Double? = nil) {
            self.projectJSON = projectJSON
            self.preset = preset
            self.destination = destination
            self.rangeStart = rangeStart
            self.rangeEnd = rangeEnd
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            projectJSON = try? c.decodeIfPresent(String.self, forKey: .projectJSON)
            preset = (try? c.decodeIfPresent(PersistedPreset.self, forKey: .preset))
                ?? PersistedPreset(name: "", codec: "h264", height: 1080, frameRate: 0,
                                   videoBitrateKbps: 8000, audioBitrateKbps: 128)
            destination = (try? c.decodeIfPresent(String.self, forKey: .destination)) ?? ""
            rangeStart = try? c.decodeIfPresent(Double.self, forKey: .rangeStart)
            rangeEnd = try? c.decodeIfPresent(Double.self, forKey: .rangeEnd)
        }
    }

    struct PersistedFile: Codable, Equatable, Sendable {
        var schema: String = VideoExportQueueCore.schema
        var savedAt: Date
        var entries: [PersistedEntry]
        var payloads: [String: PersistedPayload]

        private enum CodingKeys: String, CodingKey {
            case schema, savedAt, entries, payloads
        }

        init(schema: String = VideoExportQueueCore.schema, savedAt: Date,
             entries: [PersistedEntry], payloads: [String: PersistedPayload]) {
            self.schema = schema
            self.savedAt = savedAt
            self.entries = entries
            self.payloads = payloads
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = (try? c.decodeIfPresent(String.self, forKey: .schema)) ?? ""
            savedAt = (try? c.decodeIfPresent(Date.self, forKey: .savedAt))
                ?? Date(timeIntervalSince1970: 0)
            entries = (try? c.decodeIfPresent([PersistedEntry].self, forKey: .entries)) ?? []
            payloads = (try? c.decodeIfPresent([String: PersistedPayload].self, forKey: .payloads)) ?? [:]
        }
    }

    struct LoadResult: Equatable, Sendable {
        var entries: [PersistedEntry]
        var payloads: [String: PersistedPayload]
        var warnings: [String]
        var changed: Bool
    }

    static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    static func parseISO(_ raw: String) -> Date? {
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = full.date(from: raw) { return d }
        let base = ISO8601DateFormatter()
        base.formatOptions = [.withInternetDateTime]
        return base.date(from: raw)
    }

    static func encode(_ file: PersistedFile) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(isoString(date))
        }
        return try? encoder.encode(file)
    }

    static func decode(_ data: Data) -> Result<PersistedFile, Failure> {
        guard data.count <= maxFileBytes else { return .failure(.tooLarge) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let raw = try c.decode(String.self)
            guard let date = parseISO(raw) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid ISO8601 date")
            }
            return date
        }
        guard let file = try? decoder.decode(PersistedFile.self, from: data) else {
            return .failure(.invalidPack)
        }
        guard file.schema == schema else {
            return .failure(file.schema.hasPrefix("desire-video-export-queue/") ? .unsupportedSchema : .invalidPack)
        }
        return .success(file)
    }

    static func sanitizePayload(projectJSON: String?, preset: PersistedPreset,
                                destination: String, rangeStart: Double? = nil,
                                rangeEnd: Double? = nil) -> (payload: PersistedPayload, omitted: Bool) {
        if let json = projectJSON, json.utf8.count > maxPayloadBytes {
            return (PersistedPayload(projectJSON: nil, preset: preset, destination: destination,
                                     rangeStart: rangeStart, rangeEnd: rangeEnd), true)
        }
        return (PersistedPayload(projectJSON: projectJSON, preset: preset, destination: destination,
                                 rangeStart: rangeStart, rangeEnd: rangeEnd), false)
    }

    static func isValidState(_ state: String) -> Bool {
        ["queued", "running", "done", "failed", "cancelled", "interrupted"].contains(state)
    }

    /// 启动加载：进行中 → interrupted；清理无效 destination/重复 id；trim 到 ≤20（优先丢最旧
    /// done/cancelled）；payloads 只保留被保留且仍需负载的 entry。
    static func applyLoad(_ file: PersistedFile) -> LoadResult {
        var warnings: [String] = []
        var changed = false
        var seen = Set<UUID>()
        var entries: [PersistedEntry] = []
        for raw in file.entries {
            var entry = raw
            guard !entry.destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                warnings.append("dropped-invalid-entry")
                changed = true
                continue
            }
            guard seen.insert(entry.id).inserted else {
                warnings.append("dropped-duplicate-entry")
                changed = true
                continue
            }
            if !isValidState(entry.state) {
                warnings.append("dropped-invalid-state")
                changed = true
                continue
            }
            if entry.state == "queued" || entry.state == "running" {
                entry.state = "interrupted"
                entry.retryable = false
                entry.errorCode = "interrupted"
                entry.stage = "load"
                entry.guidance = "interrupted"
                entry.progress = nil
                changed = true
            }
            if entry.state == "failed" && entry.payloadOmitted {
                entry.retryable = false
            }
            entries.append(entry)
        }
        // trim to maxEntries: drop oldest terminal done/cancelled first, then oldest any non-running
        while entries.count > maxEntries {
            if let idx = entries.firstIndex(where: { $0.state == "done" || $0.state == "cancelled" }) {
                entries.remove(at: idx)
                warnings.append("trimmed-terminal-entry")
            } else if let idx = entries.firstIndex(where: { $0.state != "running" && $0.state != "queued" }) {
                entries.remove(at: idx)
                warnings.append("trimmed-oldest-entry")
            } else {
                entries.removeFirst()
                warnings.append("trimmed-oldest-entry")
            }
            changed = true
        }
        var payloads: [String: PersistedPayload] = [:]
        let keptIDs = Set(entries.map { $0.id.uuidString })
        for (key, payload) in file.payloads {
            guard keptIDs.contains(key) else { changed = true; continue }
            guard let entry = entries.first(where: { $0.id.uuidString == key }) else { continue }
            // terminal done never needs payload
            if entry.state == "done" {
                changed = true
                continue
            }
            // prefer non-nil project payload; drop empty stub
            if payload.projectJSON == nil && entry.state != "failed" && entry.state != "interrupted" && entry.state != "cancelled" {
                continue
            }
            payloads[key] = payload
        }
        for idx in entries.indices {
            let key = entries[idx].id.uuidString
            if payloads[key] == nil && entries[idx].state != "done" {
                if !entries[idx].payloadOmitted {
                    entries[idx].payloadOmitted = true
                    changed = true
                }
            } else if payloads[key]?.projectJSON == nil && entries[idx].state != "done" {
                entries[idx].payloadOmitted = true
            }
        }
        return LoadResult(entries: entries, payloads: payloads, warnings: warnings, changed: changed)
    }

    /// 构建待持久化文件：只保存活跃/可恢复状态需要的 payload；清理终态 payload。
    static func buildFile(entries: [PersistedEntry], payloads: [String: PersistedPayload],
                          now: Date = Date()) -> PersistedFile {
        var savedEntries: [PersistedEntry] = []
        var savedPayloads: [String: PersistedPayload] = [:]
        for var entry in entries {
            let key = entry.id.uuidString
            switch entry.state {
            case "done", "cancelled":
                // 终态保留 entry；cancelled 需要 payload 才能 requeue
                if entry.state == "cancelled", let payload = payloads[key] {
                    savedPayloads[key] = payload
                }
                savedEntries.append(entry)
            case "queued", "running", "failed", "interrupted":
                if let payload = payloads[key] {
                    let sanitized = sanitizePayload(projectJSON: payload.projectJSON,
                                                    preset: payload.preset,
                                                    destination: payload.destination,
                                                    rangeStart: payload.rangeStart,
                                                    rangeEnd: payload.rangeEnd)
                    savedPayloads[key] = sanitized.payload
                    entry.payloadOmitted = sanitized.omitted || sanitized.payload.projectJSON == nil
                } else {
                    entry.payloadOmitted = true
                }
                savedEntries.append(entry)
            default:
                savedEntries.append(entry)
            }
        }
        savedEntries = Array(savedEntries.suffix(maxEntries))
        let kept = Set(savedEntries.map { $0.id.uuidString })
        savedPayloads = savedPayloads.filter { kept.contains($0.key) }
        return PersistedFile(savedAt: now, entries: savedEntries, payloads: savedPayloads)
    }
}
