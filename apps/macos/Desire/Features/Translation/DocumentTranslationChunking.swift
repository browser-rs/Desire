import Foundation

/// 文档翻译分段（v0.8.87）：按空行分段 → 打包到 ≤ maxChars；超长段按句末
/// 标点再切。纯逻辑进 tests/run.sh（翻译 Job 的边界行为不靠 E2E 才测得到）。
nonisolated enum DocumentTranslationChunking {
    static let defaultMaxChars = 1200

    static func chunks(_ text: String,
                       maxChars: Int = defaultMaxChars) -> [String] {
        let limit = max(80, maxChars)
        var paragraphs: [String] = []
        for block in text.components(separatedBy: "\n\n") {
            let trimmed = block.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.isEmpty == false else { continue }
            if trimmed.count <= limit {
                paragraphs.append(trimmed)
                continue
            }
            var remaining = trimmed[...]
            while remaining.isEmpty == false {
                let take = remaining.prefix(limit)
                let cut: Int
                if take.count < limit {
                    cut = take.count
                } else if let last = take.lastIndex(where: { "。！？.!?".contains($0) }) {
                    cut = take.distance(from: take.startIndex, to: last) + 1
                } else {
                    cut = limit
                }
                paragraphs.append(String(remaining.prefix(cut)))
                remaining = remaining.dropFirst(cut)
            }
        }
        var out: [String] = []
        var current = ""
        for paragraph in paragraphs {
            if current.isEmpty {
                current = paragraph
            } else if current.count + paragraph.count + 2 <= limit {
                current += "\n\n" + paragraph
            } else {
                out.append(current)
                current = paragraph
            }
        }
        if current.isEmpty == false { out.append(current) }
        return out
    }
}
