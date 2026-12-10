import Foundation

/// 关键帧曲线编辑的纯逻辑（v0.9.13 ⑤-1，Foundation-only）。
///
/// 只做分组/相对时间复制粘贴/吸附/值域钳制；渲染仍走
/// `TimelineCore.Keyframe.value(in:property:at:defaultValue:)`，不新增曲线类型。
nonisolated enum KeyframeCurveCore {
    struct ClipboardPoint: Codable, Equatable, Sendable {
        var relativeTime: Double
        var value: Double
        var easing: TimelineCore.Keyframe.Easing
    }

    struct Clipboard: Codable, Equatable, Sendable {
        var property: TimelineCore.Keyframe.Property
        var points: [ClipboardPoint]
    }

    static func points(from keyframes: [TimelineCore.Keyframe],
                       property: TimelineCore.Keyframe.Property) -> [TimelineCore.Keyframe] {
        keyframes.filter { $0.property == property }
            .sorted { $0.time < $1.time }
    }

    /// 复制一个属性的全部关键帧；时间以最早一帧为 0。
    static func clipboard(from keyframes: [TimelineCore.Keyframe],
                          property: TimelineCore.Keyframe.Property) -> Clipboard? {
        let frames = points(from: keyframes, property: property)
        guard let first = frames.first else { return nil }
        return Clipboard(
            property: property,
            points: frames.map {
                ClipboardPoint(relativeTime: $0.time - first.time,
                               value: $0.value, easing: $0.easing)
            })
    }

    /// 粘贴到片段的 `time` 起点；同属性同时间覆盖，最多 500 帧。
    static func pasted(_ clipboard: Clipboard,
                       at time: Double,
                       into existing: [TimelineCore.Keyframe]) -> [TimelineCore.Keyframe] {
        var result = existing
        for point in clipboard.points {
            let target = max(0, time + point.relativeTime)
            result.removeAll {
                $0.property == clipboard.property
                    && abs($0.time - target) < 1e-4
            }
            result.append(TimelineCore.Keyframe(
                time: target,
                property: clipboard.property,
                value: clipboard.property.clamped(point.value),
                easing: point.easing))
        }
        result.sort { $0.time < $1.time }
        if result.count > 500 {
            result.removeFirst(result.count - 500)
        }
        return result
    }

    /// 拖拽吸附：按帧/秒网格取整；grid <= 0 原样返回。
    static func snapped(_ time: Double, grid: Double) -> Double {
        guard grid > 0, time.isFinite else { return max(0, time) }
        return max(0, (time / grid).rounded() * grid)
    }

    static func moved(_ keyframe: TimelineCore.Keyframe,
                      to time: Double,
                      value: Double,
                      grid: Double = 0) -> TimelineCore.Keyframe {
        var next = keyframe
        next.time = snapped(time, grid: grid)
        next.value = keyframe.property.clamped(value)
        return next
    }

    /// 曲线视图用：同值相邻帧可画平线（仅展示提示，不改变求值）。
    static func isFlat(_ points: [TimelineCore.Keyframe]) -> Bool {
        guard let first = points.first else { return true }
        return points.allSatisfy { abs($0.value - first.value) < 1e-9 }
    }
}
