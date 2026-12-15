import Foundation

/// 帧序列编辑纯逻辑（v0.9.26 ⑥-1，Foundation-only，进 harness）：
/// 移动/删除/复制/单帧延时/重置延时/校验与预览计划。Document 负责把结果写进
/// 图层/撤销栈；这里不碰 UI/位图。
nonisolated enum FrameSequenceEditCore {
    static let maxFrames = 120
    static let minDelay = 0.02
    static let maxDelay = 10.0
    static let defaultDelay = 0.1

    struct Frame: Equatable, Sendable {
        var id: UUID
        var name: String
        var delay: Double?
    }

    struct PreviewStep: Equatable, Sendable {
        var id: UUID
        var delay: Double
    }

    enum Failure: String, Error, Equatable, LocalizedError {
        case noSequence = "the document has no frame sequence"
        case indexOutOfRange = "frame index out of range"
        case emptySequence = "a frame sequence needs at least one frame"
        case tooManyFrames = "a frame sequence holds at most 120 frames"
        case invalidDelay = "frame delay must be between 0.02 and 10 seconds"
        case duplicateID = "frame ids must be unique"

        var errorDescription: String? { rawValue }
    }

    static func clampedDelay(_ seconds: Double) -> Double? {
        guard seconds.isFinite else { return nil }
        return min(maxDelay, max(minDelay, seconds))
    }

    /// 把延迟数组对齐到 count：nil 用 defaultDelay 展开；长度不足补默认、过长截断。
    static func delaysAligned(_ delays: [Double]?, count: Int,
                              defaultDelay: Double = defaultDelay) -> [Double] {
        let safeDefault = clampedDelay(defaultDelay) ?? defaultDelay
        guard count > 0 else { return [] }
        if let delays {
            var out: [Double] = []
            out.reserveCapacity(count)
            for index in 0..<count {
                if index < delays.count, let clamped = clampedDelay(delays[index]) {
                    out.append(clamped)
                } else {
                    out.append(safeDefault)
                }
            }
            return out
        }
        return Array(repeating: safeDefault, count: count)
    }

    static func move(_ frames: [Frame], from: Int, to: Int) -> [Frame]? {
        guard frames.indices.contains(from), frames.indices.contains(to) else { return nil }
        guard from != to else { return frames }
        var copy = frames
        let frame = copy.remove(at: from)
        copy.insert(frame, at: to)
        return copy
    }

    static func remove(_ frames: [Frame], at: Int) -> [Frame]? {
        guard frames.indices.contains(at), frames.count > 1 else { return nil }
        var copy = frames
        copy.remove(at: at)
        return copy
    }

    static func duplicate(_ frames: [Frame], at: Int, newID: UUID = UUID()) -> [Frame]? {
        guard frames.indices.contains(at), frames.count < maxFrames else { return nil }
        var copy = frames
        var new = frames[at]
        new.id = newID
        new.name = "\(new.name) copy"
        copy.insert(new, at: at + 1)
        return copy
    }

    /// nil 延时先展开为 defaultDelay；seconds 有限则夹到 0.02…10，非有限拒绝。
    static func setDelay(_ frames: [Frame], at: Int, seconds: Double,
                         defaultDelay: Double = defaultDelay) -> [Frame]? {
        guard frames.indices.contains(at), let clamped = clampedDelay(seconds) else {
            return nil
        }
        var copy = delaysExpanded(frames, defaultDelay: defaultDelay)
        copy[at].delay = clamped
        return copy
    }

    static func delaysExpanded(_ frames: [Frame],
                               defaultDelay: Double = defaultDelay) -> [Frame] {
        let fallback = clampedDelay(defaultDelay) ?? FrameSequenceEditCore.defaultDelay
        return frames.map { frame in
            var copy = frame
            if copy.delay == nil { copy.delay = fallback }
            return copy
        }
    }

    static func resetDelays(_ frames: [Frame]) -> [Frame] {
        frames.map { frame in
            var copy = frame
            copy.delay = nil
            return copy
        }
    }

    static func validate(frames: [Frame]) -> Failure? {
        guard !frames.isEmpty else { return .emptySequence }
        guard frames.count <= maxFrames else { return .tooManyFrames }
        var seen = Set<UUID>()
        for frame in frames {
            guard seen.insert(frame.id).inserted else { return .duplicateID }
            if let delay = frame.delay {
                guard delay.isFinite, delay >= minDelay, delay <= maxDelay else {
                    return .invalidDelay
                }
            }
        }
        return nil
    }

    static func previewPlan(frames: [Frame],
                            loop: Int = 0) -> [PreviewStep] {
        _ = loop
        return frames.map { frame in
            PreviewStep(id: frame.id,
                        delay: clampedDelay(frame.delay ?? defaultDelay) ?? defaultDelay)
        }
    }

    /// 校验 Document 的 ids + optional delays 并生成可编辑帧（供快照/列表共用）。
    static func frames(ids: [UUID], names: [UUID: String],
                       delays: [Double]?) -> [Frame] {
        let aligned = delays?.isEmpty == true ? nil : delays
        return ids.enumerated().map { index, id in
            let delay: Double?
            if let aligned, aligned.indices.contains(index) { delay = aligned[index] } else { delay = nil }
            return Frame(id: id, name: names[id] ?? "Frame \(index + 1)", delay: delay)
        }
    }
}
