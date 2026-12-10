import Foundation

/// 迁移 CSV 的通用表格解析（v0.9.15 ①-1，Foundation-only）。
///
/// 只支持 RFC 4180 的常用子集：逗号分隔、双引号字段、`""` 转义、CRLF/LF、
/// UTF-8 BOM。不做分隔符嗅探（迁移文件几乎都带表头与逗号）；空行跳过。
nonisolated enum CSVTableCore {
    struct Table: Equatable, Sendable {
        var headers: [String]
        var rows: [[String]]
    }

    enum CSVError: Error, Equatable, LocalizedError {
        case empty
        case missingHeader
        case tooManyRows(Int)
        case unterminatedQuote(line: Int)
        case badFieldCount(line: Int, expected: Int, actual: Int)

        var errorDescription: String? {
            switch self {
            case .empty: "The CSV file is empty."
            case .missingHeader: "The CSV needs a header row."
            case .tooManyRows(let max): "The CSV has more than \(max) rows."
            case .unterminatedQuote(let line):
                "The CSV has an unterminated quote near line \(line)."
            case .badFieldCount(let line, let expected, let actual):
                "Line \(line) has \(actual) columns; the header has \(expected)."
            }
        }
    }

    static let maxRows = 500

    /// 解析全文。`headers` 保留原始大小写，匹配时由调用方归一化。
    static func parse(_ text: String, maxRows: Int = maxRows) throws -> Table {
        var input = text
        if input.hasPrefix("\u{FEFF}") { input.removeFirst() }
        guard !input.isEmpty else { throw CSVError.empty }

        var rawRows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var line = 1
        var quotedField = false
        var i = input.startIndex

        func finishField() {
            row.append(quotedField ? field : field.trimmingCharacters(in: .whitespaces))
            field = ""
            quotedField = false
        }
        func finishRow() {
            finishField()
            if !row.allSatisfy({ $0.isEmpty }) { rawRows.append(row) }
            row = []
        }

        while i < input.endIndex {
            let ch = input[i]
            if inQuotes {
                if ch == "\"" {
                    let next = input.index(after: i)
                    if next < input.endIndex, input[next] == "\"" {
                        field.append("\"")
                        i = input.index(after: next)
                        continue
                    }
                    inQuotes = false
                    i = input.index(after: i)
                    continue
                }
                if ch.isNewline { line += 1 }
                field.append(ch)
                i = input.index(after: i)
                continue
            }
            // Swift 把 CRLF 当作一个 Character，不能只比较 "\r"/"\n"。
            if ch.isNewline {
                finishRow()
                line += 1
                i = input.index(after: i)
                continue
            }
            switch ch {
            case "\"":
                if field.trimmingCharacters(in: .whitespaces).isEmpty {
                    field = ""
                    inQuotes = true
                    quotedField = true
                } else {
                    field.append(ch)
                }
            case ",":
                finishField()
            default:
                field.append(ch)
            }
            i = input.index(after: i)
        }
        if inQuotes { throw CSVError.unterminatedQuote(line: line) }
        if !field.isEmpty || !row.isEmpty { finishRow() }

        guard let headers = rawRows.first, !headers.isEmpty else {
            throw CSVError.missingHeader
        }
        let rows = Array(rawRows.dropFirst())
        guard rows.count <= maxRows else { throw CSVError.tooManyRows(maxRows) }
        for (offset, values) in rows.enumerated() where values.count != headers.count {
            throw CSVError.badFieldCount(line: offset + 2, expected: headers.count,
                                         actual: values.count)
        }
        return Table(headers: headers, rows: rows)
    }

    /// 表头归一化：小写、去掉空格/下划线/连字符；`Card Number` = `card_number`。
    static func normalizedHeader(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 按别名找列；返回 nil = 没有该列。
    static func column(_ table: Table, aliases: [String]) -> Int? {
        let normalized = Set(aliases.map(normalizedHeader))
        return table.headers.firstIndex {
            normalized.contains(normalizedHeader($0))
        }
    }

    /// 取单元格；越界返回空串（表头已校验列数，正常不会越界）。
    static func value(_ row: [String], _ index: Int?) -> String {
        guard let index, row.indices.contains(index) else { return "" }
        return row[index].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
