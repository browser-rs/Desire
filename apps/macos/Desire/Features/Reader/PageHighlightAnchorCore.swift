import Foundation

/// 网页高亮的跨节点锚点（v0.9.19 ③-2，纯逻辑进 harness）。
///
/// 高亮记录存 `quote + prefix + suffix`；恢复时把页面文本节点拼成一个串再定位
/// （此前只看单个文本节点里的首次出现，跨节点的选区恢复不了）。歧义规则：
/// 有 `prefix`/`suffix` 上下文时按上下文挑；都没有且 quote 出现多次 → **不标**
/// （错标比漏标更糟），由调用方计数。
nonisolated enum PageHighlightAnchorCore {
    struct NodeText: Equatable, Sendable {
        var text: String
        init(_ text: String) { self.text = text }
    }

    struct Location: Equatable, Sendable {
        var startNode: Int
        var startOffset: Int
        var endNode: Int
        var endOffset: Int
    }

    static func locate(quote rawQuote: String, prefix: String, suffix: String,
                       nodes: [NodeText]) -> Location? {
        let quote = rawQuote
        guard !quote.isEmpty else { return nil }
        let texts = nodes.map(\.text)
        let full = texts.joined()
        let chars = Array(full)
        let q = Array(quote)
        guard chars.count >= q.count else { return nil }

        func matches(at index: Int) -> Bool {
            guard index >= 0, index + q.count <= chars.count else { return false }
            return Array(chars[index..<index + q.count]) == q
        }
        var candidates: [Int] = []
        if chars.count >= q.count {
            for index in 0...(chars.count - q.count) where matches(at: index) {
                candidates.append(index)
            }
        }
        guard !candidates.isEmpty else { return nil }

        let p = Array(prefix)
        let s = Array(suffix)
        func hasPrefix(_ index: Int) -> Bool {
            guard !p.isEmpty, index >= p.count else { return false }
            return Array(chars[index - p.count..<index]) == p
        }
        func hasSuffix(_ index: Int) -> Bool {
            guard !s.isEmpty, index + q.count + s.count <= chars.count else { return false }
            return Array(chars[index + q.count..<index + q.count + s.count]) == s
        }

        var chosen: Int?
        if !p.isEmpty || !s.isEmpty {
            if let index = candidates.first(where: { hasPrefix($0) && hasSuffix($0) }) {
                chosen = index
            } else if let index = candidates.first(where: { hasPrefix($0) }) {
                chosen = index
            } else if let index = candidates.first(where: { hasSuffix($0) }) {
                chosen = index
            } else if candidates.count == 1 {
                chosen = candidates[0]
            } else if !p.isEmpty {
                // 上下文对不上（页面改过）：仍只有唯一 quote 才标。
                chosen = nil
            }
        } else if candidates.count == 1 {
            chosen = candidates[0]
        }
        guard let start = chosen else { return nil }
        let end = start + q.count

        func nodeOffsets() -> [Int] {
            var offsets: [Int] = []
            var total = 0
            for text in texts {
                offsets.append(total)
                total += text.count
            }
            return offsets
        }
        let offsets = nodeOffsets()
        // 起点落在节点边界时归**后**一个节点，终点落在边界时归**前**一个节点
        // （end 是开区间）；否则 12 字符处的起点会被算成前一个节点的末尾。
        func startNode(at index: Int) -> (node: Int, offset: Int)? {
            for (node, base) in offsets.enumerated() {
                let length = texts[node].count
                if length > 0, index >= base, index < base + length {
                    return (node, index - base)
                }
            }
            if let last = texts.indices.last, index == offsets[last] + texts[last].count {
                return (last, texts[last].count)
            }
            return nil
        }
        func endNode(at index: Int) -> (node: Int, offset: Int)? {
            for (node, base) in offsets.enumerated() {
                let length = texts[node].count
                if index >= base, index <= base + length {
                    return (node, index - base)
                }
            }
            return nil
        }
        guard let startPos = startNode(at: start), let endPos = endNode(at: end) else {
            return nil
        }
        return Location(startNode: startPos.node, startOffset: startPos.offset,
                        endNode: endPos.node, endOffset: endPos.offset)
    }
}
