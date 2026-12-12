import Foundation

/// 图层专业滤镜栈（v0.9.19 ⑥-1，纯逻辑进 harness）。
///
/// 每个图层可以挂多条专业滤镜，**顺序即应用顺序**（数组下标 0 先作用）；
/// 每条带独立参数与 `enabled` 开关。旧工程只有单条 `proFilter` 键，
/// 解码时折成长度 1 的栈（见 `ImageEditorProject.LayerRecord.init(from:)`）。
nonisolated enum FilterStackCore {
    /// 栈长上限（渲染耗时可控）。
    static let maxDepth = 8
    /// 同类滤镜上限：两条同种滤镜已能表达"更强/两级"的常见需求。
    static let maxPerKind = 2

    /// 追加一条；栈满或同类超限返回 nil。参数在入栈时钳制。
    static func add(_ filter: ImageProFilter,
                    to stack: [ImageProFilter]) -> [ImageProFilter]? {
        guard stack.count < maxDepth else { return nil }
        guard stack.filter({ $0.kind == filter.kind }).count < maxPerKind else { return nil }
        var next = filter
        let range = next.kind.radiusRange
        next.radius = min(max(next.radius, range.lowerBound), range.upperBound)
        next.intensity = min(max(next.intensity, 0), 1)
        next.angle = min(max(next.angle, -360), 360)
        return stack + [next]
    }

    static func remove(at index: Int, from stack: [ImageProFilter]) -> [ImageProFilter]? {
        guard stack.indices.contains(index) else { return nil }
        var next = stack
        next.remove(at: index)
        return next
    }

    /// 把 `from` 位置的滤镜移到 `to`（目标下标按**当前**数组计，越界钳到边界）。
    static func move(from: Int, to: Int, in stack: [ImageProFilter]) -> [ImageProFilter]? {
        guard stack.indices.contains(from), !stack.isEmpty else { return nil }
        let target = min(max(to, 0), stack.count - 1)
        guard target != from else { return nil }
        var next = stack
        let item = next.remove(at: from)
        next.insert(item, at: min(target, next.count))
        return next
    }

    static func toggle(at index: Int, in stack: [ImageProFilter]) -> [ImageProFilter]? {
        guard stack.indices.contains(index) else { return nil }
        var next = stack
        next[index].enabled.toggle()
        return next
    }

    static func setEnabled(_ enabled: Bool, at index: Int,
                           in stack: [ImageProFilter]) -> [ImageProFilter]? {
        guard stack.indices.contains(index) else { return nil }
        var next = stack
        next[index].enabled = enabled
        return next
    }

    /// 渲染顺序 = 数组顺序，跳过关掉的层。
    static func applied(_ stack: [ImageProFilter]?) -> [ImageProFilter] {
        Array((stack ?? []).prefix(maxDepth).filter(\.enabled))
    }

    /// 旧单值字段 → 长度 1 的栈（nil 保持 nil）。
    static func stack(legacy: ImageProFilter?) -> [ImageProFilter]? {
        legacy.map { [$0] }
    }
}
