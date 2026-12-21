import Foundation

/// 时间线导出范围纯逻辑（v0.9.46 V-18，Foundation-only）。
///
/// 范围是时间线绝对秒；两端都有效且差值 ≥ `minRangeSeconds` 才算生效。
/// 缺一端、超界、过短一律按"未设范围/全片导出"处理（只读旧工程/坏数据不阻塞）。
/// 标记 In/Out 时与另一端交叉（间距不足）会清掉另一端，绝不自动猜新值。
nonisolated enum TimelineRangeCore {
    static let minRangeSeconds = 0.05
    static let tolerance = 0.000_001

    enum RangeError: String, Error, Equatable, Sendable {
        case invalidInput, notFinite, outOfBounds, tooShort, projectTooShort

        var code: String { "invalid-range" }
    }

    struct RangeEdit: Equatable, Sendable {
        var start: Double?
        var end: Double?
        var clearedOut: Bool = false
        var clearedIn: Bool = false
    }

    /// 有效范围：两端齐备、有限、在界内、时长足够；否则 nil（按全片）。
    static func effective(start: Double?, end: Double?,
                          duration: Double) -> (start: Double, end: Double)? {
        guard duration.isFinite, duration > 0,
              let start, let end,
              start.isFinite, end.isFinite,
              start >= 0, end <= duration + tolerance,
              end - start >= minRangeSeconds - tolerance else { return nil }
        return (start, min(end, duration))
    }

    /// 严格校验（用于写入请求）：不裁剪非法值，只允许极小浮点越界容差。
    static func validate(start: Double, end: Double,
                         duration: Double) -> Result<(start: Double, end: Double), RangeError> {
        guard duration.isFinite, duration > 0 else { return .failure(.invalidInput) }
        guard start.isFinite, end.isFinite else { return .failure(.notFinite) }
        guard duration >= minRangeSeconds - tolerance else { return .failure(.projectTooShort) }
        guard start >= 0, end > 0, end <= duration + tolerance else { return .failure(.outOfBounds) }
        let clampedEnd = min(end, duration)
        guard clampedEnd - start >= minRangeSeconds - tolerance else { return .failure(.tooShort) }
        return .success((start, clampedEnd))
    }

    static func setRange(start: Double, end: Double, duration: Double)
        -> Result<(start: Double, end: Double), RangeError> {
        validate(start: start, end: end, duration: duration)
    }

    static func clearing() -> RangeEdit {
        RangeEdit(start: nil, end: nil, clearedOut: false, clearedIn: false)
    }

    /// 在 `at` 设 In（钳到 `0...(duration-min)`）；已有 Out 若不满足最小间距/交叉则清空。
    static func markIn(currentStart: Double?, currentEnd: Double?,
                       at: Double, duration: Double) -> Result<RangeEdit, RangeError> {
        guard duration.isFinite, duration > 0 else { return .failure(.invalidInput) }
        guard at.isFinite else { return .failure(.notFinite) }
        guard duration >= minRangeSeconds - tolerance else { return .failure(.projectTooShort) }
        let start = min(max(0, at), max(0, duration - minRangeSeconds))
        var edit = RangeEdit(start: start, end: currentEnd)
        if let end = currentEnd, end <= start + minRangeSeconds - tolerance {
            edit.end = nil
            edit.clearedOut = true
        }
        return .success(edit)
    }

    /// 在 `at` 设 Out（钳到 `min...duration`）；已有 In 若不满足最小间距/交叉则清空。
    static func markOut(currentStart: Double?, currentEnd: Double?,
                        at: Double, duration: Double) -> Result<RangeEdit, RangeError> {
        guard duration.isFinite, duration > 0 else { return .failure(.invalidInput) }
        guard at.isFinite else { return .failure(.notFinite) }
        guard duration >= minRangeSeconds - tolerance else { return .failure(.projectTooShort) }
        let end = min(max(at, minRangeSeconds), duration)
        var edit = RangeEdit(start: currentStart, end: end)
        if let start = currentStart, end <= start + minRangeSeconds - tolerance {
            edit.start = nil
            edit.clearedIn = true
        }
        return .success(edit)
    }

    /// 导出时长：有效范围=范围长度，否则=工程总时长。
    static func rangeDuration(_ range: (start: Double, end: Double)?,
                              projectDuration: Double) -> Double {
        guard let range else { return max(0, projectDuration) }
        return max(0, range.end - range.start)
    }
}
