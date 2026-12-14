import Foundation

/// 鼠标手势自定义的纯逻辑（v0.9.24 ①-1，Foundation-only，进 harness）：
/// 轨迹规范化（l/r/u/d）、默认五式、动作词表、映射校验与冲突检查。
/// NSEvent 采样/分发在 `MouseGestureStore`。
nonisolated enum MouseGestureCore {
    /// 内置动作 id（与 `MouseGestureStore.performGesture` 的 switch 一一对应）。
    static let actions: [String] = [
        "back", "forward", "reload", "new-tab", "close-tab", "reopen-closed-tab",
        "scroll-top", "scroll-bottom", "zoom-in", "zoom-out", "zoom-reset", "copy-url",
    ]

    /// 默认五式（v0.7.13 起的行为，勿改语义）：reload 接受 lr / rl 两个轨迹。
    static let defaultMapping: [String: String] = [
        "l": "back",
        "r": "forward",
        "lr": "reload",
        "rl": "reload",
        "d": "new-tab",
        "u": "close-tab",
    ]

    static let maxTrailLength = 4

    /// 方向序列规范化：只接受 l/r/u/d；连续同向折叠；长度 1...4；非法返回 nil。
    static func normalizeTrail(_ raw: String) -> String? {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowered.isEmpty else { return nil }
        var out = ""
        for ch in lowered {
            guard ch == "l" || ch == "r" || ch == "u" || ch == "d" else { return nil }
            if out.last == ch { continue }
            out.append(ch)
            if out.count > maxTrailLength { return nil }
        }
        return out.isEmpty ? nil : out
    }

    /// 解析 HTML 显示用的箭头串（←→↑↓）。
    static func arrowLabel(_ trail: String) -> String {
        trail.map { ch -> String in
            switch ch {
            case "l": return "←"
            case "r": return "→"
            case "u": return "↑"
            case "d": return "↓"
            default: return String(ch)
            }
        }.joined()
    }

    static func isValidAction(_ action: String) -> Bool {
        actions.contains(action)
    }

    /// 校验整张映射：未知动作/非法轨迹返回错误文案（nil = 合法）。
    static func validationError(mapping: [String: String]) -> String? {
        for (trail, action) in mapping.sorted(by: { $0.key < $1.key }) {
            guard let normalized = normalizeTrail(trail), normalized == trail else {
                return "Invalid gesture trail '\(trail)' — use directions l/r/u/d (max 4)"
            }
            guard isValidAction(action) else {
                return "Unknown gesture action '\(action)'"
            }
        }
        return nil
    }

    /// 给某动作添加/替换一条轨迹（纯 UI 预检）：同样轨迹已绑定别的动作时返回错误。
    static func binding(mapping: [String: String], trail rawTrail: String, action: String)
        -> (mapping: [String: String]?, error: String?) {
        guard let trail = normalizeTrail(rawTrail) else {
            return (nil, "Drag a gesture with directions l/r/u/d (max 4)")
        }
        guard isValidAction(action) else {
            return (nil, "Unknown gesture action '\(action)'")
        }
        if let existing = mapping[trail], existing != action {
            return (nil, "Gesture \(arrowLabel(trail)) is already assigned to '\(existing)'")
        }
        var next = mapping
        next[trail] = action
        return (next, nil)
    }

    static func removing(mapping: [String: String], trail rawTrail: String) -> [String: String] {
        guard let trail = normalizeTrail(rawTrail) else { return mapping }
        var next = mapping
        next.removeValue(forKey: trail)
        return next
    }

    /// 从方向序列采样构造轨迹（与 MouseGestureStore 的 30pt 分段同一算法；供纯测试）。
    struct TrailBuilder {
        static let segmentThreshold: Double = 30
        private(set) var anchor: (x: Double, y: Double)?
        private(set) var directions: [Character] = []
        private var start: (x: Double, y: Double)?

        mutating func begin(x: Double, y: Double) {
            start = (x, y)
            anchor = (x, y)
            directions = []
        }

        mutating func move(x: Double, y: Double) {
            guard let anchor else { return }
            let dx = x - anchor.x
            let dy = y - anchor.y
            guard abs(dx) >= Self.segmentThreshold || abs(dy) >= Self.segmentThreshold else { return }
            let dir: Character = abs(dx) > abs(dy) ? (dx > 0 ? "r" : "l") : (dy > 0 ? "u" : "d")
            if directions.last != dir { directions.append(dir) }
            self.anchor = (x, y)
        }

        /// 松手：移动不够/无方向返回 nil；只保留最多 maxTrailLength 段。
        mutating func finish(x: Double, y: Double) -> String? {
            defer { anchor = nil }
            guard let start else { return nil }
            let moved = hypot(x - start.x, y - start.y)
            guard moved > Self.segmentThreshold, !directions.isEmpty else { return nil }
            return normalizeTrail(String(directions.prefix(maxTrailLength)))
        }
    }
}
