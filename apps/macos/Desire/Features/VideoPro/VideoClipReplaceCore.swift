import Foundation

/// VideoPro 片段替换素材纯逻辑（v0.9.45 V-17，Foundation-only 进 harness）。
///
/// 只校验「探针结果 + Clip + 轨道类型」，计算源跨度/保留与清除字段并生成
/// 新 Clip 值；文件探测（AVURLAsset/ImageIO）在 VideoClipReplaceService，
/// 原子提交（一次 undo）在 VideoEditorStore.replaceSource。
nonisolated enum VideoClipReplaceCore {
    static let durationToleranceSeconds = 0.001

    /// 新素材探针（Service 产生，Core 只验证/使用）。
    struct Probe: Equatable, Sendable {
        var path: String
        var duration: Double
        var hasVideo: Bool
        var hasAudio: Bool
        var isStill: Bool

        init(path: String, duration: Double, hasVideo: Bool,
             hasAudio: Bool, isStill: Bool) {
            self.path = path
            self.duration = duration
            self.hasVideo = hasVideo
            self.hasAudio = hasAudio
            self.isStill = isStill
        }
    }

    struct ReplaceRequest: Equatable, Sendable {
        var updateLabel: Bool

        init(updateLabel: Bool = false) {
            self.updateLabel = updateLabel
        }
    }

    struct Plan: Equatable, Sendable {
        var clipID: UUID
        var oldSource: URL
        var newSource: URL
        var requiredSourceSpan: Double
        var preservedFields: [String]
        var clearedFields: [String]
        var labelUpdated: Bool
        var sourceKind: String

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "clipID": clipID.uuidString,
                "oldSource": oldSource.path,
                "newSource": newSource.path,
                "requiredSourceSpan": requiredSourceSpan,
                "preserved": preservedFields,
                "cleared": clearedFields,
                "sourceKind": sourceKind,
                "labelUpdated": labelUpdated,
            ]
        }
    }

    enum Failure: String, Error, Equatable, Sendable, CaseIterable {
        case invalidInput = "invalid-input"
        case noSession = "no-session"
        case clipNotFound = "clip-not-found"
        case unsupportedClip = "unsupported-clip"
        case sourceMissing = "source-missing"
        case sourceUnreadable = "source-unreadable"
        case notMedia = "not-media"
        case kindMismatch = "kind-mismatch"
        case sourceTooShort = "source-too-short"
        case sameSource = "same-source"
        case confirmRequired = "confirm-required"
        case commitFailed = "commit-failed"
    }

    /// 源派生字段：换源后失去意义，必须清空并回执。
    static let clearedFieldNames = ["reversed", "deflicker"]

    /// 保留字段清单（顺序稳定）。`sourceStart` 只在非静帧新源且原片段非静帧时
    /// 保留；`label` 只在未按新文件名更新时保留。
    static func preservedFields(for clip: TimelineCore.Clip,
                                sourceKind: String,
                                labelUpdated: Bool) -> [String] {
        var fields = ["id", "start", "duration"]
        if sourceKind != "image", !clip.still {
            fields.append("sourceStart")
        }
        fields += [
            "speed", "speedRampTo", "volume", "fadeIn", "fadeOut",
            "volumeEnvelope", "quarterTurns", "audioFX", "colorGrade",
            "keyframes", "mask", "chromaKey", "blend", "fit", "flipH",
            "flipV", "crop", "incomingTransition", "linkID", "normalizeDBFS",
            "loudnessTarget", "ducking", "titleStyle",
        ]
        if !labelUpdated {
            fields.append("label")
        }
        return fields
    }

    /// ~ 展开 + 标准化的绝对路径（空/含 NUL 返回 nil）。
    static func normalizedPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\u{0}") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let standardized = URL(fileURLWithPath: expanded).standardizedFileURL.path
        return standardized.isEmpty ? nil : standardized
    }

    static func sameSource(oldURL: URL, newPath: String) -> Bool {
        guard let normalized = normalizedPath(newPath) else { return false }
        return normalized == oldURL.standardizedFileURL.path
    }

    /// 新文件名（去扩展名）；空串表示保留原 label。
    static func derivedLabel(for url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 片段需要新源覆盖的源内跨度：`sourceStart + duration × effectiveAverageSpeed`。
    /// 静帧片段 `sourceStart` 无意义（按 0 起算）；不整段解码，只读 Clip 数值。
    static func requiredSourceSpan(for clip: TimelineCore.Clip) -> Double {
        let start = clip.still ? 0 : max(0, clip.sourceStart)
        let duration = max(0, clip.duration)
        return start + duration * clip.effectiveAverageSpeed
    }

    static func sourceKind(for probe: Probe) -> String {
        if probe.isStill { return "image" }
        return probe.hasVideo ? "video" : "audio"
    }

    static func replace(clip: TimelineCore.Clip,
                        trackKind: TimelineCore.TrackKind,
                        probe: Probe,
                        updateLabel: Bool = false) -> Result<Plan, Failure> {
        replace(clip: clip, trackKind: trackKind, probe: probe,
                request: ReplaceRequest(updateLabel: updateLabel))
    }

    /// 纯校验/计划（零副作用）：失败不产出 Plan，调用方零写。
    static func replace(clip: TimelineCore.Clip,
                        trackKind: TimelineCore.TrackKind,
                        probe: Probe,
                        request: ReplaceRequest) -> Result<Plan, Failure> {
        guard trackKind != .text else { return .failure(.unsupportedClip) }
        guard let oldURL = clip.sourceURL, !oldURL.path.isEmpty, clip.text == nil else {
            return .failure(.unsupportedClip)
        }
        guard clip.sourceStart.isFinite, clip.sourceStart >= 0,
              clip.duration.isFinite, clip.duration > 0 else {
            return .failure(.invalidInput)
        }
        guard let normalizedNewPath = normalizedPath(probe.path) else {
            return .failure(.invalidInput)
        }
        guard probe.duration.isFinite else { return .failure(.sourceUnreadable) }
        if !probe.isStill {
            guard probe.duration > 0 else { return .failure(.sourceUnreadable) }
        }

        switch trackKind {
        case .text:
            return .failure(.unsupportedClip)
        case .video:
            guard probe.hasVideo || probe.isStill else { return .failure(.kindMismatch) }
        case .audio:
            guard probe.hasAudio else { return .failure(.kindMismatch) }
        }

        let oldPath = oldURL.standardizedFileURL.path
        guard normalizedNewPath != oldPath else { return .failure(.sameSource) }

        let span = requiredSourceSpan(for: clip)
        if !probe.isStill, span > probe.duration + durationToleranceSeconds {
            return .failure(.sourceTooShort)
        }

        let newURL = URL(fileURLWithPath: normalizedNewPath)
        let kind = sourceKind(for: probe)
        let derived = derivedLabel(for: newURL)
        let labelUpdated = request.updateLabel && !derived.isEmpty
        let preserved = preservedFields(for: clip, sourceKind: kind,
                                        labelUpdated: labelUpdated)
        return .success(Plan(
            clipID: clip.id,
            oldSource: URL(fileURLWithPath: oldPath),
            newSource: newURL,
            requiredSourceSpan: span,
            preservedFields: preserved,
            clearedFields: clearedFieldNames,
            labelUpdated: labelUpdated,
            sourceKind: kind))
    }

    /// 应用计划到 Clip 值：只改 sourceURL / isStill（图像）/ sourceStart（图像）/ 
    /// reversed / deflicker / label（可选），其余字段逐项保持不变。
    static func apply(clip: TimelineCore.Clip, plan: Plan) -> TimelineCore.Clip {
        var updated = clip
        updated.sourceURL = plan.newSource
        if plan.sourceKind == "image" {
            updated.isStill = true
            updated.sourceStart = 0
        } else if clip.still {
            updated.isStill = nil
            updated.sourceStart = 0
        }
        updated.reversed = nil
        updated.deflicker = nil
        if plan.labelUpdated {
            let derived = derivedLabel(for: plan.newSource)
            if !derived.isEmpty {
                updated.label = derived
            }
        }
        return updated
    }
}
