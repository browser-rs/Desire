import Foundation

/// 动图导入为帧序列的纯逻辑（v0.9.24 ⑥-1，Foundation-only，进 harness）：
/// 帧数上限（与帧动画导出同为 120）、统一帧间隔取源延时众数、帧名生成。
/// 解码在 `ImageTransforms.animatedFrames`；文档/导出在 ImagePro Store。
nonisolated enum AnimatedFrameImportCore {
    static let maxFrames = FrameAnimationCore.maxFrames
    static let minDuration = FrameAnimationCore.minDuration
    static let maxDuration = FrameAnimationCore.maxDuration

    enum Failure: String, Error, Equatable {
        case empty = "the image has no frames"
        case tooManyFrames = "animated image has more than 120 frames"
    }

    struct Plan: Equatable, Sendable {
        let frameCount: Int
        let frameDuration: Double
        let names: [String]
        /// 逐帧延时（秒）；全相同/无效/数量不符 = nil（回退 frameDuration 统一档）。
        let frameDelays: [Double]?
    }

    /// 源延时（秒）→ 统一帧间隔：取最常见值（按 0.01s 取整统计；并列取较小值），
    /// 钳到 0.02…10；全缺失/非法 = 0.1。
    static func modalDelay(_ delays: [Double]) -> Double {
        let valid = delays.filter { $0.isFinite && $0 > 0 }.map { min(10, max(0.02, $0)) }
        guard !valid.isEmpty else { return 0.1 }
        var counts: [Int: Int] = [:]
        for value in valid {
            let centis = max(2, Int((value * 100).rounded()))
            counts[centis, default: 0] += 1
        }
        let best = counts.sorted { a, b in
            a.value != b.value ? a.value > b.value : a.key < b.key
        }.first
        let centis = best?.key ?? 10
        return min(maxDuration, max(minDuration, Double(centis) / 100))
    }

    /// 逐帧延时校验（v0.9.25 ⑥-2）：数量必须匹配、每项有限且 >0（夹取 0.02…10）；
    /// 所有帧延时相同（容差 1ms）→ nil，走统一档。
    static func perFrameDelays(_ delays: [Double], count: Int) -> [Double]? {
        guard count > 0, delays.count == count else { return nil }
        var clamped: [Double] = []
        clamped.reserveCapacity(count)
        for value in delays {
            guard value.isFinite, value > 0 else { return nil }
            clamped.append(min(maxDuration, max(minDuration, value)))
        }
        guard let first = clamped.first else { return nil }
        if clamped.allSatisfy({ abs($0 - first) < 0.001 }) { return nil }
        return clamped
    }

    static func plan(frameCount: Int, delays: [Double],
                     sourceName: String = "") -> Result<Plan, Failure> {
        guard frameCount > 0 else { return .failure(.empty) }
        guard frameCount <= maxFrames else { return .failure(.tooManyFrames) }
        let names = (0..<frameCount).map { "Frame \($0 + 1)" }
        return .success(Plan(frameCount: frameCount,
                             frameDuration: modalDelay(delays), names: names,
                             frameDelays: perFrameDelays(delays, count: frameCount)))
    }
}
