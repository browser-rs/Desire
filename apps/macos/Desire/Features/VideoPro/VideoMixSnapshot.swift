import Foundation

/// 可编码任意 JSON 值（v0.9.30 ⑤-1）：用于保留工程里未知/损坏的混音方案
/// 原始条目，编码时原位写回，不丢未知项、不让整工程解码失败。
nonisolated enum JSONValue: Codable, Equatable, Sendable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let flag = try? c.decode(Bool.self) {
            self = .bool(flag)
        } else if let number = try? c.decode(Double.self) {
            self = .number(number)
        } else if let text = try? c.decode(String.self) {
            self = .string(text)
        } else if let array = try? c.decode([JSONValue].self) {
            self = .array(array)
        } else if let object = try? c.decode([String: JSONValue].self) {
            self = .object(object)
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .object(let value): try c.encode(value)
        case .array(let value): try c.encode(value)
        case .string(let value): try c.encode(value)
        case .number(let value): try c.encode(value)
        case .bool(let value): try c.encode(value)
        case .null: try c.encodeNil()
        }
    }
}

/// 混音方案中的单轨设置（v0.9.30 ⑤-1）。只存 track UUID + muted/solo/gainDB；
/// 不存片段/效果/音频资源路径。
nonisolated struct VideoMixTrackState: Codable, Equatable, Sendable {
    var trackID: UUID
    var muted: Bool = false
    var solo: Bool = false
    var gainDB: Double = 0

    private enum CodingKeys: String, CodingKey {
        case trackID, muted, solo, gainDB
    }

    init(trackID: UUID, muted: Bool, solo: Bool, gainDB: Double) {
        self.trackID = trackID
        self.muted = muted
        self.solo = solo
        self.gainDB = gainDB
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = try c.decodeIfPresent(UUID.self, forKey: .trackID) else {
            throw DecodingError.keyNotFound(
                CodingKeys.trackID,
                DecodingError.Context(codingPath: decoder.codingPath,
                                      debugDescription: "mix snapshot track needs trackID"))
        }
        trackID = id
        muted = try c.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        solo = try c.decodeIfPresent(Bool.self, forKey: .solo) ?? false
        let gain = try c.decodeIfPresent(Double.self, forKey: .gainDB) ?? 0
        guard gain.isFinite,
              gain >= TimelineCore.minTrackGainDB, gain <= TimelineCore.maxTrackGainDB else {
            throw DecodingError.dataCorruptedError(
                forKey: .gainDB, in: c,
                debugDescription: "mix snapshot track gain out of range")
        }
        gainDB = abs(gain) < 0.0001 ? 0 : gain
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(trackID, forKey: .trackID)
        try c.encode(muted, forKey: .muted)
        try c.encode(solo, forKey: .solo)
        try c.encode(gainDB, forKey: .gainDB)
    }
}

/// 项目内轨道混音方案（v0.9.30 ⑤-1）：名称 1–60 字，只捕获 audio/video 轨。
nonisolated struct VideoMixSnapshot: Codable, Equatable, Identifiable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int = 1
    var id: UUID = UUID()
    var name: String
    var createdAt: Date
    var tracks: [VideoMixTrackState]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, id, name, createdAt, tracks
    }

    init(id: UUID = UUID(), name: String, createdAt: Date = Date(),
         tracks: [VideoMixTrackState]) {
        self.schemaVersion = Self.currentSchemaVersion
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.tracks = tracks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        guard version == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion, in: c,
                debugDescription: "unsupported mix snapshot schema version")
        }
        schemaVersion = version
        guard let id = try c.decodeIfPresent(UUID.self, forKey: .id) else {
            throw DecodingError.keyNotFound(
                CodingKeys.id,
                DecodingError.Context(codingPath: decoder.codingPath,
                                      debugDescription: "mix snapshot needs id"))
        }
        self.id = id
        guard let name = try c.decodeIfPresent(String.self, forKey: .name),
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.count <= VideoMixSnapshotCore.maxNameLength else {
            throw DecodingError.dataCorruptedError(
                forKey: .name, in: c,
                debugDescription: "invalid mix snapshot name")
        }
        self.name = name
        guard let createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) else {
            throw DecodingError.keyNotFound(
                CodingKeys.createdAt,
                DecodingError.Context(codingPath: decoder.codingPath,
                                      debugDescription: "mix snapshot needs createdAt"))
        }
        self.createdAt = createdAt
        tracks = try c.decodeIfPresent([VideoMixTrackState].self, forKey: .tracks) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(tracks, forKey: .tracks)
    }
}

/// 工程里的混音方案封装（v0.9.30 ⑤-1）：保留条目顺序；合法 v1 进入
/// snapshots，坏项/未知 schemaVersion 进 opaque 只读项，编码时原位写回。
nonisolated struct VideoMixSnapshotCollection: Codable, Equatable {
    enum Entry: Equatable, Sendable {
        case snapshot(VideoMixSnapshot)
        case opaque(JSONValue)
    }

    var entries: [Entry]

    init(entries: [Entry] = []) {
        self.entries = entries
    }

    init(snapshots: [VideoMixSnapshot]) {
        self.entries = snapshots.map { .snapshot($0) }
    }

    var snapshots: [VideoMixSnapshot] {
        entries.compactMap { entry in
            if case .snapshot(let snapshot) = entry { return snapshot }
            return nil
        }
    }

    var opaqueCount: Int {
        entries.reduce(0) { count, entry in
            if case .opaque = entry { return count + 1 }
            return count
        }
    }

    var isEmpty: Bool { entries.isEmpty }

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var parsed: [Entry] = []
        while !container.isAtEnd {
            let raw = try container.decode(JSONValue.self)
            if let snapshot = Self.decodeSnapshot(from: raw) {
                parsed.append(.snapshot(snapshot))
            } else {
                parsed.append(.opaque(raw))
            }
        }
        entries = parsed
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        for entry in entries {
            switch entry {
            case .opaque(let raw):
                try container.encode(raw)
            case .snapshot(let snapshot):
                try container.encode(try Self.jsonValue(of: snapshot))
            }
        }
    }

    private static func decodeSnapshot(from raw: JSONValue) -> VideoMixSnapshot? {
        guard case .object = raw,
              let data = try? JSONEncoder().encode(raw),
              let snapshot = try? JSONDecoder().decode(VideoMixSnapshot.self, from: data) else {
            return nil
        }
        return snapshot
    }

    private static func jsonValue(of snapshot: VideoMixSnapshot) throws -> JSONValue {
        let data = try JSONEncoder().encode(snapshot)
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }
}
