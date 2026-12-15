import Foundation

/// 视频片段导出 GIF / APNG 的纯逻辑（v0.9.25 ⑤-1，Foundation-only，进 harness）：
/// 范围夹取、帧率/宽度/循环校验、帧数上限、取帧时间点与输出尺寸。
/// 渲染与编码在 `VideoAnimationExporter`。
nonisolated struct VideoAnimationExportCore {
    enum Format: String, Codable, CaseIterable, Sendable {
        case gif
        case apng

        /// GIF 是 `.gif`；APNG 是 PNG 容器，沿用 ImagePro 的落盘约定用 `.png`。
        var fileExtension: String { self == .gif ? "gif" : "png" }
        var label: String { self == .gif ? "GIF" : "APNG" }
        var contentType: String { self == .gif ? "com.compuserve.gif" : "public.png" }
    }

    struct Plan: Equatable, Sendable {
        let format: Format
        let start: Double
        let end: Double
        let fps: Double
        let maxWidth: Int
        let loop: Int
        let frameCount: Int
        let frameDelay: Double
    }

    struct Size: Equatable, Sendable {
        let width: Int
        let height: Int
    }

    enum Failure: String, Error, Equatable, LocalizedError {
        case emptyTimeline = "the timeline is empty"
        case invalidRange = "range needs start < end inside the timeline"
        case exceedsDurationLimit = "range is longer than 30 seconds"
        case invalidFPS = "fps must be between 5 and 30"
        case invalidWidth = "width must be 320, 480, 640 or 960"
        case tooManyFrames = "too many frames (limit 360)"
        case invalidLoop = "loop count must be 0–1000 (0 = forever)"

        var errorDescription: String? { rawValue }
    }

    static let minFPS = 5.0
    static let maxFPS = 30.0
    static let defaultFPS = 12.0
    static let allowedWidths = [320, 480, 640, 960]
    static let defaultWidth = 640
    static let maxDuration = 30.0
    static let maxFrames = 360
    static let maxLoop = 1_000
    static let minDelayCentiseconds = 2

    /// 计划：范围夹到 [0, duration]；超时长/越界参数**拒绝而不静默截断**。
    static func plan(rangeStart: Double?, rangeEnd: Double?,
                     timelineDuration: Double,
                     fps: Double = defaultFPS,
                     maxWidth: Int = defaultWidth,
                     loop: Int = 0,
                     format: Format) -> Result<Plan, Failure> {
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
        guard fps.isFinite, fps >= minFPS, fps <= maxFPS else { return .failure(.invalidFPS) }
        guard allowedWidths.contains(maxWidth) else { return .failure(.invalidWidth) }
        guard loop >= 0, loop <= maxLoop else { return .failure(.invalidLoop) }
        let frames = max(1, Int((span * fps - 1e-9).rounded(.up)))
        guard frames <= maxFrames else { return .failure(.tooManyFrames) }
        return .success(Plan(format: format, start: start, end: end, fps: fps,
                             maxWidth: maxWidth, loop: loop, frameCount: frames,
                             frameDelay: 1.0 / fps))
    }

    /// 取帧时间点（秒）：按 fps 均匀、含首帧不含尾帧。
    static func frameIndices(plan: Plan) -> [Double] {
        guard plan.frameCount > 0, plan.fps > 0 else { return [] }
        return (0..<plan.frameCount).map { plan.start + Double($0) / plan.fps }
    }

    /// 单帧延时的 GIF 厘秒表示（下限 2：浏览器把 <2 当 10）。
    static func delayCentiseconds(_ frameDelay: Double) -> Int {
        guard frameDelay.isFinite else { return minDelayCentiseconds }
        return max(minDelayCentiseconds, Int((frameDelay * 100).rounded()))
    }

    /// 归一化到目标宽度：只缩不放；高度按比例取整、至少 1 px。
    static func scaledSize(width: Int, height: Int, maxWidth: Int) -> Size {
        guard width > 0, height > 0 else { return Size(width: max(1, maxWidth), height: 1) }
        guard width > maxWidth, maxWidth > 0 else { return Size(width: width, height: height) }
        let scaledHeight = max(1, Int((Double(height) * Double(maxWidth) / Double(width)).rounded()))
        return Size(width: maxWidth, height: scaledHeight)
    }
}
