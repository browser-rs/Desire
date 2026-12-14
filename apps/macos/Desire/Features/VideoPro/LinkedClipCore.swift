import Foundation

/// 联动片段的组操作纯逻辑（v0.9.23 ⑤-1）：移动 / 左裁 / 右裁按"整组共用同一
/// 位移或裁量"计算，并钳到组内最紧的约束（不越过时间线 0 点、源入点不为负、
/// 每条都不短于最小时长）。TimelineCore 负责把算出的新位置写回工程。
nonisolated enum LinkedClipCore {
    struct Member: Equatable, Sendable {
        let id: UUID
        let start: Double
        let duration: Double
        let sourceStart: Double
        let minDuration: Double
    }

    struct Plan: Equatable, Sendable {
        let id: UUID
        let start: Double
        let duration: Double
        let sourceStart: Double
    }

    /// 整组按锚点请求的新起点平移；位移钳到没有成员被推到负时间。
    static func move(members: [Member], anchorID: UUID, newStart: Double) -> [Plan]? {
        guard let anchor = members.first(where: { $0.id == anchorID }) else { return nil }
        var delta = newStart - anchor.start
        let minStart = members.map(\.start).min() ?? 0
        if minStart + delta < 0 { delta = -minStart }
        return members.map {
            Plan(id: $0.id, start: $0.start + delta,
                 duration: $0.duration, sourceStart: $0.sourceStart)
        }
    }

    /// 左缘裁切：同一位移应用到整组。正位移 = 往右裁（缩短、源入点顺延），
    /// 负位移 = 往左延伸（不能越过时间线 0 点或源入点 0）。钳到组内最紧约束。
    static func trimLeft(members: [Member], anchorID: UUID, newStart: Double) -> [Plan]? {
        guard let anchor = members.first(where: { $0.id == anchorID }),
              !members.isEmpty else { return nil }
        var delta = newStart - anchor.start
        var lower = -Double.infinity
        var upper = Double.infinity
        for member in members {
            lower = max(lower, -member.start, -member.sourceStart)
            upper = min(upper, member.duration - member.minDuration)
        }
        guard lower <= upper else { return nil }
        delta = min(max(delta, lower), upper)
        return members.map {
            Plan(id: $0.id, start: $0.start + delta, duration: $0.duration - delta,
                 sourceStart: $0.sourceStart + delta)
        }
    }

    /// 右缘裁切：同一时长增量应用到整组；不能把任何成员缩到最小时长以下。
    static func trimRight(members: [Member], anchorID: UUID, newDuration: Double) -> [Plan]? {
        guard let anchor = members.first(where: { $0.id == anchorID }),
              !members.isEmpty else { return nil }
        var delta = newDuration - anchor.duration
        var lower = -Double.infinity
        for member in members {
            lower = max(lower, member.minDuration - member.duration)
        }
        delta = max(delta, lower)
        return members.map {
            Plan(id: $0.id, start: $0.start, duration: $0.duration + delta,
                 sourceStart: $0.sourceStart)
        }
    }
}
