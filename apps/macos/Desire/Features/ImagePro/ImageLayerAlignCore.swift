import Foundation

/// 图层多选对齐/分布纯逻辑（v0.9.10 ⑥-1，Foundation-only）。
///
/// 只算 offset 增量：frame 由位图尺寸 × scale + offset 得出，旋转用 AABB
/// 近似（不改 rotation/scale）。对齐基准：选中层 ≥2 用 union bounds，单选
/// 用画布；分布按中心等距。锁定层由 Document 过滤后再传进来。
nonisolated enum ImageLayerAlignCore {
    enum Align: String, CaseIterable, Sendable {
        case left, center, right, top, middle, bottom
    }

    enum Axis: String, CaseIterable, Sendable {
        case horizontal, vertical
    }

    struct Frame: Equatable, Sendable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double
        var midX: Double { x + width / 2 }
        var midY: Double { y + height / 2 }
        var maxX: Double { x + width }
        var maxY: Double { y + height }
    }

    struct Delta: Equatable, Sendable {
        var dx: Double
        var dy: Double
    }

    static func frame(bitmapWidth: Int, bitmapHeight: Int,
                      offsetX: Double, offsetY: Double,
                      scale: Double, rotation: Double) -> Frame? {
        guard bitmapWidth > 0, bitmapHeight > 0,
              scale.isFinite, scale > 0 else { return nil }
        let width = Double(bitmapWidth) * scale
        let height = Double(bitmapHeight) * scale
        let radians = rotation * .pi / 180
        let cos = abs(Foundation.cos(radians))
        let sin = abs(Foundation.sin(radians))
        let boxWidth = width * cos + height * sin
        let boxHeight = width * sin + height * cos
        let centerX = offsetX + width / 2
        let centerY = offsetY + height / 2
        return Frame(x: centerX - boxWidth / 2, y: centerY - boxHeight / 2,
                     width: boxWidth, height: boxHeight)
    }

    static func offsets(frames: [UUID: Frame], selected: Set<UUID>,
                        canvasWidth: Double, canvasHeight: Double,
                        mode: Align) -> [UUID: Delta] {
        let chosen = frames.filter { selected.contains($0.key) }
        guard !chosen.isEmpty else { return [:] }
        let bounds: Frame
        if chosen.count >= 2 {
            let minX = chosen.values.map(\.x).min() ?? 0
            let minY = chosen.values.map(\.y).min() ?? 0
            let maxX = chosen.values.map(\.maxX).max() ?? 0
            let maxY = chosen.values.map(\.maxY).max() ?? 0
            bounds = Frame(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        } else {
            bounds = Frame(x: 0, y: 0, width: canvasWidth, height: canvasHeight)
        }
        var out: [UUID: Delta] = [:]
        for (id, frame) in chosen {
            let targetX: Double
            let targetY: Double
            switch mode {
            case .left: targetX = bounds.x
            case .center: targetX = bounds.midX - frame.width / 2
            case .right: targetX = bounds.maxX - frame.width
            default: targetX = frame.x
            }
            switch mode {
            case .top: targetY = bounds.y
            case .middle: targetY = bounds.midY - frame.height / 2
            case .bottom: targetY = bounds.maxY - frame.height
            default: targetY = frame.y
            }
            let delta = Delta(dx: (targetX - frame.x).rounded(),
                              dy: (targetY - frame.y).rounded())
            if delta != Delta(dx: 0, dy: 0) { out[id] = delta }
        }
        return out
    }

    static func distribution(frames: [UUID: Frame], selected: Set<UUID>,
                             axis: Axis) -> [UUID: Delta] {
        let chosen = frames.filter { selected.contains($0.key) }
        guard chosen.count >= 3 else { return [:] }
        let ordered = chosen.sorted {
            axis == .horizontal ? $0.value.midX < $1.value.midX
                                : $0.value.midY < $1.value.midY
        }
        let first = axis == .horizontal ? ordered.first!.value.midX : ordered.first!.value.midY
        let last = axis == .horizontal ? ordered.last!.value.midX : ordered.last!.value.midY
        let step = (last - first) / Double(ordered.count - 1)
        var out: [UUID: Delta] = [:]
        for (index, item) in ordered.enumerated() where index > 0 && index < ordered.count - 1 {
            let target = first + step * Double(index)
            let current = axis == .horizontal ? item.value.midX : item.value.midY
            let shift = (target - current).rounded()
            if shift != 0 {
                out[item.key] = axis == .horizontal
                    ? Delta(dx: shift, dy: 0) : Delta(dx: 0, dy: shift)
            }
        }
        return out
    }
}
