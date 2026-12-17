import Foundation

/// 渠道多画幅导出包纯规则（v0.9.35 V-07，Foundation-only 进 harness）。
/// 内置映射只作默认交付参考，不宣称平台官方规格；所有输出写入指定目录的
/// ChannelExports/<project>-<timestamp>/ 并落 manifest（含哈希/尺寸/时长/封面）。
nonisolated enum VideoChannelExportCore {
    static let schema = "video-channel-export/1"

    enum ErrorCode: String, Codable {
        case invalidChannel = "invalid-channel"
        case duplicateChannel = "duplicate-channel"
        case emptyTimeline = "empty-timeline"
        case invalidCoverTime = "invalid-cover-time"
        case outputExists = "output-exists"
        case exportFailed = "export-failed"
        case invalidInput = "invalid-input"
        case invalidSubtitleOption = "invalid-subtitle-option"
        case noSubtitles = "no-subtitles"
        case noMarkers = "no-markers"
        case subtitleWriteFailed = "subtitle-write-failed"
        case chapterWriteFailed = "chapter-write-failed"
        case sidecarVerificationFailed = "sidecar-verification-failed"
    }

    struct ExportError: Error, Equatable {
        let code: String
        let message: String

        static func make(_ code: ErrorCode, _ message: String) -> ExportError {
            ExportError(code: code.rawValue, message: message)
        }
    }

    struct CanvasSpec: Codable, Equatable {
        var width: Int
        var height: Int
        var frameRate: Int
        var background: String?
    }

    struct ChannelProfile: Equatable {
        var slug: String
        var displayName: String
        var preset: String
        var fit: String
        var recommendedFor: String
        var aspectWidth: Int
        var aspectHeight: Int
    }

    static let builtins: [ChannelProfile] = [
        ChannelProfile(slug: "x", displayName: "X", preset: "hd1080",
                       fit: "fill", recommendedFor: "X / 16:9", aspectWidth: 16, aspectHeight: 9),
        ChannelProfile(slug: "juejin", displayName: "掘金", preset: "hd1080",
                       fit: "fill", recommendedFor: "掘金 / 16:9", aspectWidth: 16, aspectHeight: 9),
        ChannelProfile(slug: "v2ex", displayName: "V2EX", preset: "hd1080",
                       fit: "fill", recommendedFor: "V2EX / 16:9", aspectWidth: 16, aspectHeight: 9),
        ChannelProfile(slug: "xiaohongshu", displayName: "小红书", preset: "vertical",
                       fit: "fill", recommendedFor: "小红书 / 9:16", aspectWidth: 9, aspectHeight: 16),
        ChannelProfile(slug: "square", displayName: "1:1", preset: "square",
                       fit: "fill", recommendedFor: "1:1 可选", aspectWidth: 1, aspectHeight: 1),
    ]

    static let defaultChannelSlugs = ["x", "juejin", "v2ex", "xiaohongshu"]

    static func profile(for slug: String) -> ChannelProfile? {
        builtins.first { $0.slug == slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    }

    struct CoverRequest: Codable, Equatable {
        var time: Double
        var percent: Int
        var label: String
    }

    struct ChannelVariant: Codable, Equatable {
        var channelSlug: String
        var displayName: String
        var width: Int
        var height: Int
        var frameRate: Int
        var background: String?
        var fit: String
        var outputRelativePath: String
        var coverRelativePaths: [String]
    }

    struct SidecarRequest: Codable, Equatable {
        var kind: String          // "subtitles" | "chapters"
        var format: String        // "srt" | "vtt" | "ass" | "txt"
        var tracks: String?       // "all" | "bilingual" (subtitles only)
        var relativePath: String
    }

    struct SidecarRecord: Codable, Equatable {
        var kind: String
        var format: String
        var file: String
        var status: String        // "pending" | "done" | "failed" | "cancelled" | "skipped"
        var cueCount: Int?
        var markerCount: Int?
        var byteCount: Int?
        var sha256: String?
        var errorCode: String?

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "kind": kind, "format": format, "file": file, "status": status,
            ]
            if let cueCount { out["cueCount"] = cueCount }
            if let markerCount { out["markerCount"] = markerCount }
            if let byteCount { out["byteCount"] = byteCount }
            if let sha256 { out["sha256"] = String(sha256.prefix(12)) }
            if let errorCode { out["errorCode"] = errorCode }
            return out
        }
    }

    struct Plan: Codable, Equatable {
        var folderRelativePath: String
        var manifestRelativePath: String
        var projectName: String
        var projectFingerprint: String
        var duration: Double
        var presetName: String?
        var heightOverride: Int?
        var overwrite: Bool
        var channels: [ChannelVariant]
        var covers: [CoverRequest]
        var sidecars: [SidecarRequest] = []
    }

    struct CoverFile: Codable, Equatable {
        var label: String
        var time: Double
        var path: String
        var sha256: String
    }

    struct ManifestRecord: Codable, Equatable {
        var channelSlug: String
        var displayName: String
        var width: Int
        var height: Int
        var duration: Double
        var file: String
        var sha256: String
        var byteCount: Int
        var coverFiles: [CoverFile]
        var status: String
        var errorCode: String?
    }

    struct Manifest: Equatable {
        var schema: String = VideoChannelExportCore.schema
        var projectName: String
        var projectFingerprint: String
        var sourcePath: String?
        var canvasWidth: Int?
        var canvasHeight: Int?
        var frameRate: Int
        var duration: Double
        var presetName: String?
        var startedAt: Date
        var finishedAt: Date?
        var status: String
        var records: [ManifestRecord]
        var estimatedOutputs: Int
        var projectChangedDuringRun: Bool
        var cancelled: Bool
        /// v0.9.36 V-08：字幕/章节伴随文件记录；旧 manifest 缺键 = nil。
        var sidecars: [SidecarRecord]? = nil

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": status != "failed" || !records.isEmpty,
                "schema": schema,
                "projectName": projectName,
                "projectFingerprint": projectFingerprint,
                "frameRate": frameRate,
                "duration": duration,
                "startedAt": startedAt.timeIntervalSince1970,
                "status": status,
                "estimatedOutputs": estimatedOutputs,
                "projectChangedDuringRun": projectChangedDuringRun,
                "cancelled": cancelled,
                "records": records.map { record -> [String: Any] in
                    var row: [String: Any] = [
                        "channelSlug": record.channelSlug,
                        "displayName": record.displayName,
                        "width": record.width,
                        "height": record.height,
                        "duration": record.duration,
                        "file": record.file,
                        "sha256": String(record.sha256.prefix(12)),
                        "byteCount": record.byteCount,
                        "status": record.status,
                        "coverFiles": record.coverFiles.map { cover -> [String: Any] in
                            ["label": cover.label, "time": cover.time, "path": cover.path,
                             "sha256": String(cover.sha256.prefix(12))]
                        },
                    ]
                    if let errorCode = record.errorCode { row["errorCode"] = errorCode }
                    return row
                },
            ]
            if let sourcePath { out["sourcePath"] = sourcePath }
            if let canvasWidth { out["canvasWidth"] = canvasWidth }
            if let canvasHeight { out["canvasHeight"] = canvasHeight }
            if let presetName { out["presetName"] = presetName }
            if let finishedAt { out["finishedAt"] = finishedAt.timeIntervalSince1970 }
            if let sidecars, !sidecars.isEmpty {
                out["sidecars"] = sidecars.map(\.bridgeJSON)
            }
            return out
        }
    }

    static func sanitizedComponent(_ raw: String, fallback: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let scalars = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let cleaned = String(scalars).trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return cleaned.isEmpty ? fallback : String(cleaned.prefix(48))
    }

    static func timestampString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    static func evenEdge(_ value: Double) -> Int {
        let rounded = max(2, Int(value.rounded()))
        return rounded % 2 == 0 ? rounded : rounded + 1
    }

    static func targetSize(profile: ChannelProfile, heightOverride: Int?) -> (width: Int, height: Int) {
        if let raw = heightOverride, raw > 0 {
            let shortEdge = max(144, min(8192, raw))
            if profile.aspectWidth == profile.aspectHeight {
                return (shortEdge, shortEdge)
            }
            if profile.aspectWidth > profile.aspectHeight {
                let width = evenEdge(Double(shortEdge) * Double(profile.aspectWidth) / Double(profile.aspectHeight))
                return (width, shortEdge)
            }
            let height = evenEdge(Double(shortEdge) * Double(profile.aspectHeight) / Double(profile.aspectWidth))
            return (shortEdge, height)
        }
        switch profile.preset {
        case "vertical": return (1080, 1920)
        case "square": return (1080, 1080)
        default: return (1920, 1080)
        }
    }

    static func defaultCoverTimes(duration: Double) -> [CoverRequest] {
        guard duration > 0, duration.isFinite else { return [] }
        let safeLower = min(0.05, duration / 2)
        let safeUpper = max(safeLower, duration - min(0.05, duration / 2))
        var seen = Set<Int>()
        var out: [CoverRequest] = []
        for fraction in [0.15, 0.5, 0.85] {
            let raw = duration * fraction
            let clamped = min(safeUpper, max(safeLower, raw))
            let percent = max(1, min(99, Int((clamped / duration * 100).rounded())))
            guard seen.insert(percent).inserted else { continue }
            out.append(CoverRequest(time: clamped, percent: percent, label: "\(percent)%"))
        }
        return out
    }

    static func coverRequests(duration: Double, covers: Bool, times: [Double]?) -> Result<[CoverRequest], ExportError> {
        guard covers else { return .success([]) }
        guard duration > 0, duration.isFinite else {
            return .failure(.make(.emptyTimeline, String(localized: "The timeline is empty.")))
        }
        guard let times, !times.isEmpty else {
            return .success(defaultCoverTimes(duration: duration))
        }
        var out: [CoverRequest] = []
        var seenTimes = Set<Int>()
        let safeLower = min(0.05, duration / 2)
        let safeUpper = max(safeLower, duration - min(0.05, duration / 2))
        for raw in times.sorted() {
            guard raw.isFinite, raw >= 0, raw <= duration else {
                return .failure(.make(.invalidCoverTime,
                    String(localized: "Cover frame time is outside the timeline.")))
            }
            let clamped = min(safeUpper, max(safeLower, raw))
            let micros = Int((clamped * 1000).rounded())
            guard seenTimes.insert(micros).inserted else { continue }
            let percent = max(1, min(99, Int((clamped / duration * 100).rounded())))
            out.append(CoverRequest(time: clamped, percent: percent, label: "\(percent)%"))
        }
        return .success(out)
    }

    static func makePlan(projectName: String, projectFingerprint: String, duration: Double,
                         presetName: String?, channels: [String]?, covers: Bool,
                         times: [Double]?, heightOverride: Int?, overwrite: Bool,
                         background: String? = nil,
                         subtitles: Bool = false, subtitleFormat: String = "srt",
                         subtitleTracks: String = "all", chapters: Bool = false,
                         existingPaths: Set<String> = [], now: Date = Date()) -> Result<Plan, ExportError> {
        guard duration > 0, duration.isFinite else {
            return .failure(.make(.emptyTimeline, String(localized: "The timeline is empty.")))
        }
        let requested = (channels == nil || channels?.isEmpty == true)
            ? defaultChannelSlugs : (channels ?? [])
        var slugs: [String] = []
        for raw in requested {
            let slug = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let profile = profile(for: slug) else {
                return .failure(.make(.invalidChannel, String(localized: "Unknown channel: \(raw)")))
            }
            guard !slugs.contains(profile.slug) else {
                return .failure(.make(.duplicateChannel,
                    String(localized: "Duplicate channel: \(profile.slug)")))
            }
            slugs.append(profile.slug)
        }
        guard !slugs.isEmpty else {
            return .failure(.make(.invalidChannel, String(localized: "Select at least one channel.")))
        }
        let coverPlan: [CoverRequest]
        switch VideoChannelExportCore.coverRequests(duration: duration, covers: covers, times: times) {
        case .success(let value): coverPlan = value
        case .failure(let error): return .failure(error)
        }
        var sidecars: [SidecarRequest] = []
        if subtitles {
            let format = subtitleFormat.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard ["srt", "vtt", "ass"].contains(format) else {
                return .failure(.make(.invalidSubtitleOption,
                    String(localized: "Subtitle format must be srt, vtt or ass.")))
            }
            let tracks = subtitleTracks.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard ["all", "bilingual"].contains(tracks) else {
                return .failure(.make(.invalidSubtitleOption,
                    String(localized: "Subtitle tracks must be all or bilingual.")))
            }
            sidecars.append(SidecarRequest(
                kind: "subtitles", format: format, tracks: tracks,
                relativePath: "sidecars/subtitles.\(format)"))
        }
        if chapters {
            sidecars.append(SidecarRequest(
                kind: "chapters", format: "txt", tracks: nil,
                relativePath: "sidecars/chapters.txt"))
        }
        let cleanedName = sanitizedComponent(projectName, fallback: "video")
        let folder = "ChannelExports/\(cleanedName)-\(timestampString(now))"
        let variants: [ChannelVariant] = slugs.compactMap { slug in
            guard let profile = profile(for: slug) else { return nil }
            let size = targetSize(profile: profile, heightOverride: heightOverride)
            let base = "\(slug)/\(cleanedName)-\(slug)"
            let coversForChannel = coverPlan.map { request -> String in
                "\(slug)/cover-\(request.label).png"
            }
            return ChannelVariant(
                channelSlug: slug, displayName: profile.displayName,
                width: size.width, height: size.height,
                frameRate: 30, background: background, fit: profile.fit,
                outputRelativePath: "\(base).mp4",
                coverRelativePaths: coversForChannel)
        }
        let manifestRelative = "\(folder)/manifest.json"
        if !overwrite {
            var plannedPaths: [String] = sidecars.map(\.relativePath)
            for variant in variants {
                plannedPaths.append(variant.outputRelativePath)
                plannedPaths.append(contentsOf: variant.coverRelativePaths)
            }
            for relative in plannedPaths {
                let full = "\(folder)/\(relative)"
                if existingPaths.contains(full) || existingPaths.contains(relative) {
                    return .failure(.make(.outputExists,
                        String(localized: "Output already exists: \(full)")))
                }
            }
            if existingPaths.contains(manifestRelative) {
                return .failure(.make(.outputExists,
                    String(localized: "Output already exists: \(manifestRelative)")))
            }
        }
        let plan = Plan(folderRelativePath: folder, manifestRelativePath: manifestRelative,
                        projectName: cleanedName, projectFingerprint: projectFingerprint,
                        duration: duration, presetName: presetName,
                        heightOverride: heightOverride, overwrite: overwrite,
                        channels: variants, covers: coverPlan, sidecars: sidecars)
        return .success(plan)
    }

    static func manifestStatus(records: [ManifestRecord], cancelled: Bool,
                               sidecars: [SidecarRecord]? = nil) -> String {
        if cancelled { return "cancelled" }
        let recordsDone = !records.isEmpty && records.allSatisfy({ $0.status == "done" })
        let sides = sidecars ?? []
        let sidesDone = sides.allSatisfy { $0.status == "done" || $0.status == "skipped" }
        if recordsDone && sidesDone { return "done" }
        if records.isEmpty && !sides.isEmpty && sidesDone { return "done" }
        return "failed"
    }

    static func encode(_ manifest: Manifest) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(manifest)
    }

    static func decode(_ data: Data) -> Result<Manifest, ExportError> {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        do {
            let manifest = try decoder.decode(Manifest.self, from: data)
            guard manifest.schema == schema else {
                return .failure(.make(.invalidInput, "Unsupported channel export manifest schema."))
            }
            return .success(manifest)
        } catch {
            return .failure(.make(.invalidInput, "Channel export manifest could not be decoded."))
        }
    }
}

