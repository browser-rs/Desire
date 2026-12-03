//
//  ExplainerStoryboard.swift
//  Desire
//
//  讲解视频的分镜（v0.8.91 件 12b）：模型**唯一的产出物**。纯 Foundation、进 tests/run.sh。
//  三件事：① 宽松解析（围栏/前后夹杂文字/字段别名都认）；② 校验与规整（段数、每段旁白
//  长度——超长按句切开而不是截断，内容不丢）；③ 时间轴与 SRT 的纯函数（实测的各句音频
//  时长进来，逐段显式 start 出去）。
//  段的播放时长 = 旁白音频时长 + `Board.gapSeconds`，逐段显式 start——不走 editTimeline
//  的首尾相接语义。
//

import Foundation

nonisolated enum ExplainerStoryboard {

    enum Visual: Equatable {
        /// 页面分区：按 CSS 选择器裁出那一块。
        case section(selector: String)
        /// 当前视口整屏快照。
        case screenshot
        /// 文字卡片（白板 note 块快照）。
        case card(bullets: [String])
    }

    struct Segment: Equatable {
        var title: String
        var narration: String
        var visual: Visual
    }

    struct Board: Equatable {
        var segments: [Segment]
        /// 目标片长（秒）：只用来约束模型的稿子长度，实际片长由旁白决定。
        var lengthSeconds: Int
        /// 竖屏 9:16；false = 横屏 16:9。
        var vertical: Bool

        static let allowedLengths = [30, 60, 90]
        static let defaultLength = 60
        static let minSegments = 3
        static let maxSegments = 12
        /// 每段旁白上限（"字"：一个 CJK 字符记 1，一个拉丁语单词记 2）。
        static let maxNarrationUnits = 120
        /// 每段旁白结束后留白（秒）。
        static let gapSeconds = 0.4
    }

    // MARK: - 解析

    enum ParseError: Error, Equatable {
        case noObject
        case noSegments
    }

    /// 输入可以是字典（工具参数里的对象）、数组（直接是段列表）、JSON 字符串，或夹着
    /// JSON 的文本（```json 围栏、前后带说明文字都认）。解析失败不替模型猜——回 Error: 让它重写。
    static func parse(_ raw: Any) -> Result<Board, ParseError> {
        if let board = raw as? Board {
            return .success(board)
        }
        if let list = raw as? [Any] {
            return board(fromSegments: list, dict: [:])
        }
        if let dict = raw as? [String: Any] {
            return board(from: dict)
        }
        if let data = raw as? Data {
            return parse(jsonObject(from: data) ?? data)
        }
        let text = (raw as? String)?
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines) ?? ""
        if text.isEmpty { return .failure(.noObject) }
        if let object = text.data(using: .utf8).flatMap(jsonObject(from:)) {
            return parse(object)
        }
        // 夹杂文字：取第一个 `{`（或 `[`）到与它配对的括号之间（字符串里的括号不算）。
        if let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }),
           let end = matchingBracket(in: text, from: start) {
            let slice = String(text[start...end])
            if let object = slice.data(using: .utf8).flatMap(jsonObject(from:)) {
                return parse(object)
            }
        }
        return .failure(.noObject)
    }

    /// `start` 处是 `{` 或 `[`：返回配对的闭括号下标（跳过字符串字面量与转义）。
    static func matchingBracket(in text: String, from start: String.Index) -> String.Index? {
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < text.endIndex {
            let char = text[index]
            if inString {
                if escaped {
                    escaped = false
                } else if char == "\\" {
                    escaped = true
                } else if char == "\"" {
                    inString = false
                }
            } else {
                switch char {
                case "\\": inString = true
                case "{", "[":
                    depth += 1
                case "}", "]":
                    depth -= 1
                    if depth == 0 { return index }
                default:
                    break
                }
            }
            index = text.index(after: index)
        }
        return nil
    }

    private static func jsonObject(from data: Data) -> Any? {
        (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
    }

    /// 取字段：按别名顺序，大小写不敏感（模型常把 lengthSeconds 写成 lengthseconds）。
    private static func value(_ dict: [String: Any], _ keys: [String]) -> Any? {
        for key in keys {
            if let hit = dict[key] { return hit }
            if let hit = dict.first(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame })?.value {
                return hit
            }
        }
        return nil
    }

    private static func string(_ any: Any?) -> String? {
        switch any {
        case let text as String:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case let number as NSNumber:
            return number.stringValue
        default:
            return nil
        }
    }

    private static func board(from dict: [String: Any]) -> Result<Board, ParseError> {
        if let nested = value(dict, ["storyboard", "board"]) as? [String: Any],
           value(dict, ["segments", "scenes", "steps", "slides"]) == nil {
            return board(from: nested)
        }
        let rawSegments: [Any]
        if let list = value(dict, ["segments", "scenes", "steps", "slides", "sections"]) as? [Any] {
            rawSegments = list
        } else {
            rawSegments = []
        }
        return board(fromSegments: rawSegments, dict: dict)
    }

    private static func board(fromSegments rawSegments: [Any], dict: [String: Any]) -> Result<Board, ParseError> {
        let segments = rawSegments.compactMap(segment)
        guard !segments.isEmpty else { return .failure(.noSegments) }
        return .success(Board(segments: segments, lengthSeconds: length(dict), vertical: vertical(dict)))
    }

    /// 最近的合法片长（30/60/90）。
    static func nearestLength(_ number: Int) -> Int {
        Board.allowedLengths.min { abs($0 - number) < abs($1 - number) } ?? Board.defaultLength
    }

    /// 画布写法 → 是否竖屏（vertical/portrait/9:16/竖 → 竖屏；其余横屏）。
    static func isVertical(_ canvas: String) -> Bool {
        let text = canvas.lowercased()
        return ["vertical", "portrait", "9:16", "竖"].contains { text.contains($0) }
    }

    private static func length(_ dict: [String: Any]) -> Int {
        func nearest(_ number: Int) -> Int {
            nearestLength(number)
        }
        guard let raw = value(dict, ["length", "lengthSeconds", "duration", "targetSeconds"]) else {
            return Board.defaultLength
        }
        if let number = raw as? NSNumber, !(raw is String) {
            return nearest(number.intValue)
        }
        let text = String(describing: raw).lowercased()
        if text.contains("short") || text.contains("短") { return 30 }
        if text.contains("long") || text.contains("长") { return 90 }
        if text.contains("medium") || text.contains("中") { return 60 }
        let digits = text.prefix { $0.isNumber }
        return digits.isEmpty ? Board.defaultLength : nearest(Int(digits) ?? Board.defaultLength)
    }

    private static func vertical(_ dict: [String: Any]) -> Bool {
        if let flag = value(dict, ["vertical"]) as? Bool { return flag }
        guard let raw = value(dict, ["canvas", "orientation", "aspect"]) else { return false }
        if let flag = raw as? Bool { return flag }
        return isVertical(String(describing: raw))
    }

    /// 旁白里得有能念的东西：至少一个字母或汉字，纯数字 / 纯标点不算。模型没按格式
    /// 回答时，宽松解析会把 `[0]` 这类碎片当成"一段旁白为 0 的分镜"——不拦就会念个
    /// 零、照样成片（E71 首跑：fixture 没命中，通用回复被解析成了这种分镜）。
    static func isSpeakable(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.properties.isAlphabetic }
    }

    private static func segment(_ raw: Any) -> Segment? {
        if let text = string(raw), !(raw is [String: Any]) {
            // 纯字符串段：整段当旁白，标题取开头，画面用整屏快照。
            guard isSpeakable(text) else { return nil }
            return Segment(title: String(text.prefix(16)), narration: text, visual: .screenshot)
        }
        guard let dict = raw as? [String: Any] else { return nil }
        let narration = string(value(dict, ["narration", "voiceover", "script", "speech", "text", "content"]))
        guard let narration, isSpeakable(narration) else { return nil }
        let title = string(value(dict, ["title", "heading", "name", "label"])) ?? String(narration.prefix(16))
        return Segment(title: title, narration: narration, visual: visual(value(dict, ["visual", "shot", "screen"])))
    }

    private static func visual(_ raw: Any?) -> Visual {
        if let text = string(raw), !(raw is [String: Any]), !(raw is [Any]) {
            switch text.lowercased() {
            case "screenshot", "screen", "viewport": return .screenshot
            case "card", "bullets", "text": return .card(bullets: [])
            default: return .section(selector: text)
            }
        }
        if let list = raw as? [Any] {
            return .card(bullets: list.compactMap(string))
        }
        guard let dict = raw as? [String: Any] else { return .screenshot }
        let kind = string(value(dict, ["type", "kind", "mode"]))?.lowercased() ?? ""
        if ["section", "selector", "element"].contains(kind) || dict["selector"] != nil {
            if let selector = string(value(dict, ["selector", "css", "target"])) {
                return .section(selector: selector)
            }
        }
        if ["card", "bullets", "text", "notes"].contains(kind) || value(dict, ["bullets", "points", "items"]) != nil {
            return .card(bullets: bullets(value(dict, ["bullets", "points", "items"])))
        }
        return .screenshot
    }

    private static func bullets(_ raw: Any?) -> [String] {
        if let list = raw as? [Any] {
            return list.compactMap(string)
        }
        if let text = string(raw) {
            // 一条字符串：按换行/分号/句号切成要点。
            return text
                .components(separatedBy: CharacterSet.newlines)
                .flatMap { $0.components(separatedBy: ";；") }
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        return []
    }

    // MARK: - 规整

    struct Normalized: Equatable {
        var board: Board
        /// 给人看的规整说明（进完成备注：模型知道自己的稿子被怎么改了）。
        var notes: [String]
    }

    /// 校验 + 规整：空段丢弃；超长旁白**按句切开**成续段（内容不丢）；超过段数上限的尾部丢弃；
    /// 标题缺省取旁白开头；少于下限只提示不拦。返回的 board 至少一段（全空时 segments 为空）。
    static func normalize(_ board: Board) -> Normalized {
        var notes: [String] = []
        var segments: [Segment] = []
        let droppedEmpty = board.segments.filter { $0.narration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        if droppedEmpty > 0 { notes.append("dropped \(droppedEmpty) empty segment(s)") }
        for segment in board.segments {
            let narration = segment.narration.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !narration.isEmpty else { continue }
            let title = segment.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let base = Segment(title: title.isEmpty ? String(narration.prefix(16)) : title,
                               narration: "", visual: segment.visual)
            if speechUnits(narration) <= Board.maxNarrationUnits {
                segments.append(Segment(title: base.title, narration: narration, visual: base.visual))
                continue
            }
            // 超长：按句累加，装不下就另起一段（续段沿用同一画面与标题）。
            var pieces: [String] = []
            var current = ""
            for sentence in sentences(in: narration) {
                if !current.isEmpty, speechUnits(current + sentence) > Board.maxNarrationUnits {
                    pieces.append(current)
                    current = ""
                }
                current += sentence
            }
            if !current.isEmpty { pieces.append(current) }
            for piece in pieces {
                segments.append(Segment(title: base.title, narration: piece, visual: base.visual))
            }
            notes.append("split a long narration into \(pieces.count) segments")
        }
        if segments.count > Board.maxSegments {
            notes.append("kept the first \(Board.maxSegments) of \(segments.count) segments")
            segments = Array(segments.prefix(Board.maxSegments))
        }
        if segments.count < Board.minSegments {
            notes.append("only \(segments.count) segment(s) (shorter than the \(Board.minSegments) minimum)")
        }
        return Normalized(board: Board(segments: segments, lengthSeconds: board.lengthSeconds,
                                       vertical: board.vertical), notes: notes)
    }

    // MARK: - 文本度量

    /// "字"数：一个 CJK 字符记 1，一个拉丁语单词记 2；标点与空白不计。
    static func speechUnits(_ text: String) -> Int {
        var cjk = 0
        var latinWords = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            if isCJK(scalar) {
                cjk += 1
                inWord = false
            } else if scalar.properties.isAlphabetic || CharacterSet.decimalDigits.contains(scalar) {
                if !inWord { latinWords += 1 }
                inWord = true
            } else {
                inWord = false
            }
        }
        return cjk + latinWords * 2
    }

    private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF,      // 平假名/片假名
             0x3400...0x4DBF,      // 扩展 A
             0x4E00...0x9FFF,      // 基本区
             0xAC00...0xD7AF,      // 谚文
             0xF900...0xFAFF:      // 兼容表意
            true
        default:
            false
        }
    }

    /// 断句：中文句末标点一律断；英文句点只在后面是空白或结尾时断（不碰小数与缩写）。
    /// 标点留在句尾；空句丢弃。
    static func sentences(in text: String) -> [String] {
        let scalars = Array(text.unicodeScalars)
        var result: [String] = []
        var start = 0
        var index = 0
        func flush(_ end: Int) {
            let piece = String(String.UnicodeScalarView(scalars[start..<end]))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { result.append(piece) }
            start = end
        }
        while index < scalars.count {
            let scalar = scalars[index]
            let next: Unicode.Scalar? = index + 1 < scalars.count ? scalars[index + 1] : nil
            let isEnd: Bool
            switch scalar {
            case "。", "！", "？", "!", "｡":
                isEnd = true
            case ".", "?":
                // 英文句点：后跟空白/结尾才断；连续的 "..." 是省略号。
                isEnd = next.map { $0.properties.isWhitespace } ?? true
            case "…":
                isEnd = false
            default:
                isEnd = false
            }
            if isEnd {
                flush(index + 1)
            }
            index += 1
        }
        flush(scalars.count)
        return result
    }

    /// 旁白的语言（给选声用）：CJK 字符过半 → zh-CN；谚文/假名优先各归各的；否则 en-US。
    static func detectLanguage(_ text: String) -> String {
        var cjk = 0, hangul = 0, kana = 0, latin = 0
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            switch scalar.value {
            case 0xAC00...0xD7AF: hangul += 1
            case 0x3040...0x30FF: kana += 1
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF: cjk += 1
            default: latin += 1
            }
        }
        // 假名/谚文是强信号：中文里不会出现假名，日文里几乎必有假名。
        if hangul > 0, hangul >= latin { return "ko-KR" }
        if kana > 0, kana >= latin { return "ja-JP" }
        return cjk * 2 > cjk + hangul + kana + latin ? "zh-CN" : "en-US"
    }

    // MARK: - 时间轴

    struct Placement: Equatable {
        let start: Double
        let duration: Double
    }

    /// 逐段显式起点：每段时长 = 旁白时长 + 留白，下一段紧接其后。
    static func placements(narrationDurations: [Double], gap: Double = Board.gapSeconds) -> [Placement] {
        var cursor = 0.0
        return narrationDurations.map { duration in
            let placement = Placement(start: cursor, duration: duration + gap)
            cursor += duration + gap
            return placement
        }
    }

    struct Cue: Equatable {
        let start: Double
        let end: Double
        let text: String
    }

    /// 字幕：一句一条。`sentenceDurations[i]` 是第 i 段各句的实测时长（与 `sentences(in:)` 同序）。
    static func cues(board: Board, sentenceDurations: [[Double]], gap: Double = Board.gapSeconds) -> [Cue] {
        let narrationDurations = sentenceDurations.map { $0.reduce(0, +) }
        let placements = placements(narrationDurations: narrationDurations, gap: gap)
        var cues: [Cue] = []
        for (index, segment) in board.segments.enumerated() {
            let durations = index < sentenceDurations.count ? sentenceDurations[index] : []
            let sentencesList = sentences(in: segment.narration)
            guard !durations.isEmpty, index < placements.count else { continue }
            var offset = placements[index].start
            for (position, sentence) in sentencesList.enumerated() {
                let duration = position < durations.count ? durations[position] : 0
                cues.append(Cue(start: offset, end: offset + duration, text: sentence))
                offset += duration
            }
        }
        return cues
    }

    static func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int((seconds * 1000).rounded()))
        let millis = total % 1000
        let rest = total / 1000
        return String(format: "%02d:%02d:%02d,%03d", rest / 3600, (rest % 3600) / 60, rest % 60, millis)
    }

    static func srt(_ cues: [Cue]) -> String {
        cues.enumerated().map { index, cue in
            "\(index + 1)\n\(formatTime(cue.start)) --> \(formatTime(cue.end))\n\(cue.text)\n"
        }.joined(separator: "\n")
    }
}
