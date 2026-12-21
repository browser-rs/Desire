import Foundation

/// Reader 查找/打印目标路由与索引纯逻辑（v0.9.46 B-17，Foundation-only）。
///
/// 阅读模式下查找/打印必须作用于 Reader 自己的 webview；Reader 未就绪时
/// 一律返回 `.none`（绝不回退到被遮住的隐藏原页）。非阅读模式沿用原页。
nonisolated enum ReaderTargetCore {
    enum Target: String, Equatable, Sendable {
        case reader
        case page
        case none
    }

    static func findTarget(isReadingMode: Bool, readerReady: Bool, hasPage: Bool) -> Target {
        if isReadingMode { return readerReady ? .reader : .none }
        return hasPage ? .page : .none
    }

    static func printTarget(isReadingMode: Bool, isLoading: Bool,
                            readerReady: Bool, hasPage: Bool) -> Target {
        if isReadingMode {
            return (!isLoading && readerReady) ? .reader : .none
        }
        return hasPage ? .page : .none
    }

    /// 环形步进；count <= 0 返回 -1（无命中）。current 越界先钳制，负数按首/尾起算。
    static func steppedIndex(current: Int, count: Int, backwards: Bool) -> Int {
        guard count > 0 else { return -1 }
        if current < 0 { return backwards ? count - 1 : 0 }
        let clamped = min(max(current, 0), count - 1)
        return backwards ? (clamped - 1 + count) % count : (clamped + 1) % count
    }
}

/// 一次查找的归一化结果（Controller、FindBar 与桥共用）。
nonisolated struct ReaderFindOutcome: Equatable, Sendable {
    var count: Int
    var currentIndex: Int
    var hasMatch: Bool
    var snippet: String
    var usedWholeWord: Bool
    var unsupportedWholeWord: Bool

    static let empty = ReaderFindOutcome(
        count: 0, currentIndex: -1, hasMatch: false, snippet: "",
        usedWholeWord: false, unsupportedWholeWord: false)
}
