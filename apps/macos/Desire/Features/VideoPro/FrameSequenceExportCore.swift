import Foundation

/// 视频时间线 → PNG/JPEG 帧序列的纯逻辑（v0.9.26 ⑤-1，Foundation-only，进 harness）：
/// 计划/范围夹取/帧率/宽度/帧数上限、帧时间点、文件名与目标目录校验。
nonisolated struct FrameSequenceExportCore {
    enum Format: String, Codable, CaseIterable, Sendable {
        case png
        case jpg

        var fileExtension: String { rawValue }
        var label: String { self == .png ? "PNG" : "JPEG" }
        var contentType: String { self == .png ? "public.png" : "public.jpeg" }
    }

    enum MaxWidth: String, Codable, CaseIterable, Sendable {
        case source
        case w320 = "320"
        case w480 = "480"
        case w640 = "640"
        case w960 = "960"
        case w1280 = "1280"
        case w1920 = "1920"

        var pixelWidth: Int? {
            switch self {
            case .source: return nil
            case .w320: return 320
            case .w480: return 480
            case .w640: return 640
            case .w960: return 960
            case .w1280: return 1280
            case .w1920: return 1920
            }
        }

        init?(rawOrInt raw: String) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if trimmed == "source" || trimmed.isEmpty {
                self = .source
            } else if let parsed = MaxWidth(rawValue: trimmed) {
                self = parsed
            } else {
                return nil
            }
        }
    }

    struct Plan: Equatable, Sendable {
        let format: Format
        let start: Double
        let end: Double
        let fps: Double
        let maxWidth: MaxWidth
        let quality: Double
        let frameCount: Int
    }

    struct Size: Equatable, Sendable {
        let width: Int
        let height: Int
    }

    enum Failure: String, Error, Equatable, LocalizedError {
        case emptyTimeline = "the timeline is empty"
        case invalidRange = "range needs start < end inside the timeline"
        case exceedsDurationLimit = "range is longer than 120 seconds"
        case invalidFPS = "fps must be between 1 and 60"
        case tooManyFrames = "too many frames (limit 1800)"
        case destinationNotDirectory = "destination exists and is not a directory"
        case destinationNotEmpty = "destination directory must be empty"

        var errorDescription: String? { rawValue }
    }

    static let minFPS = 1.0
    static let maxFPS = 60.0
    static let defaultFPS = 12.0
    static let maxDuration = 120.0
    static let maxFrames = 1800
    static let minQuality = 0.5
    static let maxQuality = 1.0
    static let defaultQuality = 0.9
    static let maxPrefixLength = 64

    static func clampQuality(_ raw: Double?) -> Double {
        guard let raw, raw.isFinite else { return defaultQuality }
        return min(maxQuality, max(minQuality, raw))
    }

    static func plan(rangeStart: Double?, rangeEnd: Double?, timelineDuration: Double,
                     fps: Double = defaultFPS, maxWidth: MaxWidth = .source,
                     format: Format = .png, quality: Double? = nil) -> Result<Plan, Failure> {
        guard timelineDuration.isFinite, timelineDuration > 0.01 else {
            return .failure(.emptyTimeline)
        }
        let rawStart = rangeStart ?? 0
        let rawEnd = rangeEnd ?? timelineDuration
        guard rawStart.isFinite, rawEnd.isFinite else { return .failure(.invalidRange) }
        let start = min(timelineDuration, max(0, rawStart))
        let end = min(timelineDuration, max(0, rawEnd))
        guard end > start + 0.001 else { return .failure(.invalidRange) }
        let span = end - start
        guard span <= maxDuration + 1e-6 else { return .failure(.exceedsDurationLimit) }
        guard fps.isFinite, fps >= minFPS, fps <= maxFPS else {
            return .failure(.invalidFPS)
        }
        let frames = max(1, Int((span * fps - 1e-9).rounded(.up)))
        guard frames <= maxFrames else { return .failure(.tooManyFrames) }
        return .success(Plan(format: format, start: start, end: end, fps: fps,
                             maxWidth: maxWidth, quality: clampQuality(quality),
                             frameCount: frames))
    }

    /// 取帧时间点：含首帧不含尾帧。
    static func frameTimes(plan: Plan) -> [Double] {
        guard plan.frameCount > 0, plan.fps > 0 else { return [] }
        return (0..<plan.frameCount).map { plan.start + Double($0) / plan.fps }
    }

    static func sanitizePrefix(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let scalars = raw.unicodeScalars.filter { allowed.contains($0) }
        var cleaned = String(String.UnicodeScalarView(scalars))
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        if cleaned.isEmpty { cleaned = "frame" }
        return String(cleaned.prefix(maxPrefixLength))
    }

    /// 1-based 文件名：prefix_00001.png / prefix_00001.jpg。
    static func fileName(prefix: String, index: Int, format: Format) -> String {
        let safe = sanitizePrefix(prefix)
        let number = max(1, index)
        return String(format: "%@_%05d.%@", safe, number, format.fileExtension)
    }

    /// nil = 可写；否则给出拒绝原因。
    static func validateDestination(exists: Bool, isDirectory: Bool,
                                    entries: Int) -> Failure? {
        guard exists else { return nil }
        guard isDirectory else { return .destinationNotDirectory }
        guard entries == 0 else { return .destinationNotEmpty }
        return nil
    }

    /// 归一化到目标宽度：只缩不放；高度按比例取整、至少 1px。
    static func scaledSize(width: Int, height: Int, maxWidth: MaxWidth) -> Size {
        guard width > 0, height > 0 else { return Size(width: 1, height: 1) }
        guard let limit = maxWidth.pixelWidth, width > limit else {
            return Size(width: width, height: height)
        }
        let scaledHeight = max(1, Int((Double(height) * Double(limit) / Double(width)).rounded()))
        return Size(width: limit, height: scaledHeight)
    }
}
