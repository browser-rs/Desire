import Foundation

/// 图像工程帧序列/逐帧延时往返校验（v0.9.46 I-17，Foundation-only）。
///
/// 有效 sequence：非空、≤120、无重复、全部层存在；有效 delays：与 sequence 等长、
/// 全部有限且落在 0.02…10。sequence 无效整组丢弃；仅 delays 无效则保留顺序、
/// 延时回落默认并给警告——绝不阻塞工程/图层打开。
nonisolated enum ImageFrameRoundtripCore {
    enum Warning: String, Equatable, Sendable {
        case droppedFrames = "frames-invalid"
        case invalidDelays = "frame-delays-invalid"
    }

    struct Sanitized: Equatable, Sendable {
        var frameSequence: [UUID]?
        var frameDelays: [Double]?
        var warning: Warning?
    }

    static func sanitize(frameSequence: [UUID]?, frameDelays: [Double]?,
                         layerIDs: Set<UUID>,
                         maxFrames: Int = FrameSequenceEditCore.maxFrames,
                         minDelay: Double = FrameSequenceEditCore.minDelay,
                         maxDelay: Double = FrameSequenceEditCore.maxDelay)
        -> Sanitized {
        guard let sequence = frameSequence else {
            if frameDelays != nil {
                return Sanitized(frameSequence: nil, frameDelays: nil,
                                 warning: .invalidDelays)
            }
            return Sanitized(frameSequence: nil, frameDelays: nil, warning: nil)
        }
        guard !sequence.isEmpty,
              sequence.count <= maxFrames,
              Set(sequence).count == sequence.count,
              sequence.allSatisfy({ layerIDs.contains($0) }) else {
            return Sanitized(frameSequence: nil, frameDelays: nil,
                             warning: .droppedFrames)
        }
        guard let delays = frameDelays else {
            return Sanitized(frameSequence: sequence, frameDelays: nil, warning: nil)
        }
        let validDelays = delays.count == sequence.count
            && delays.allSatisfy { $0.isFinite && $0 >= minDelay && $0 <= maxDelay }
        if !validDelays {
            return Sanitized(frameSequence: sequence, frameDelays: nil,
                             warning: .invalidDelays)
        }
        return Sanitized(frameSequence: sequence, frameDelays: delays, warning: nil)
    }
}
