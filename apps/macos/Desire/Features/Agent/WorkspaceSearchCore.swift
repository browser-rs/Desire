import Foundation

/// 工作区全文搜索纯逻辑（v0.9.26 ②-1，Foundation-only，进 harness）。
/// 只读扫描目录：跳过隐藏/依赖目录与符号链接，二进制和大文件跳过，
/// 文件数/总字节/命中数都有硬上限；编码解码复用 `FileReadCore`。
nonisolated enum WorkspaceSearchCore {
    static let maxFileBytes = 2 * 1024 * 1024
    static let maxFiles = 5_000
    static let maxTotalBytes = 20 * 1024 * 1024
    static let regexMaxLength = 200
    static let literalMaxLength = 500
    static let maxContextLines = 2
    static let maxResultsCap = 200
    static let defaultMaxResults = 50
    static let ignoredDirectories: Set<String> = [
        ".git", ".hg", ".svn", "node_modules", ".build", ".swiftpm",
        "DerivedData", "__pycache__",
    ]

    enum Mode: String, Equatable, Sendable {
        case literal, regex
    }

    enum Failure: String, Error, Equatable, Sendable {
        case emptyQuery = "query text is required"
        case queryTooLong = "query is too long"
        case invalidRegex = "invalid regular expression"
        case unsafeRegex = "regular expression has nested quantifiers"
        case invalidContext = "context must be 0, 1 or 2"
        case invalidMaxResults = "maxResults must be between 1 and 200"
        case pathNotFound = "search path not found"
        case notReadable = "search path is not readable"
    }

    struct Query: Equatable, Sendable {
        var text: String
        var mode: Mode
        var glob: String?
        var caseSensitive: Bool
        var wholeWord: Bool
        var contextLines: Int
        var maxResults: Int

        init(text: String, mode: Mode = .literal, glob: String? = nil,
             caseSensitive: Bool = false, wholeWord: Bool = false,
             contextLines: Int = 0, maxResults: Int = defaultMaxResults) {
            self.text = text
            self.mode = mode
            self.glob = glob
            self.caseSensitive = caseSensitive
            self.wholeWord = wholeWord
            self.contextLines = contextLines
            self.maxResults = maxResults
        }

        func validate() throws {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw Failure.emptyQuery
            }
            switch mode {
            case .regex:
                if text.count > regexMaxLength { throw Failure.queryTooLong }
                if WorkspaceSearchCore.hasUnsafeNesting(text) { throw Failure.unsafeRegex }
            case .literal:
                if text.count > literalMaxLength { throw Failure.queryTooLong }
            }
            if !(0...WorkspaceSearchCore.maxContextLines).contains(contextLines) {
                throw Failure.invalidContext
            }
            if !(1...WorkspaceSearchCore.maxResultsCap).contains(maxResults) {
                throw Failure.invalidMaxResults
            }
            _ = try WorkspaceSearchCore.compiledRegex(for: self)
        }
    }

    struct Match: Equatable, Sendable {
        let path: String
        let line: Int
        let column: Int
        let text: String
        let before: [String]
        let after: [String]
    }

    struct Result: Equatable, Sendable {
        var matches: [Match]
        var filesScanned: Int
        var filesSkipped: Int
        var binarySkipped: Int
        var bytesScanned: Int
        var truncated: Bool
        var matchesTruncated: Bool
        var filesTruncated: Bool
    }

    /// 拒绝灾难性回溯形态：组里已有量词，组外又接量词（如 `(a+)+`、`(a*)*`）。
    static func hasUnsafeNesting(_ pattern: String) -> Bool {
        var stack: [Bool] = []
        let chars = Array(pattern)
        var i = 0
        var inClass = false
        while i < chars.count {
            let ch = chars[i]
            if ch == "\\" {
                i += 2
                continue
            }
            if inClass {
                if ch == "]" { inClass = false }
                i += 1
                continue
            }
            if ch == "[" {
                inClass = true
                i += 1
                continue
            }
            if ch == "(" {
                stack.append(false)
                i += 1
                continue
            }
            if ch == ")" {
                let hadQuantifier = stack.popLast() ?? false
                i += 1
                if hadQuantifier, i < chars.count,
                   chars[i] == "+" || chars[i] == "*" || chars[i] == "{" {
                    return true
                }
                continue
            }
            if ch == "+" || ch == "*" {
                if !stack.isEmpty { stack[stack.count - 1] = true }
                i += 1
                continue
            }
            if ch == "{" {
                if let close = chars[i...].firstIndex(of: "}") {
                    let body = String(chars[(i + 1)..<close])
                    if body.contains(",") || body.allSatisfy({ $0.isNumber }) {
                        if !stack.isEmpty { stack[stack.count - 1] = true }
                    }
                    i = close + 1
                    continue
                }
            }
            i += 1
        }
        return false
    }

    static func compiledRegex(for query: Query) throws -> NSRegularExpression {
        if query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw Failure.emptyQuery
        }
        switch query.mode {
        case .regex:
            if query.text.count > regexMaxLength { throw Failure.queryTooLong }
            if hasUnsafeNesting(query.text) { throw Failure.unsafeRegex }
        case .literal:
            if query.text.count > literalMaxLength { throw Failure.queryTooLong }
        }
        let raw: String
        switch query.mode {
        case .literal:
            raw = NSRegularExpression.escapedPattern(for: query.text)
        case .regex:
            raw = query.text
        }
        let body = query.wholeWord ? "(?<!\\w)(?:\(raw))(?!\\w)" : raw
        let options: NSRegularExpression.Options = query.caseSensitive ? [] : [.caseInsensitive]
        do {
            return try NSRegularExpression(pattern: body, options: options)
        } catch {
            throw Failure.invalidRegex
        }
    }

    /// glob：`*`/`?` 不跨目录，`**` 跨目录，`**/` 可匹配零层；无斜杠时只匹配文件名。
    static func globMatch(pattern: String, relativePath: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let normalizedPattern = trimmed.hasPrefix("./") ? String(trimmed.dropFirst(2)) : trimmed
        let target: String
        if normalizedPattern.contains("/") {
            target = relativePath
        } else {
            target = (relativePath as NSString).lastPathComponent
        }
        let p = Array(normalizedPattern.lowercased())
        let s = Array(target.lowercased())
        var memo = Array(repeating: Array(repeating: Int8(-1), count: s.count + 1),
                         count: p.count + 1)
        func go(_ pi: Int, _ si: Int) -> Bool {
            if memo[pi][si] != -1 { return memo[pi][si] == 1 }
            var result = false
            if pi == p.count {
                result = si == s.count
            } else if p[pi] == "*" {
                if pi + 1 < p.count && p[pi + 1] == "*" {
                    if pi + 2 < p.count && p[pi + 2] == "/" {
                        if go(pi + 3, si) {
                            result = true
                        } else {
                            result = false
                            var j = si
                            while j < s.count {
                                if s[j] == "/", go(pi + 3, j + 1) {
                                    result = true
                                    break
                                }
                                j += 1
                            }
                        }
                    } else if go(pi + 2, si) {
                        result = true
                    } else if si < s.count {
                        result = go(pi, si + 1)
                    } else {
                        result = false
                    }
                } else if go(pi + 1, si) {
                    result = true
                } else if si < s.count && s[si] != "/" {
                    result = go(pi, si + 1)
                } else {
                    result = false
                }
            } else if p[pi] == "?" {
                result = si < s.count && s[si] != "/" && go(pi + 1, si + 1)
            } else {
                result = si < s.count && p[pi] == s[si] && go(pi + 1, si + 1)
            }
            memo[pi][si] = result ? 1 : 0
            return result
        }
        return go(0, 0)
    }

    static func search(root: URL, query: Query) throws -> Result {
        let regex = try compiledRegex(for: query)
        let fm = FileManager.default
        let rootURL = root.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: rootURL.path, isDirectory: &isDirectory) else {
            throw Failure.pathNotFound
        }
        var filesSkipped = 0
        var binarySkipped = 0
        var candidates: [(url: URL, relative: String)] = []

        func collect(_ directory: URL, prefix: String) {
            let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
            guard let entries = try? fm.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: keys,
                options: []) else { return }
            let sorted = entries.sorted { $0.lastPathComponent < $1.lastPathComponent }
            for entry in sorted {
                let name = entry.lastPathComponent
                let values = try? entry.resourceValues(forKeys: Set(keys))
                if values?.isSymbolicLink == true {
                    filesSkipped += 1
                    continue
                }
                let relative = prefix.isEmpty ? name : prefix + "/" + name
                if values?.isDirectory == true {
                    if name.hasPrefix(".") || ignoredDirectories.contains(name) {
                        filesSkipped += 1
                        continue
                    }
                    collect(entry, prefix: relative)
                } else {
                    if name.hasPrefix(".") || name == ".DS_Store" {
                        filesSkipped += 1
                        continue
                    }
                    if let glob = query.glob, !glob.isEmpty,
                       !globMatch(pattern: glob, relativePath: relative) {
                        continue
                    }
                    candidates.append((entry.standardizedFileURL, relative))
                }
            }
        }

        if isDirectory.boolValue {
            collect(rootURL, prefix: "")
        } else {
            let name = rootURL.lastPathComponent
            if query.glob == nil || query.glob?.isEmpty == true
                || globMatch(pattern: query.glob ?? "", relativePath: name) {
                candidates.append((rootURL, name))
            }
        }
        candidates.sort { $0.relative < $1.relative }

        var matches: [Match] = []
        var filesScanned = 0
        var bytesScanned = 0
        var filesTruncated = false
        var matchesTruncated = false

        scanLoop: for candidate in candidates {
            if filesScanned >= maxFiles {
                filesTruncated = true
                break
            }
            let values = try? candidate.url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == false {
                filesSkipped += 1
                continue
            }
            let size = values?.fileSize ?? 0
            if size > maxFileBytes {
                filesSkipped += 1
                continue
            }
            if bytesScanned + size > maxTotalBytes {
                filesTruncated = true
                break
            }
            guard let data = try? Data(contentsOf: candidate.url) else {
                filesSkipped += 1
                continue
            }
            if bytesScanned + data.count > maxTotalBytes {
                filesTruncated = true
                break
            }
            guard let decoded = FileReadCore.decode(data), !decoded.lossy else {
                binarySkipped += 1
                continue
            }
            filesScanned += 1
            bytesScanned += data.count
            let lines = splitLines(decoded.text)
            for (lineIndex, line) in lines.enumerated() {
                let ns = line as NSString
                let ranges = regex.matches(in: line, options: [],
                                           range: NSRange(location: 0, length: ns.length))
                guard !ranges.isEmpty else { continue }
                for range in ranges where range.range.length > 0 {
                    if matches.count >= query.maxResults {
                        matchesTruncated = true
                        break scanLoop
                    }
                    let beforeStart = max(0, lineIndex - query.contextLines)
                    let before = query.contextLines > 0
                        ? Array(lines[beforeStart..<lineIndex]) : []
                    let afterEnd = min(lines.count, lineIndex + 1 + query.contextLines)
                    let after = query.contextLines > 0
                        ? Array(lines[(lineIndex + 1)..<afterEnd]) : []
                    let column = columnNumber(line: line, utf16Offset: range.range.location)
                    matches.append(Match(path: candidate.relative,
                                         line: lineIndex + 1,
                                         column: column,
                                         text: line,
                                         before: before,
                                         after: after))
                }
            }
        }
        return Result(matches: matches, filesScanned: filesScanned,
                      filesSkipped: filesSkipped, binarySkipped: binarySkipped,
                      bytesScanned: bytesScanned,
                      truncated: matchesTruncated || filesTruncated,
                      matchesTruncated: matchesTruncated,
                      filesTruncated: filesTruncated)
    }

    static func splitLines(_ text: String) -> [String] {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { raw in
            raw.hasSuffix("\r") ? String(raw.dropLast()) : String(raw)
        }
        if lines.count > 1, lines.last == "" { lines.removeLast() }
        return lines
    }

    static func columnNumber(line: String, utf16Offset: Int) -> Int {
        let idx = String.Index(utf16Offset: utf16Offset, in: line)
        return line.distance(from: line.startIndex, to: idx) + 1
    }
}