// v0.9.36 V-08：手写 Manifest Codable，新增 sidecars Optional 用 decodeIfPresent，
// 旧 manifest 缺键仍可解码；成员逐一编码保持 dateSeconds 策略。
extension VideoChannelExportCore.Manifest: Codable {
    private enum CodingKeys: String, CodingKey {
        case schema, projectName, projectFingerprint, sourcePath, canvasWidth, canvasHeight
        case frameRate, duration, presetName, startedAt, finishedAt, status, records
        case estimatedOutputs, projectChangedDuringRun, cancelled, sidecars
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decodeIfPresent(String.self, forKey: .schema)
            ?? VideoChannelExportCore.schema
        projectName = try c.decodeIfPresent(String.self, forKey: .projectName) ?? ""
        projectFingerprint = try c.decodeIfPresent(String.self, forKey: .projectFingerprint) ?? ""
        sourcePath = try c.decodeIfPresent(String.self, forKey: .sourcePath)
        canvasWidth = try c.decodeIfPresent(Int.self, forKey: .canvasWidth)
        canvasHeight = try c.decodeIfPresent(Int.self, forKey: .canvasHeight)
        frameRate = try c.decodeIfPresent(Int.self, forKey: .frameRate) ?? 30
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        presetName = try c.decodeIfPresent(String.self, forKey: .presetName)
        startedAt = try c.decodeIfPresent(Date.self, forKey: .startedAt) ?? Date()
        finishedAt = try c.decodeIfPresent(Date.self, forKey: .finishedAt)
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "failed"
        records = try c.decodeIfPresent([VideoChannelExportCore.ManifestRecord].self, forKey: .records) ?? []
        estimatedOutputs = try c.decodeIfPresent(Int.self, forKey: .estimatedOutputs) ?? 0
        projectChangedDuringRun = try c.decodeIfPresent(
            Bool.self, forKey: .projectChangedDuringRun) ?? false
        cancelled = try c.decodeIfPresent(Bool.self, forKey: .cancelled) ?? false
        sidecars = try c.decodeIfPresent([VideoChannelExportCore.SidecarRecord].self, forKey: .sidecars)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schema, forKey: .schema)
        try c.encode(projectName, forKey: .projectName)
        try c.encode(projectFingerprint, forKey: .projectFingerprint)
        try c.encodeIfPresent(sourcePath, forKey: .sourcePath)
        try c.encodeIfPresent(canvasWidth, forKey: .canvasWidth)
        try c.encodeIfPresent(canvasHeight, forKey: .canvasHeight)
        try c.encode(frameRate, forKey: .frameRate)
        try c.encode(duration, forKey: .duration)
        try c.encodeIfPresent(presetName, forKey: .presetName)
        try c.encode(startedAt, forKey: .startedAt)
        try c.encodeIfPresent(finishedAt, forKey: .finishedAt)
        try c.encode(status, forKey: .status)
        try c.encode(records, forKey: .records)
        try c.encode(estimatedOutputs, forKey: .estimatedOutputs)
        try c.encode(projectChangedDuringRun, forKey: .projectChangedDuringRun)
        try c.encode(cancelled, forKey: .cancelled)
        try c.encodeIfPresent(sidecars, forKey: .sidecars)
    }
}
