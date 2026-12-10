import Foundation

/// 多机位纯逻辑（v0.9.11 ⑤-1，Foundation-only）。
///
/// 只管“机位 + 同步偏移 + 切换点 → 段落”，不碰 AVFoundation。拍平产出
/// 普通 `TimelineCore.Clip` 所需的段落数据；预览/导出仍走既有时间线。
nonisolated enum MulticamCore {
    struct OffsetSegment: Codable, Equatable, Sendable {
        var start: Double
        var offset: Double
    }

    struct Angle: Codable, Equatable, Identifiable, Sendable {
        var id: UUID = UUID()
        var sourcePath: String
        var label: String
        /// timeline = source + offset（秒）；负偏移允许，sourceStart 会钳到 0。
        var syncOffset: Double = 0
        /// v0.9.15 ⑤-1：长素材分段偏移；nil/空 = 继续用 syncOffset。
        var offsetSegments: [OffsetSegment]? = nil

        /// 在时间线 t 处使用的偏移：最后一个 start <= t 的段。
        func offset(at time: Double) -> Double {
            guard let segments = offsetSegments?
                .filter({ $0.start <= time && $0.start.isFinite && $0.offset.isFinite })
                .sorted(by: { $0.start < $1.start }),
                let hit = segments.last else { return syncOffset }
            return hit.offset
        }
    }

    struct Cut: Codable, Equatable, Identifiable, Sendable {
        var id: UUID = UUID()
        var start: Double
        var angleID: UUID
    }

    struct Group: Codable, Equatable, Sendable {
        var angles: [Angle] = []
        var cuts: [Cut] = []
        var frameRate: Double = 0
    }

    struct Segment: Equatable, Sendable {
        var start: Double
        var duration: Double
        var angleID: UUID
        var sourcePath: String
        var sourceStart: Double
    }

    static let maxAngles = 4
    static let minSegment = 0.1

    /// 排序/去重/首段补 0/裁掉超出时长的切点；同机位相邻段合并。
    static func normalized(_ group: Group, duration: Double) -> Group? {
        guard group.angles.count >= 2, group.angles.count <= maxAngles,
              duration > minSegment else { return nil }
        let ids = Set(group.angles.map(\.id))
        guard ids.count == group.angles.count else { return nil }

        var cuts = group.cuts
            .filter { ids.contains($0.angleID) && $0.start >= 0 && $0.start < duration }
            .sorted { $0.start < $1.start }
        // 同一时间点只保留最后一个（用户重复点同一处 = 改选机位）。
        var deduped: [Cut] = []
        for cut in cuts {
            if let last = deduped.last, abs(last.start - cut.start) < 0.001 {
                deduped[deduped.count - 1] = cut
            } else {
                deduped.append(cut)
            }
        }
        cuts = deduped
        if cuts.isEmpty || cuts[0].start > 0.001 {
            cuts.insert(Cut(start: 0, angleID: group.angles[0].id), at: 0)
        } else {
            cuts[0].start = 0
        }
        // 过短区间的切点丢掉（避免 0.01s 碎片）。
        var filtered: [Cut] = []
        for (index, cut) in cuts.enumerated() {
            let end = index + 1 < cuts.count ? cuts[index + 1].start : duration
            if index == 0 || end - cut.start >= minSegment {
                filtered.append(cut)
            }
        }
        if filtered.isEmpty { return nil }
        return Group(angles: group.angles, cuts: filtered, frameRate: group.frameRate)
    }

    static func activeAngleID(in group: Group, at time: Double) -> UUID? {
        let sorted = group.cuts.sorted { $0.start < $1.start }
        var active = group.angles.first?.id
        for cut in sorted where cut.start <= time {
            active = cut.angleID
        }
        return active
    }

    /// 在 time 处切换机位；已有切点替换，否则插入。
    @discardableResult
    static func setCut(_ group: Group, at time: Double, angleID: UUID) -> Group? {
        guard group.angles.contains(where: { $0.id == angleID }) else { return nil }
        var next = group
        let t = max(0, time)
        if let index = next.cuts.firstIndex(where: { abs($0.start - t) < 0.001 }) {
            next.cuts[index].angleID = angleID
        } else {
            next.cuts.append(Cut(start: t, angleID: angleID))
        }
        next.cuts.sort { $0.start < $1.start }
        return next
    }

    @discardableResult
    static func removeCut(_ group: Group, id: UUID) -> Group? {
        guard group.cuts.contains(where: { $0.id == id }) else { return nil }
        var next = group
        next.cuts.removeAll { $0.id == id }
        return next
    }

    /// 拍平成普通时间线段落；总时长 = duration，最后一段延伸到片尾。
    static func flatten(_ group: Group, duration: Double) -> [Segment] {
        guard let normalized = normalized(group, duration: duration) else { return [] }
        let byID = Dictionary(uniqueKeysWithValues: normalized.angles.map { ($0.id, $0) })
        var out: [Segment] = []
        for (index, cut) in normalized.cuts.enumerated() {
            let end = index + 1 < normalized.cuts.count
                ? normalized.cuts[index + 1].start : duration
            let span = end - cut.start
            guard span >= minSegment, let angle = byID[cut.angleID] else { continue }
            out.append(Segment(
                start: cut.start,
                duration: span,
                angleID: angle.id,
                sourcePath: angle.sourcePath,
                sourceStart: max(0, cut.start + angle.offset(at: cut.start))))
        }
        // 浮点累加兜底：最后一段贴到 duration。
        if var last = out.last {
            last.duration = max(minSegment, duration - last.start)
            out[out.count - 1] = last
        }
        return out
    }
}
