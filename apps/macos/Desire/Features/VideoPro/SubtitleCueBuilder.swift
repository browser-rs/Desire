import Foundation

/// 转写片段（v0.8.95 件 4）：一段话 + 它在音轨上的时间范围。
nonisolated struct TranscriptionSegment: Equatable {
    let start: TimeInterval
    let end: TimeInterval
    let text: String
}

/// 转写片段 → 字幕条（v0.8.95 件 4，纯逻辑进 tests/run.sh）。
///
/// 口径：每条 1–7 秒、按句读断句、单行不过长（CJK 按字符、拉丁按词折行，
/// 最多两行）；相邻短句合并，超长段按词/字均分；最后消除重叠。
nonisolated enum SubtitleCueBuilder {
    static func cues(from segments: [TranscriptionSegment],
                     minDuration: TimeInterval = 1.0,
                     maxDuration: TimeInterval = 7.0,
                     maxLineCharacters: Int = 42,
                     maxLines: Int = 2) -> [SubtitleCore.Cue] {
        var pieces: [(start: TimeInterval, end: TimeInterval, text: String)] = []
        for segment in segments {
            let text = normalize(segment.text)
            guard !text.isEmpty else { continue }
            let start = max(0, segment.start)
            let end = max(start + 0.2, segment.end)
            let clauses = splitClauses(text)
            if clauses.count <= 1 {
                pieces.append((start, end, text))
                continue
            }
            let total = clauses.reduce(0) { $0 + max(1, $1.count) }
            var cursor = start
            for (index, clause) in clauses.enumerated() {
                let share = Double(max(1, clause.count)) / Double(total)
                let clauseEnd = index == clauses.count - 1 ? end : cursor + (end - start) * share
                pieces.append((cursor, max(cursor + 0.2, clauseEnd), clause))
                cursor = clauseEnd
            }
        }
        // 相邻片段合并：转写结果常是词/字级片段（每个都带自己的时间范围），
        // 要按**强标点**断句（。！？；!?;），逗号留在句内；超长/超宽另切。
        let strongTerminators: Set<Character> = ["。", "！", "？", "；", ".", "!", "?", ";"]
        var merged: [(start: TimeInterval, end: TimeInterval, text: String)] = []
        for piece in pieces {
            if let last = merged.last,
               piece.start - last.end < 0.35,
               piece.end - last.start <= maxDuration + 1.5,
               last.text.count + piece.text.count <= maxLineCharacters * maxLines,
               !(last.text.last.map { strongTerminators.contains($0) } ?? false) {
                merged[merged.count - 1] = (last.start, piece.end, join(last.text, piece.text))
            } else {
                merged.append(piece)
            }
        }
        var cues: [SubtitleCore.Cue] = []
        for piece in merged {
            let duration = piece.end - piece.start
            let parts = max(1, Int(ceil(duration / maxDuration)))
            let texts = splitAtPunctuation(piece.text, parts: parts)
            let slice = duration / Double(parts)
            for (index, text) in texts.enumerated() {
                let start = piece.start + slice * Double(index)
                let end = index == texts.count - 1 ? piece.end : start + slice
                let wrapped = wrap(text, maxLineCharacters: maxLineCharacters, maxLines: maxLines)
                if end - start >= 0.2, !wrapped.isEmpty {
                    cues.append(SubtitleCore.Cue(start: start, end: end, text: wrapped))
                }
            }
        }
        cues.sort { $0.start < $1.start }
        // 消除重叠：前一条的结束不晚于后一条开始 - 0.05。
        var fixed: [SubtitleCore.Cue] = []
        for (index, cue) in cues.enumerated() {
            var end = cue.end
            if index + 1 < cues.count, end > cues[index + 1].start - 0.05 {
                end = cues[index + 1].start - 0.05
            }
            fixed.append(SubtitleCore.Cue(start: cue.start,
                                          end: max(cue.start + 0.2, end),
                                          text: cue.text))
        }
        // 仍超长的 cue：优先在标点处切（避免切在词中间），没有标点按字符中点。
        var result: [SubtitleCore.Cue] = []
        let punctuation: Set<Character> = ["，", "、", ",", "；", ";", "：", ":"]
        for cue in fixed {
            guard cue.end - cue.start > maxDuration else {
                result.append(cue)
                continue
            }
            let chars = Array(cue.text)
            let limit = max(1, Int(Double(chars.count) * 0.9))
            var splitAt = -1
            if chars.count > 1 {
                for index in stride(from: limit, through: 1, by: -1)
                where punctuation.contains(chars[index - 1]) {
                    splitAt = index
                    break
                }
            }
            if splitAt <= 0 { splitAt = chars.count / 2 }
            let left = String(chars[0..<max(0, splitAt)])
                .trimmingCharacters(in: .whitespaces)
            let right = String(chars[min(chars.count, splitAt)...])
                .trimmingCharacters(in: .whitespaces)
            guard !left.isEmpty, !right.isEmpty else {
                result.append(cue)
                continue
            }
            let ratio = Double(splitAt) / Double(max(1, chars.count))
            let mid = cue.start + (cue.end - cue.start) * ratio
            result.append(SubtitleCore.Cue(start: cue.start, end: mid, text: left))
            result.append(SubtitleCore.Cue(start: mid + 0.05, end: cue.end, text: right))
        }
        return result
    }

    /// 拼接片段：任一侧是 CJK 就不加空格（转写结果是词/字级）。
    static func join(_ left: String, _ right: String) -> String {
        let cjkRange: ClosedRange<UInt32> = 0x3400...0x9FFF
        let leftCJK = left.unicodeScalars.last.map { cjkRange.contains($0.value) } ?? false
        let rightCJK = right.unicodeScalars.first.map { cjkRange.contains($0.value) } ?? false
        if leftCJK || rightCJK {
            // 转写 token 自带前导/尾随空格（"你好" + " ，这是"）——CJK 拼接时清掉。
            return left.trimmingCharacters(in: .whitespaces)
                + right.trimmingCharacters(in: .whitespaces)
        }
        return left + " " + right
    }

    static func normalize(_ text: String) -> String {
        let collapsed = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        // 转写引擎会给中文标点加空格（"你好 ，这是"）：CJK/标点之间的空格去掉，
        // 拉丁与 CJK 交界处的空格保留（"Desire 浏览器"）。
        let cjkRange: ClosedRange<UInt32> = 0x3400...0x9FFF
        let punctuation: Set<Character> = ["，", "。", "！", "？", "；", "：", "、",
                                           ",", ".", "!", "?", ";", ":"]
        func isCJK(_ ch: Character) -> Bool {
            ch.unicodeScalars.allSatisfy { cjkRange.contains($0.value) }
        }
        let chars = Array(collapsed)
        var out = ""
        for index in chars.indices {
            let ch = chars[index]
            if ch == " " {
                let prev = index > 0 ? chars[index - 1] : nil
                let next = index + 1 < chars.count ? chars[index + 1] : nil
                let prevAdjacent = prev.map { isCJK($0) || punctuation.contains($0) } ?? false
                let nextAdjacent = next.map { isCJK($0) || punctuation.contains($0) } ?? false
                if prevAdjacent && nextAdjacent { continue }
                if prev.map({ punctuation.contains($0) }) == true { continue }
                if next.map({ punctuation.contains($0) }) == true { continue }
                out.append(" ")
            } else {
                out.append(ch)
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// 按句读切分（中英文标点）；标点留在句尾。
    static func splitClauses(_ text: String) -> [String] {
        let terminators: Set<Character> = ["。", "！", "？", "；", "，", ".", "!", "?", ";", ","]
        var out: [String] = []
        var current = ""
        for char in text {
            current.append(char)
            if terminators.contains(char) {
                let trimmed = current.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { out.append(trimmed) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { out.append(tail) }
        return out
    }

    /// 超长段优先在标点处切（避免切在词中间）；标点不在合理范围内才退回均分。
    static func splitAtPunctuation(_ text: String, parts: Int) -> [String] {
        guard parts > 1 else { return [text] }
        let chars = Array(text)
        let punctuation: Set<Character> = ["，", "、", ",", "；", ";", "。", "！", "？", ".", "!", "?"]
        var remaining = chars[...]
        var out: [String] = []
        var left = parts
        while left > 1 {
            let target = Int((Double(remaining.count) / Double(left)).rounded())
            let lower = max(1, Int(Double(target) * 0.5))
            let upper = min(remaining.count - 1, Int(Double(target) * 1.5))
            var splitAt = -1
            if upper >= lower {
                for distance in 0...(upper - lower) {
                    let after = target + distance
                    if after <= upper, punctuation.contains(remaining[after - 1]) {
                        splitAt = after
                        break
                    }
                    let before = target - distance
                    if before >= lower, punctuation.contains(remaining[before - 1]) {
                        splitAt = before
                        break
                    }
                }
            }
            guard splitAt > 0, splitAt < remaining.count else { break }
            let piece = String(remaining[..<splitAt]).trimmingCharacters(in: .whitespaces)
            if !piece.isEmpty { out.append(piece) }
            remaining = remaining[splitAt...]
            left -= 1
        }
        let tail = String(remaining).trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { out.append(tail) }
        if out.count == parts { return out }
        return splitEvenly(text, into: parts)
    }

    /// 把一段文字均分成 n 份（拉丁按词、CJK 按字符），用于超过 maxDuration 的长段。
    static func splitEvenly(_ text: String, into parts: Int) -> [String] {
        guard parts > 1 else { return [text] }
        let tokens = text.split(separator: " ").map(String.init)
        if tokens.count >= parts {
            var buckets: [[String]] = Array(repeating: [], count: parts)
            for (index, token) in tokens.enumerated() {
                buckets[min(parts - 1, index * parts / tokens.count)].append(token)
            }
            return buckets.map { $0.joined(separator: " ") }.filter { !$0.isEmpty }
        }
        let chars = Array(text)
        var out: [String] = []
        let per = max(1, Int(ceil(Double(chars.count) / Double(parts))))
        var index = 0
        while index < chars.count {
            let end = min(chars.count, index + per)
            out.append(String(chars[index..<end]))
            index = end
        }
        return out
    }

    /// 折行：CJK 按字符、拉丁按词；超过 maxLines 截断加省略号。
    static func wrap(_ text: String, maxLineCharacters: Int, maxLines: Int) -> String {
        let capacity = max(1, maxLineCharacters) * max(1, maxLines)
        var trimmed = text
        if trimmed.count > capacity {
            trimmed = String(trimmed.prefix(max(0, capacity - 1))) + "…"
        }
        let cjk = trimmed.unicodeScalars.contains { $0.value >= 0x3400 && $0.value <= 0x9FFF }
        if cjk {
            var lines: [String] = []
            var current = ""
            for char in trimmed {
                current.append(char)
                if current.count >= maxLineCharacters {
                    lines.append(current)
                    current = ""
                }
            }
            if !current.isEmpty { lines.append(current) }
            return lines.prefix(maxLines).joined(separator: "\n")
        }
        var lines: [String] = []
        var current = ""
        for word in trimmed.split(separator: " ") {
            let candidate = current.isEmpty ? String(word) : current + " " + word
            if candidate.count > maxLineCharacters, !current.isEmpty {
                lines.append(current)
                current = String(word)
            } else {
                current = candidate
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines.prefix(maxLines).joined(separator: "\n")
    }
}
