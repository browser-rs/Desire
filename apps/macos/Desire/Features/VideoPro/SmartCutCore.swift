import Foundation

/// 智能剪辑的计划层（v0.9.3 件 5-1）：把"说话区间"变成"保留 / 删除区间"。
///
/// 输入是**时间线时间**（调用方负责把转写片段按片段起点 / 源内入点 / 速度
/// 映射到时间线，复用 `SubtitleTiming.offset`）。纯逻辑、Foundation-only，
/// 进 `tests/run.sh`；应用层（split + ripple，一个 undo 步）在 TimelineCore /
/// VideoEditorStore。
///
/// 语义：
/// - 说话区间先按 `mergeGap` 合并（短停顿不切），再向两侧扩 `leadIn`/`leadOut`；
/// - 短于 `minKeep` 的保留段丢弃（噪声/语气词）；
/// - 两段之间短于 `minSilence` 的空隙**不切**（避免碎片化 jump cut）；
/// - 头/尾静音只要不短于 `minSilence` 也删除；
/// - 没有任何说话区间 = `hasSpeech == false`，调用方应报错而不是删光。
nonisolated enum SmartCutCore {
    struct Options: Equatable {
        /// 保留段前后留白（秒）。
        var leadIn: Double = 0.12
        var leadOut: Double = 0.12
        /// 最短保留段（秒）：更短的说话段视为噪声丢弃。
        var minKeep: Double = 0.4
        /// 最短删除静音（秒）：更短的空隙不切。
        var minSilence: Double = 0.35
        /// 说话区间合并阈值（秒）：间隔更短的片段视为同一句。
        var mergeGap: Double = 0.25

        init(leadIn: Double = 0.12, leadOut: Double = 0.12,
             minKeep: Double = 0.4, minSilence: Double = 0.35,
             mergeGap: Double = 0.25) {
            self.leadIn = leadIn
            self.leadOut = leadOut
            self.minKeep = minKeep
            self.minSilence = minSilence
            self.mergeGap = mergeGap
        }
    }

    struct Plan: Equatable {
        var keeps: [ClosedRange<Double>]
        var deletions: [ClosedRange<Double>]
        var hasSpeech: Bool

        var savedDuration: Double {
            deletions.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) }
        }
    }

    /// 说话区间 → 保留 / 删除区间（均裁剪到 clip 范围内）。
    static func plan(speech: [ClosedRange<Double>],
                     clip: ClosedRange<Double>,
                     options: Options = Options()) -> Plan {
        guard clip.lowerBound < clip.upperBound else {
            return Plan(keeps: [], deletions: [], hasSpeech: false)
        }
        // 1) 裁剪 + 排序 + 合并（mergeGap）。
        var ranges: [ClosedRange<Double>] = []
        for range in speech.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let lower = max(range.lowerBound, clip.lowerBound)
            let upper = min(range.upperBound, clip.upperBound)
            guard upper - lower > 0.001 else { continue }
            if let last = ranges.last, lower - last.upperBound <= options.mergeGap {
                ranges[ranges.count - 1] = last.lowerBound...max(last.upperBound, upper)
            } else {
                ranges.append(lower...upper)
            }
        }
        guard !ranges.isEmpty else {
            return Plan(keeps: [], deletions: [], hasSpeech: false)
        }
        // 2) 前后留白 + 裁回片内，再合并一次（留白可能重叠）。
        var padded: [ClosedRange<Double>] = []
        for range in ranges {
            let lower = max(range.lowerBound - options.leadIn, clip.lowerBound)
            let upper = min(range.upperBound + options.leadOut, clip.upperBound)
            if let last = padded.last, lower <= last.upperBound {
                padded[padded.count - 1] = last.lowerBound...max(last.upperBound, upper)
            } else {
                padded.append(lower...upper)
            }
        }
        // 3) 丢弃过短保留段。
        var keeps = padded.filter { $0.upperBound - $0.lowerBound >= options.minKeep }
        guard !keeps.isEmpty else {
            return Plan(keeps: [], deletions: [], hasSpeech: false)
        }
        // 4) 短于 minSilence 的空隙不切（把两段并成一段）。
        var merged: [ClosedRange<Double>] = []
        for keep in keeps {
            if let last = merged.last, keep.lowerBound - last.upperBound < options.minSilence {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, keep.upperBound)
            } else {
                merged.append(keep)
            }
        }
        keeps = merged
        // 5) 删除区间 = 片内空隙（头 / 段间 / 尾），短于 minSilence 的保留。
        var deletions: [ClosedRange<Double>] = []
        var cursor = clip.lowerBound
        for keep in keeps {
            if keep.lowerBound - cursor >= options.minSilence {
                deletions.append(cursor...keep.lowerBound)
            }
            cursor = max(cursor, keep.upperBound)
        }
        if clip.upperBound - cursor >= options.minSilence {
            deletions.append(cursor...clip.upperBound)
        }
        return Plan(keeps: keeps, deletions: deletions, hasSpeech: true)
    }
}
