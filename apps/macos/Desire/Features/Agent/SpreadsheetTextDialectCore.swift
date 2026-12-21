import Foundation

/// CSV/TSV 文本方言检测与编码（v0.9.46 O-21，Foundation-only）。
///
/// 检测分隔符（`, ; \t` 首行引号外计数）、编码（UTF-8 BOM / UTF-8 / GB18030 回退）、
/// 换行（CRLF/LF/CR）与末尾换行；保存时按同一方言写回。目标编码无法表示新内容时
/// `encode` 返回 nil（调用方拒绝保存且不改源文件/备份）。
nonisolated enum SpreadsheetTextDialectCore {
    enum Encoding: String, Equatable, Sendable {
        case utf8
        case gb18030
    }

    enum Newline: String, Equatable, Sendable {
        case lf
        case crlf
        case cr

        var text: String {
            switch self {
            case .lf: return "\n"
            case .crlf: return "\r\n"
            case .cr: return "\r"
            }
        }
    }

    struct SpreadsheetTextDialect: Equatable, Sendable {
        var encoding: Encoding
        var delimiter: Character
        var hasUTF8BOM: Bool
        var newline: Newline
        var trailingNewline: Bool
    }

    static let gb18030Encoding = String.Encoding(rawValue: 0x8000_0632)
    private static let utf8BOM: [UInt8] = [0xEF, 0xBB, 0xBF]

    static func defaultDialect(forExtension ext: String) -> SpreadsheetTextDialect {
        SpreadsheetTextDialect(
            encoding: .utf8,
            delimiter: ext.lowercased() == "tsv" ? "\t" : ",",
            hasUTF8BOM: false,
            newline: .lf,
            trailingNewline: true)
    }

    /// 分隔符嗅探（与旧 SpreadsheetReader.sniffDelimiter 同口径：首行引号外最多者）。
    static func sniffDelimiter(_ text: String) -> Character {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let candidates: [Character] = [",", ";", "\t"]
        var counts: [Character: Int] = [:]
        var inQuotes = false
        var firstLineDone = false
        for ch in normalized {
            if firstLineDone { break }
            if ch == "\"" { inQuotes.toggle() }
            else if !inQuotes, ch == "\n" { firstLineDone = true }
            else if !inQuotes, candidates.contains(ch) { counts[ch, default: 0] += 1 }
        }
        return candidates.max(by: { (counts[$0] ?? 0) < (counts[$1] ?? 0) })
            .flatMap { counts[$0, default: 0] > 0 ? $0 : nil } ?? ","
    }

    static func detect(from data: Data)
        -> (dialect: SpreadsheetTextDialect, text: String)? {
        var bytes = [UInt8](data)
        let hasBOM = bytes.count >= 3 && Array(bytes.prefix(3)) == utf8BOM
        if hasBOM { bytes.removeFirst(3) }
        let payload = Data(bytes)
        let encoding: Encoding
        let text: String
        if hasBOM {
            guard let decoded = String(data: payload, encoding: .utf8) else { return nil }
            encoding = .utf8
            text = decoded
        } else if let decoded = String(data: payload, encoding: .utf8) {
            encoding = .utf8
            text = decoded
        } else if let decoded = String(data: payload, encoding: gb18030Encoding) {
            encoding = .gb18030
            text = decoded
        } else {
            return nil
        }
        let delimiter = sniffDelimiter(text)
        let newline = dominantNewline(in: text)
        let lastScalar = text.unicodeScalars.last?.value
        let trailing = lastScalar == 0x0A || lastScalar == 0x0D
        return (SpreadsheetTextDialect(
            encoding: encoding,
            delimiter: delimiter,
            hasUTF8BOM: hasBOM,
            newline: newline,
            trailingNewline: trailing), text)
    }

    private static func dominantNewline(in text: String) -> Newline {
        let scalars = Array(text.unicodeScalars)
        var crlf = 0, lf = 0, cr = 0
        var index = 0
        var inQuotes = false
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar.value == 0x22 {
                inQuotes.toggle()
                index += 1
                continue
            }
            if !inQuotes, scalar.value == 0x0D {
                if index + 1 < scalars.count, scalars[index + 1].value == 0x0A {
                    crlf += 1
                    index += 2
                } else {
                    cr += 1
                    index += 1
                }
                continue
            }
            if !inQuotes, scalar.value == 0x0A { lf += 1 }
            index += 1
        }
        if crlf == 0 && lf == 0 && cr == 0 { return .lf }
        if crlf >= lf && crlf >= cr { return .crlf }
        if lf >= cr { return .lf }
        return .cr
    }

    /// RFC 4180 风格字段转义（与旧 SpreadsheetBuffer.delimitedLine 一致）。
    static func delimitedLine(_ fields: [String], delimiter: Character) -> String {
        fields.map { field in
            guard field.contains(delimiter) || field.contains("\"")
                    || field.contains("\n") || field.contains("\r") else {
                return field
            }
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        .joined(separator: String(delimiter))
    }

    static func encode(rows: [[String]],
                       dialect: SpreadsheetTextDialect) -> Data? {
        let newline = dialect.newline.text
        var text = rows.map { delimitedLine($0, delimiter: dialect.delimiter) }
            .joined(separator: newline)
        if dialect.trailingNewline || rows.isEmpty { text += newline }
        switch dialect.encoding {
        case .utf8:
            var data = Data(text.utf8)
            if dialect.hasUTF8BOM {
                data = Data(utf8BOM) + data
            }
            return data
        case .gb18030:
            return text.data(using: gb18030Encoding, allowLossyConversion: false)
        }
    }

    static func delimiterLabel(_ delimiter: Character) -> String {
        switch delimiter {
        case ",": return "comma"
        case ";": return "semicolon"
        case "\t": return "tab"
        default: return String(delimiter)
        }
    }

    static func summaryKey(_ dialect: SpreadsheetTextDialect) -> String {
        let encoding = dialect.encoding == .gb18030 ? "gb18030" : "utf8"
        let bom = dialect.hasUTF8BOM ? "bom" : "nobom"
        return "\(delimiterLabel(dialect.delimiter))|\(encoding)|\(bom)|\(dialect.newline.rawValue)"
    }

    static func bridgeJSON(_ dialect: SpreadsheetTextDialect) -> [String: Any] {
        [
            "encoding": dialect.encoding.rawValue,
            "delimiter": String(dialect.delimiter),
            "delimiterLabel": delimiterLabel(dialect.delimiter),
            "hasUTF8BOM": dialect.hasUTF8BOM,
            "newline": dialect.newline.rawValue,
            "trailingNewline": dialect.trailingNewline,
            "summary": summaryKey(dialect),
        ]
    }
}
