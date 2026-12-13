import Foundation

/// 视频场景检测（v0.9.20 ⑤-1，纯逻辑进 harness）：帧差分样本 → 自适应阈值
///（中位数 + k×MAD，下限可调）+ 最小间隔 → 切点与置信度。采样由命令层用
/// AVAssetImageGenerator 完成（64×36 灰度，4fps）。
nonisolated enum SceneDetectCore {
    struct Cut: Equatable, Sendable {
        let time: Double
        let confidence: Double
    }

    struct Sample: Equatable, Sendable {
        let time: Double
        let diff: Double   // 与前一采样帧的差分（0…1）
    }

    /// 切点检测。diffs 为帧间差分序列；阈值为 abs 值下限（默认 0.08），
    /// 候选点还须显著高于中位数 + sensitivity×MAD。minGap 保证切点间距。
    static func detect(_ samples: [Sample], sensitivity: Double = 3,
                       floor: Double = 0.08, minGap: Double = 0.5) -> [Cut] {
        guard samples.count >= 4 else { return [] }
        let diffs = samples.map(\.diff).sorted()
        let median = medianValue(diffs)
        let mad = medianValue(diffs.map { abs($0 - median) })
        let threshold = max(floor, median + sensitivity * mad * 1.4826)
        var candidates: [Sample] = []
        for sample in samples where sample.diff >= threshold {
            if let last = candidates.last, sample.time - last.time < minGap {
                // 保留更强的一个
                if sample.diff > last.diff { candidates[candidates.count - 1] = sample }
                continue
            }
            candidates.append(sample)
        }
        let strongest = diffs.last ?? 1
        return candidates.map { candidate in
            Cut(time: candidate.time,
                confidence: min(1, strongest > 0 ? candidate.diff / strongest : 0))
        }
    }

    /// 按切点切出片段区间（clip 内相对时间；越界/贴边丢弃）。
    static func splitRanges(cuts: [Double], start: Double, end: Double,
                            minSegment: Double = 0.4) -> [ClosedRange<Double>] {
        let sorted = cuts.filter { $0 > start + minSegment && $0 < end - minSegment }.sorted()
        var bounds = [start] + sorted + [end]
        var out: [ClosedRange<Double>] = []
        var previous = bounds.first ?? start
        for bound in bounds.dropFirst() {
            if bound - previous >= minSegment { out.append(previous...bound) }
            previous = bound
        }
        return out
    }

    private static func medianValue(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle]
            : (sorted[middle - 1] + sorted[middle]) / 2
    }
}
