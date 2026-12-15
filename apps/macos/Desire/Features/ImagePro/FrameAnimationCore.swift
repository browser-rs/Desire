import Foundation

/// 逐帧动画导出（v0.9.21 ⑥-1）的纯逻辑：哪些图层算一帧、怎么排序、每帧多久、循环几次。
///
/// 帧 = **可见图层**（组不可见的成员不算）；顺序可以是自下而上（图层列表顺序）或自上而下。
/// 这里只管计划与边界，渲染与编码在 `FrameAnimationExport`。进 tests/run.sh。
nonisolated struct FrameAnimationCore {
    enum FrameOrder: String, Codable, CaseIterable, Sendable {
        /// 自下而上：图层列表顺序（底层先播）。
        case bottomUp = "bottomup"
        /// 自上而下：顶层先播。
        case topDown = "topdown"
    }

    /// 能写的动图格式（ImageIO 在本机只支持 GIF 与 APNG；动图 WebP 连目标类型都没有，
    /// 2026-12-14 实测 `CGImageDestinationCopyTypeIdentifiers` 里没有 org.webmproject.webp）。
    enum Format: String, Codable, CaseIterable, Sendable {
        case gif
        case apng

        var fileExtension: String { rawValue }
    }

    struct Plan: Equatable, Sendable {
        var layerIDs: [UUID]
        var frameDuration: Double
        /// 0 = 无限循环。
        var loop: Int
        var format: Format
        /// 逐帧延时（秒，v0.9.25 ⑥-2）；nil = 用 frameDuration 统一时长。
        var frameDelays: [Double]? = nil
    }

    enum Failure: String, Error, Equatable {
        case noVisibleLayers = "no visible layers to animate"
        case tooManyFrames = "too many frames (limit 120)"
        case invalidDuration = "frame duration must be 0.02–10 seconds"
        case invalidLoop = "loop count must be 0–1000 (0 = forever)"
        case invalidDelay = "per-frame delays must be 0.02–10 seconds and match the frame count"
    }

    static let maxFrames = 120
    static let minDuration = 0.02
    static let maxDuration = 10.0
    static let maxLoop = 1_000
    /// GIF 的延时单元是厘秒；浏览器把 < 2 当 10，这里也跟着抬到 2。
    static let minDelayCentiseconds = 2

    /// 计划：只留可见图层，按顺序排；参数逐项钳制/拒绝。
    static func plan(layers: [(id: UUID, visible: Bool)],
                     order: FrameOrder,
                     frameDuration: Double,
                     loop: Int,
                     format: Format) -> Result<Plan, Failure> {
        plan(layers: layers, order: order, frameDuration: frameDuration,
             loop: loop, format: format, frameDelays: nil)
    }

    static func plan(layers: [(id: UUID, visible: Bool)],
                     order: FrameOrder,
                     frameDuration: Double,
                     loop: Int,
                     format: Format,
                     frameDelays: [Double]?) -> Result<Plan, Failure> {
        guard frameDuration.isFinite, frameDuration >= minDuration, frameDuration <= maxDuration else {
            return .failure(.invalidDuration)
        }
        guard loop >= 0, loop <= maxLoop else {
            return .failure(.invalidLoop)
        }
        let visible = layers.filter(\.visible).map(\.id)
        guard !visible.isEmpty else { return .failure(.noVisibleLayers) }
        guard visible.count <= maxFrames else { return .failure(.tooManyFrames) }
        let ordered = order == .bottomUp ? visible : visible.reversed()
        let validatedDelays: [Double]?
        switch validateDelays(frameDelays, count: ordered.count) {
        case .success(let value): validatedDelays = value
        case .failure(let error): return .failure(error)
        }
        return .success(Plan(layerIDs: Array(ordered), frameDuration: frameDuration,
                             loop: loop, format: format, frameDelays: validatedDelays))
    }

    /// 显式帧序列计划（v0.9.24 ⑥-1）：按给定图层 id 顺序（topDown 反向），
    /// 不依赖可见性；校验参数与帧数上限与 `plan` 同口径。
    static func planExplicit(frameIDs: [UUID], order: FrameOrder, frameDuration: Double,
                             loop: Int, format: Format) -> Result<Plan, Failure> {
        planExplicit(frameIDs: frameIDs, order: order, frameDuration: frameDuration,
                     loop: loop, format: format, frameDelays: nil)
    }

    static func planExplicit(frameIDs: [UUID], order: FrameOrder, frameDuration: Double,
                             loop: Int, format: Format,
                             frameDelays: [Double]?) -> Result<Plan, Failure> {
        guard frameDuration.isFinite, frameDuration >= minDuration, frameDuration <= maxDuration else {
            return .failure(.invalidDuration)
        }
        guard loop >= 0, loop <= maxLoop else { return .failure(.invalidLoop) }
        guard !frameIDs.isEmpty else { return .failure(.noVisibleLayers) }
        guard frameIDs.count <= maxFrames else { return .failure(.tooManyFrames) }
        let ordered = order == .bottomUp ? frameIDs : frameIDs.reversed()
        let validatedDelays: [Double]?
        switch validateDelays(frameDelays, count: ordered.count) {
        case .success(let value): validatedDelays = value
        case .failure(let error): return .failure(error)
        }
        return .success(Plan(layerIDs: Array(ordered), frameDuration: frameDuration,
                             loop: loop, format: format, frameDelays: validatedDelays))
    }

    /// nil = 不启用逐帧延时；非 nil 必须长度匹配、每项有限且在 0.02…10 内（不静默钳制）。
    private static func validateDelays(_ delays: [Double]?, count: Int)
        -> Result<[Double]?, Failure> {
        guard let delays else { return .success(nil) }
        guard delays.count == count else { return .failure(.invalidDelay) }
        for value in delays {
            guard value.isFinite, value >= minDuration, value <= maxDuration else {
                return .failure(.invalidDelay)
            }
        }
        return .success(delays)
    }

    /// 一帧的延时（厘秒）：四舍五入并抬到 2 以上。
    static func delayCentiseconds(_ frameDuration: Double) -> Int {
        let clamped = min(max(frameDuration, minDuration), maxDuration)
        return max(minDelayCentiseconds, Int((clamped * 100).rounded()))
    }

    /// 逐帧延时 → GIF 厘秒数组（v0.9.25 ⑥-2）。
    static func delayCentiseconds(_ delays: [Double]) -> [Int] {
        delays.map { delayCentiseconds($0) }
    }
}
