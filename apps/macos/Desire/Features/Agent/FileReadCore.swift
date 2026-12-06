import Foundation

/// `readFile` 的取文核心：编码识别 + 按行分段。
///
/// 此前 `readFile` 只认 UTF-8、只留前 60 000 字符——6 万字符之后的文件读不到，
/// GB18030 的中文日志直接显示为空，UTF-16 文件因为含 NUL 被当成二进制。
/// 纯逻辑，harness 可测。
nonisolated enum FileReadCore {
    /// 整文件输出上限（字符），与分段读之前的口径一致。
    static let maxChars = 60_000

    /// 超过这个大小的文件不整读（16 GB 的机器上把 2 GB 日志读进内存会拖垮回合）。
    static let maxFileBytes = 256 * 1024 * 1024

    struct Decoded: Equatable {
        let text: String
        /// 报告给模型看的编码名。
        let encoding: String
        /// 按哪种编码都解不出、按 UTF-8 有损解出来的。
        let lossy: Bool
    }

    struct Forced {
        let name: String
        let encoding: String.Encoding
    }

    /// 解不出文本（含 NUL 且没有 BOM = 二进制）返回 nil。
    static func decode(_ data: Data, forced: Forced? = nil) -> Decoded? {
        if let forced {
            guard let text = String(data: data, encoding: forced.encoding) else { return nil }
            return Decoded(text: text, encoding: forced.name, lossy: false)
        }
        // BOM 优先：UTF-16 / UTF-32 文件含 NUL，必须赶在二进制判定之前。
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return decode(Data(data.dropFirst(3)), as: .utf8, name: "utf-8")
        }
        if data.starts(with: [0xFF, 0xFE, 0x00, 0x00]) {
            return decode(Data(data.dropFirst(4)), as: .utf32LittleEndian, name: "utf-32le")
        }
        if data.starts(with: [0x00, 0x00, 0xFE, 0xFF]) {
            return decode(Data(data.dropFirst(4)), as: .utf32BigEndian, name: "utf-32be")
        }
        if data.starts(with: [0xFF, 0xFE]) {
            return decode(Data(data.dropFirst(2)), as: .utf16LittleEndian, name: "utf-16le")
        }
        if data.starts(with: [0xFE, 0xFF]) {
            return decode(Data(data.dropFirst(2)), as: .utf16BigEndian, name: "utf-16be")
        }
        guard !data.contains(0) else { return nil }
        if let text = String(data: data, encoding: .utf8) {
            return Decoded(text: text, encoding: "utf-8", lossy: false)
        }
        // GB18030（中文日志 / 导出常见）。解出来带替换字符的是别的编码，不算命中。
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let text = String(data: data, encoding: gb18030), !text.contains("\u{FFFD}") {
            return Decoded(text: text, encoding: "gb18030", lossy: false)
        }
        return Decoded(text: String(decoding: data, as: UTF8.self), encoding: "utf-8", lossy: true)
    }

    private static func decode(_ data: Data, as encoding: String.Encoding, name: String) -> Decoded? {
        guard let text = String(data: data, encoding: encoding) else { return nil }
        return Decoded(text: text, encoding: name, lossy: false)
    }

    /// 组装工具输出。
    ///
    /// 不带分段参数、文件也装得下时原样返回（与分段读之前逐字一致）；其余情况在
    /// 末尾附一行 `…[...]` 说明区间、总行数、编码，模型据此接着读。
    static func render(_ decoded: Decoded, startLine: Int? = nil, endLine: Int? = nil, tail: Int? = nil) -> String {
        // 非正数当作没给。
        let start = positive(startLine)
        let end = positive(endLine)
        let last = positive(tail)
        let encodingNote = decoded.encoding == "utf-8" && !decoded.lossy
            ? ""
            : " · \(decoded.encoding)\(decoded.lossy ? " (invalid bytes replaced)" : "")"

        if last != nil || start != nil || end != nil {
            var lines = Array(decoded.text.split(separator: "\n", omittingEmptySubsequences: false))
            if lines.last == "" { lines.removeLast() }   // 以换行结尾：末尾的空串不算一行
            let total = lines.count
            let first: Int, final: Int, label: String
            if let last {
                guard total > 0 else { return "…[file is empty\(encodingNote)]" }
                first = max(1, total - last + 1)
                final = total
                label = "last \(min(last, total)) lines"
            } else {
                first = max(1, start ?? 1)
                final = min(total, end ?? total)
                guard first <= final else {
                    return "…[file has \(total) lines; startLine \(first) is past the end\(encodingNote)]"
                }
                label = "lines \(first)–\(final)"
            }
            var body = lines[(first - 1)..<final].joined(separator: "\n")
            var cut = ""
            if body.count > maxChars {
                let kept = String(body.prefix(maxChars))
                let reached = first + kept.filter { $0 == "\n" }.count
                body = kept
                cut = " — cut at \(maxChars) chars (reached line \(reached)); narrow the range"
            }
            return body + "\n…[\(label) of \(total)\(cut)\(encodingNote)]"
        }

        let count = decoded.text.count
        if count > maxChars {
            let newlines = decoded.text.filter { $0 == "\n" }.count
            return String(decoded.text.prefix(maxChars))
                + "…[truncated — \(maxChars) of \(count) chars shown; file has \(newlines + 1) lines. "
                + "Use startLine/endLine or tail to read further\(encodingNote)]"
        }
        if encodingNote.isEmpty { return decoded.text }
        return decoded.text + "\n…[decoded from \(decoded.encoding)\(decoded.lossy ? " (invalid bytes replaced)" : "")]"
    }

    private static func positive(_ value: Int?) -> Int? {
        (value ?? 0) > 0 ? value : nil
    }
}
