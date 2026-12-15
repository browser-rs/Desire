import Foundation

/// PDF 对比审阅的纯逻辑（v0.9.25 ⑦-1，Foundation-only，进 harness）：
/// 页文本规范化、行级 LCS diff、按页对齐（同 index 比较；多出的页判 added/removed）、
/// 摘要与 Markdown 报告。PDFKit 取文在 `PDFCompareService`。
nonisolated enum PDFCompareCore {
    struct Options: Equatable, Sendable {
        var ignoreWhitespace: Bool = true
        var ignoreCase: Bool = false
        var maxPages: Int = 300
        var maxCharsPerPage: Int = 100_000
        var maxTotalChars: Int = 2_000_000
        var maxDiffInputLines: Int = 1_500
        var maxDiffOutputLines: Int = 2_000
    }

    enum Status: String, Equatable, Sendable {
        case same, changed, added, removed
    }

    enum DiffKind: String, Equatable, Sendable {
        case equal, insert, delete
    }

    struct DiffLine: Equatable, Sendable {
        let kind: DiffKind
        let oldLine: Int?
        let newLine: Int?
        let text: String
    }

    struct PageDiff: Equatable, Sendable {
        let index: Int          // 1-based page number
        let status: Status
        let oldLineCount: Int
        let newLineCount: Int
        let added: Int
        let removed: Int
        let truncated: Bool
        let textless: Bool
        let lines: [DiffLine]
    }

    struct Summary: Equatable, Sendable {
        let same: Int
        let changed: Int
        let added: Int
        let removed: Int
        let totalAddedLines: Int
        let totalRemovedLines: Int
    }

    struct Report: Equatable, Sendable {
        let pages: [PageDiff]
        let summary: Summary
        let textlessPages: [Int]
    }

    enum Failure: String, Error, Equatable, Sendable {
        case tooManyPages = "too many pages"
        case contentTooLarge = "PDF text is too large to compare"
    }

    static func normalizeLine(_ line: String, options: Options) -> String {
        var out = line
        if options.ignoreWhitespace {
            out = out.trimmingCharacters(in: .whitespaces)
            out = out.split(whereSeparator: { $0 == " " || $0 == "\t" })
                .joined(separator: " ")
        }
        if options.ignoreCase { out = out.lowercased() }
        return out
    }

    static func normalizePage(_ text: String, options: Options) -> [String] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        let mapped = lines.map { normalizeLine($0, options: options) }
        if options.ignoreWhitespace {
            return mapped.filter { !$0.isEmpty }
        }
        return mapped
    }

    /// 行级 LCS；超出输入预算时退化整段删+插并标 truncated。
    static func lineDiff(old: [String], new: [String], options: Options) -> (lines: [DiffLine],
                                                                       added: Int, removed: Int, truncated: Bool) {
        let oldCap = Array(old.prefix(max(1, options.maxDiffInputLines)))
        let newCap = Array(new.prefix(max(1, options.maxDiffInputLines)))
        let inputTruncated = oldCap.count < old.count || newCap.count < new.count
        let n = oldCap.count, m = newCap.count
        if n == 0 && m == 0 { return ([], 0, 0, inputTruncated) }
        if n * m > 1_200_000 {
            var out: [DiffLine] = oldCap.enumerated().map {
                DiffLine(kind: .delete, oldLine: $0.offset + 1, newLine: nil, text: $0.element)
            }
            out += newCap.enumerated().map {
                DiffLine(kind: .insert, oldLine: nil, newLine: $0.offset + 1, text: $0.element)
            }
            return finish(out, truncated: true, options: options)
        }
        var dp = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    dp[i][j] = oldCap[i] == newCap[j] ? dp[i + 1][j + 1] + 1
                        : max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }
        var out: [DiffLine] = []
        var i = 0, j = 0
        while i < n && j < m {
            if oldCap[i] == newCap[j] {
                out.append(DiffLine(kind: .equal, oldLine: i + 1, newLine: j + 1, text: oldCap[i]))
                i += 1; j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                out.append(DiffLine(kind: .delete, oldLine: i + 1, newLine: nil, text: oldCap[i]))
                i += 1
            } else {
                out.append(DiffLine(kind: .insert, oldLine: nil, newLine: j + 1, text: newCap[j]))
                j += 1
            }
        }
        while i < n {
            out.append(DiffLine(kind: .delete, oldLine: i + 1, newLine: nil, text: oldCap[i]))
            i += 1
        }
        while j < m {
            out.append(DiffLine(kind: .insert, oldLine: nil, newLine: j + 1, text: newCap[j]))
            j += 1
        }
        return finish(out, truncated: inputTruncated, options: options)
    }

    private static func finish(_ lines: [DiffLine], truncated: Bool, options: Options)
        -> (lines: [DiffLine], added: Int, removed: Int, truncated: Bool) {
        let added = lines.filter { $0.kind == .insert }.count
        let removed = lines.filter { $0.kind == .delete }.count
        let capped = Array(lines.prefix(max(1, options.maxDiffOutputLines)))
        return (capped, added, removed, truncated || capped.count < lines.count)
    }

    static func compare(aPages: [String], bPages: [String],
                        options: Options = Options()) -> Result<Report, Failure> {
        guard aPages.count <= options.maxPages, bPages.count <= options.maxPages else {
            return .failure(.tooManyPages)
        }
        let aTotal = aPages.reduce(0) { $0 + $1.count }
        let bTotal = bPages.reduce(0) { $0 + $1.count }
        guard aTotal <= options.maxTotalChars, bTotal <= options.maxTotalChars else {
            return .failure(.contentTooLarge)
        }
        let count = max(aPages.count, bPages.count)
        var pages: [PageDiff] = []
        var same = 0, changed = 0, addedPages = 0, removedPages = 0
        var totalAdded = 0, totalRemoved = 0
        var textless: [Int] = []
        for i in 0..<count {
            let oldRaw = i < aPages.count ? String(aPages[i].prefix(options.maxCharsPerPage)) : nil
            let newRaw = i < bPages.count ? String(bPages[i].prefix(options.maxCharsPerPage)) : nil
            let oldLines = oldRaw.map { normalizePage($0, options: options) } ?? []
            let newLines = newRaw.map { normalizePage($0, options: options) } ?? []
            let pageIndex = i + 1
            let isTextless = (oldRaw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (newRaw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if isTextless { textless.append(pageIndex) }
            if oldRaw == nil {
                let d = lineDiff(old: [], new: newLines, options: options)
                pages.append(PageDiff(index: pageIndex, status: .added, oldLineCount: 0,
                                      newLineCount: newLines.count, added: d.added, removed: 0,
                                      truncated: d.truncated, textless: isTextless, lines: d.lines))
                addedPages += 1; totalAdded += d.added
            } else if newRaw == nil {
                let d = lineDiff(old: oldLines, new: [], options: options)
                pages.append(PageDiff(index: pageIndex, status: .removed, oldLineCount: oldLines.count,
                                      newLineCount: 0, added: 0, removed: d.removed,
                                      truncated: d.truncated, textless: isTextless, lines: d.lines))
                removedPages += 1; totalRemoved += d.removed
            } else if oldLines == newLines {
                pages.append(PageDiff(index: pageIndex, status: .same, oldLineCount: oldLines.count,
                                      newLineCount: newLines.count, added: 0, removed: 0,
                                      truncated: false, textless: isTextless, lines: []))
                same += 1
            } else {
                let d = lineDiff(old: oldLines, new: newLines, options: options)
                pages.append(PageDiff(index: pageIndex, status: .changed, oldLineCount: oldLines.count,
                                      newLineCount: newLines.count, added: d.added, removed: d.removed,
                                      truncated: d.truncated, textless: isTextless, lines: d.lines))
                changed += 1; totalAdded += d.added; totalRemoved += d.removed
            }
        }
        let summary = Summary(same: same, changed: changed, added: addedPages,
                              removed: removedPages, totalAddedLines: totalAdded,
                              totalRemovedLines: totalRemoved)
        return .success(Report(pages: pages, summary: summary, textlessPages: textless))
    }

    static func reportMarkdown(_ report: Report, titleA: String, titleB: String) -> String {
        var lines: [String] = []
        lines.append("# PDF Compare Report")
        lines.append("")
        lines.append("- A: \(titleA)")
        lines.append("- B: \(titleB)")
        let s = report.summary
        lines.append("- Summary: \(s.same) same, \(s.changed) changed, +\(s.added) added, -\(s.removed) removed; +\(s.totalAddedLines) / -\(s.totalRemovedLines) lines")
        if !report.textlessPages.isEmpty {
            lines.append("- Pages without extractable text (OCR not applied): \(report.textlessPages.map(String.init).joined(separator: ", "))")
        }
        lines.append("")
        for page in report.pages {
            guard page.status != .same else { continue }
            lines.append("## Page \(page.index) — \(page.status.rawValue) (+\(page.added) / -\(page.removed))")
            if page.textless { lines.append("_No extractable text on this page (OCR not applied)._") }
            if page.truncated { lines.append("_Diff truncated._") }
            lines.append("")
            lines.append("```diff")
            for line in page.lines {
                switch line.kind {
                case .equal:
                    lines.append("  " + line.text)
                case .insert:
                    lines.append("+ " + line.text)
                case .delete:
                    lines.append("- " + line.text)
                }
            }
            lines.append("```")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
