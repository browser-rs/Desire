import Foundation

/// 时间线逐片段转写的时间换算（v0.8.96 件 5，纯逻辑进 tests/run.sh）。
///
/// 转写结果是**片段文件内**的时间；落到时间线要按「片段起点 + 源内入点 ÷ 速度」
/// 换算，片段范围外的条目丢弃。速度 ≠ 1 时时间按倍率缩放。
nonisolated enum SubtitleTiming {
    static func offset(_ cues: [SubtitleCore.Cue],
                       clipStart: Double,
                       sourceStart: Double,
                       duration: Double,
                       speed: Double) -> [SubtitleCore.Cue] {
        guard duration > 0 else { return [] }
        let rate = speed.isFinite && speed > 0 ? speed : 1
        let clipEnd = clipStart + duration
        var out: [SubtitleCore.Cue] = []
        for cue in cues {
            guard cue.start.isFinite, cue.end.isFinite else { continue }
            var start = clipStart + (cue.start - sourceStart) / rate
            var end = clipStart + (cue.end - sourceStart) / rate
            // 超出片段的部分裁掉；整条在片段外就丢弃。
            start = max(start, clipStart)
            end = min(end, clipEnd)
            guard end > start + 0.01 else { continue }
            out.append(SubtitleCore.Cue(start: start, end: end, text: cue.text))
        }
        return out
    }
}
