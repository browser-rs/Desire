import Foundation

/// 过滤订阅规则清洗纯逻辑（v0.9.44 B-15，Foundation-only，进 harness）。
///
/// 只分析 ABP 文本并生成清洗结果，不读写文件、不联网、不碰 `FilterListStore`
/// / 历史 / 编译缓存。选项白名单与 `ABPRuleConverter` 实际支持的语法一致：
/// 仅 `third-party`、`~third-party`、`image`、`script`、`stylesheet`、
/// `xmlhttprequest`、`media`、`font`、`subdocument`、`important` 与
/// `domain=a|~b` 视为支持；转换器认识但会丢规则的选项（`object`/`popup`/
/// `document`/`csp` 等）及未知 `$foo` 一律归为 `unsupportedOption`。
nonisolated enum FilterListCleanupCore {
    static let maxInputBytes = 5 * 1024 * 1024
    static let maxOutputBytes = 5 * 1024 * 1024
    static let maxLines = 200_000
    static let maxLineBytes = 8 * 1024
    static let maxSamples = 100
    static let maxPreviewChars = 80
    static let planLifetime: TimeInterval = 600

    /// `ABPRuleConverter.convertNetworkRule` 实际能表达（保留规则）的标量选项。
    static let supportedOptions: Set<String> = [
        "third-party", "~third-party",
        "image", "script", "stylesheet", "xmlhttprequest",
        "media", "font", "subdocument", "important",
    ]

    struct Options: Codable, Equatable, Sendable {
        var removeComments: Bool
        var removeBlank: Bool
        var removeDuplicates: Bool
        var dropUnsupported: Bool
        var dropCosmetic: Bool
        var normalizeWhitespace: Bool

        init(removeComments: Bool = true,
             removeBlank: Bool = true,
             removeDuplicates: Bool = true,
             dropUnsupported: Bool = true,
             dropCosmetic: Bool = true,
             normalizeWhitespace: Bool = true) {
            self.removeComments = removeComments
            self.removeBlank = removeBlank
            self.removeDuplicates = removeDuplicates
            self.dropUnsupported = dropUnsupported
            self.dropCosmetic = dropCosmetic
            self.normalizeWhitespace = normalizeWhitespace
        }
    }

    enum Source: Equatable, Sendable {
        case list(id: String)
        case file(path: String)
        case text(String)

        var kind: String {
            switch self {
            case .list: return "list"
            case .file: return "file"
            case .text: return "text"
            }
        }
    }

    enum LineKind: String, Codable, Equatable, Sendable {
        case valid
        case comment
        case blank
        case exception
        case cosmetic
        case unsupportedOption = "unsupportedOption"
        case unknown

        /// 写进 `samples.reason` 的稳定 kebab 名称。
        var reason: String {
            switch self {
            case .valid: return "valid"
            case .comment: return "comment"
            case .blank: return "blank"
            case .exception: return "exception"
            case .cosmetic: return "cosmetic"
            case .unsupportedOption: return "unsupported-option"
            case .unknown: return "unknown"
            }
        }
    }

    struct Stats: Codable, Equatable, Sendable {
        var inputLines: Int
        var kept: Int
        var comments: Int
        var blank: Int
        var duplicates: Int
        var unsupported: Int
        var customCosmetic: Int
        var unknown: Int
    }

    struct Sample: Codable, Equatable, Sendable {
        var line: Int
        var reason: String
        var preview: String
        var duplicateOf: Int?

        init(line: Int, reason: String, preview: String, duplicateOf: Int? = nil) {
            self.line = line
            self.reason = reason
            self.preview = preview
            self.duplicateOf = duplicateOf
        }
    }

    struct Report: Equatable, Sendable {
        var stats: Stats
        var cleanedText: String
        var samples: [Sample]
        var warnings: [String]
        var samplesTruncated: Bool
    }

    enum Failure: String, Swift.Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case inputTooLarge = "input-too-large"
        case outputTooLarge = "output-too-large"
        case emptyInput = "empty-input"
        case noRulesKept = "no-rules-kept"
        case unsupportedEncoding = "unsupported-encoding"
        case writeFailed = "write-failed"
        case outputExists = "output-exists"
        case verificationFailed = "verification-failed"
        case compileFailed = "compile-failed"

        var code: String { rawValue }

        /// 不含任何规则正文或源数据。
        var message: String {
            switch self {
            case .invalidInput: return "invalid cleanup input"
            case .inputTooLarge: return "input is too large (max 5 MB / 200000 lines)"
            case .outputTooLarge: return "cleaned output is too large (max 5 MB / 200000 lines)"
            case .emptyInput: return "input is empty"
            case .noRulesKept: return "no usable rules would remain"
            case .unsupportedEncoding: return "could not read text encoding (expected UTF-8 or UTF-16)"
            case .writeFailed: return "could not write the cleaned file"
            case .outputExists: return "output file already exists"
            case .verificationFailed: return "cleaned output verification failed"
            case .compileFailed: return "the cleaned rules could not be compiled"
            }
        }
    }

    enum PlanState: String, Equatable, Sendable {
        case fresh
        case stale
        case expired
    }

    // MARK: - Options / plan helpers

    static func parseOptions(_ raw: Any?) -> Result<Options, Failure> {
        guard let raw, !(raw is NSNull) else { return .success(Options()) }
        guard let dict = raw as? [String: Any] else { return .failure(.invalidInput) }
        var options = Options()
        let keys: [(String, WritableKeyPath<Options, Bool>)] = [
            ("removeComments", \.removeComments),
            ("removeBlank", \.removeBlank),
            ("removeDuplicates", \.removeDuplicates),
            ("dropUnsupported", \.dropUnsupported),
            ("dropCosmetic", \.dropCosmetic),
            ("normalizeWhitespace", \.normalizeWhitespace),
        ]
        for (key, path) in keys {
            guard let value = dict[key], !(value is NSNull) else { continue }
            guard let bool = value as? Bool else { return .failure(.invalidInput) }
            options[keyPath: path] = bool
        }
        return .success(options)
    }

    /// 计划新鲜度：过期 / 源 hash 变化 → stale，只有 hash 一致且在有效期内才 fresh。
    static func planState(sourceHash: String, currentHash: String?,
                          expiresAt: Date, now: Date = Date()) -> PlanState {
        guard now <= expiresAt else { return .expired }
        guard let currentHash, !currentHash.isEmpty, currentHash == sourceHash else {
            return .stale
        }
        return .fresh
    }

    static func lineCount(of text: String) -> Int {
        let normalized = normalizeLineEndings(text)
        guard !normalized.isEmpty else { return 0 }
        var lines = normalized.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines.count
    }

    static func suggestedOutputName(_ sourceName: String) -> String {
        let trimmed = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        var stem = trimmed
        for ext in [".txt", ".abp"] where stem.lowercased().hasSuffix(ext) {
            stem = String(stem.dropLast(ext.count))
            break
        }
        let base = (stem as NSString).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let usable = base.isEmpty ? "rules" : base
        let name = FilterListCore.sanitizedFileName(usable + "-cleaned.txt")
        return name.lowercased().hasSuffix(".txt") ? name : name + ".txt"
    }

    /// 自定义列表名称去重：不区分大小写，冲突时追加 ` 2`、` 3`… 且不超过 60 字符。
    static func uniqueName(base: String, existing: [String]) -> String {
        let validated: String
        switch FilterListCore.validateName(base) {
        case .success(let value): validated = value
        case .failure: validated = "Cleaned rules"
        }
        let taken = Set(existing.map { $0.lowercased() })
        if !taken.contains(validated.lowercased()) { return validated }
        for index in 2...999 {
            let suffix = " \(index)"
            let maxBase = max(1, FilterListCore.maxNameLength - suffix.count)
            let cut = String(validated.prefix(maxBase))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let candidate = (cut.isEmpty ? "Cleaned rules" : cut) + suffix
            if !taken.contains(candidate.lowercased()) { return candidate }
        }
        let suffix = " 999"
        let cut = String(validated.prefix(max(1, FilterListCore.maxNameLength - suffix.count)))
        return cut + suffix
    }

    static func normalizeLineEndings(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    // MARK: - Classification

    static func isSupportedOption(_ option: String) -> Bool {
        if supportedOptions.contains(option) { return true }
        guard option.hasPrefix("domain=") else { return false }
        let raw = String(option.dropFirst("domain=".count))
        guard !raw.isEmpty else { return false }
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return false }
        var hasInclude = false
        var hasExclude = false
        for part in parts {
            let text = String(part)
            let excluded = text.hasPrefix("~")
            let core = excluded ? String(text.dropFirst()) : text
            if core.isEmpty || core.contains(where: { $0.isWhitespace })
                || core.contains("/") || core.contains(",") {
                return false
            }
            if excluded { hasExclude = true } else { hasInclude = true }
        }
        // ABPRuleConverter 无法在 WebKit trigger 里同时表达 if-domain 与
        // unless-domain，正负混用会整条丢规则 → 归为 unsupportedOption。
        return !(hasInclude && hasExclude)
    }

    static func classifyLine(_ rawLine: String) -> LineKind {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        if line.isEmpty { return .blank }
        if line.hasPrefix("!") { return .comment }
        if line.hasPrefix("[") {
            return line.lowercased().hasPrefix("[adblock") ? .comment : .unknown
        }
        if line.hasPrefix("#") {
            if let sep = cosmeticSeparator(in: line), sep.lowerBound == line.startIndex {
                return cosmeticKind(line: line, separator: sep)
            }
            return .comment
        }
        if let sep = cosmeticSeparator(in: line) {
            return cosmeticKind(line: line, separator: sep)
        }
        return classifyNetworkLine(line)
    }

    private static func cosmeticKind(line: String, separator: Range<String.Index>) -> LineKind {
        let left = String(line[..<separator.lowerBound])
            .trimmingCharacters(in: .whitespaces)
        let selector = String(line[separator.upperBound...])
            .trimmingCharacters(in: .whitespaces)
        guard !selector.isEmpty else { return .unknown }
        if !left.isEmpty {
            let domains = left.split(separator: ",", omittingEmptySubsequences: false)
            for raw in domains {
                let domain = raw.trimmingCharacters(in: .whitespaces)
                let core = domain.hasPrefix("~") ? String(domain.dropFirst()) : domain
                if core.isEmpty || core.contains(where: { $0.isWhitespace }) {
                    return .unknown
                }
            }
        }
        return .cosmetic
    }

    private static func cosmeticSeparator(in line: String) -> Range<String.Index>? {
        let separators = ["#@?#", "#@$#", "#@%#", "#@#", "#?#", "#$#", "#%#", "##"]
        var best: Range<String.Index>?
        for separator in separators {
            guard let range = line.range(of: separator) else { continue }
            if let current = best {
                if range.lowerBound < current.lowerBound
                    || (range.lowerBound == current.lowerBound && range.upperBound > current.upperBound) {
                    best = range
                }
            } else {
                best = range
            }
        }
        return best
    }

    private static func isRegexRule(_ address: String) -> Bool {
        address.count >= 2 && address.hasPrefix("/") && address.hasSuffix("/")
    }

    private static func isValidNetworkAddress(_ address: String) -> Bool {
        if isRegexRule(address) { return address.count >= 3 }
        if address.contains(where: { $0.isWhitespace }) { return false }
        var core = address
        if core.hasPrefix("||") {
            core.removeFirst(2)
        } else if core.hasPrefix("|") {
            core.removeFirst()
        }
        if core.hasSuffix("|") { core.removeLast() }
        return !core.isEmpty
    }

    private static func classifyNetworkLine(_ line: String) -> LineKind {
        let isException = line.hasPrefix("@@")
        let body = isException ? String(line.dropFirst(2)) : line
        guard !body.isEmpty else { return .unknown }

        var address = body
        var options: [String] = []
        if isRegexRule(address) {
            // `/regex/` 原样保留，不按 `$` 切选项（与 ABPRuleConverter 一致）。
        } else if let dollar = address.firstIndex(of: "$") {
            let rawOptions = String(address[address.index(after: dollar)...])
            options = rawOptions.isEmpty
                ? [""]
                : rawOptions.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            address = String(address[..<dollar])
            if address.isEmpty { return .unknown }
        }
        guard isValidNetworkAddress(address) else { return .unknown }
        for option in options where !isSupportedOption(option) {
            return .unsupportedOption
        }
        return isException ? .exception : .valid
    }

    // MARK: - Clean

    static func clean(_ raw: String,
                      options: Options = Options()) -> Result<Report, Failure> {
        guard raw.utf8.count <= maxInputBytes else { return .failure(.inputTooLarge) }
        var normalized = raw
        if normalized.hasPrefix("\u{FEFF}") { normalized.removeFirst() }
        normalized = normalizeLineEndings(normalized)
        guard !normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.emptyInput)
        }
        var lines = normalized.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        guard lines.count <= maxLines else { return .failure(.inputTooLarge) }

        let inputLines = lines.count
        var outputLines: [String] = []
        outputLines.reserveCapacity(inputLines)
        var samples: [Sample] = []
        samples.reserveCapacity(min(inputLines, maxSamples + 1))
        var seen: [String: Int] = [:]
        seen.reserveCapacity(inputLines)
        var comments = 0
        var blank = 0
        var duplicates = 0
        var unsupported = 0
        var cosmetic = 0
        var unknown = 0
        var keptRuleCandidates = 0
        var samplesTruncated = false

        func addSample(_ line: Int, _ reason: String, _ preview: String,
                       duplicateOf: Int? = nil) {
            if samples.count < maxSamples {
                samples.append(Sample(line: line, reason: reason,
                                      preview: preview, duplicateOf: duplicateOf))
            } else {
                samplesTruncated = true
            }
        }

        for (index, rawLine) in lines.enumerated() {
            let lineNumber = index + 1
            guard rawLine.utf8.count <= maxLineBytes else {
                return .failure(.invalidInput)
            }
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            let preserveInternalSpacing = startsWithRegex(trimmed)
            let canonical = options.normalizeWhitespace && !preserveInternalSpacing
                ? collapseWhitespace(trimmed)
                : trimmed
            if canonical.isEmpty {
                blank += 1
                if options.removeBlank {
                    addSample(lineNumber, "blank", "")
                } else {
                    outputLines.append("")
                }
                continue
            }
            let kind = classifyLine(canonical)
            if let firstLine = seen[canonical] {
                duplicates += 1
                if options.removeDuplicates {
                    addSample(lineNumber, "duplicate", previewText(canonical),
                              duplicateOf: firstLine)
                } else {
                    outputLines.append(canonical)
                    if kind != .comment && kind != .blank { keptRuleCandidates += 1 }
                }
                continue
            }
            seen[canonical] = lineNumber

            switch kind {
            case .comment:
                comments += 1
                if options.removeComments {
                    addSample(lineNumber, "comment", previewText(canonical))
                } else {
                    outputLines.append(canonical)
                }
            case .cosmetic:
                cosmetic += 1
                if options.dropCosmetic {
                    addSample(lineNumber, "cosmetic", previewText(canonical))
                } else {
                    outputLines.append(canonical)
                    keptRuleCandidates += 1
                }
            case .unsupportedOption:
                unsupported += 1
                if options.dropUnsupported {
                    addSample(lineNumber, "unsupported-option", previewText(canonical))
                } else {
                    outputLines.append(canonical)
                    keptRuleCandidates += 1
                }
            case .unknown:
                unknown += 1
                addSample(lineNumber, "unknown", previewText(canonical))
            case .valid, .exception:
                outputLines.append(canonical)
                keptRuleCandidates += 1
            case .blank:
                blank += 1
                if options.removeBlank {
                    addSample(lineNumber, "blank", "")
                } else {
                    outputLines.append("")
                }
            }
        }

        guard keptRuleCandidates > 0 else { return .failure(.noRulesKept) }
        let kept = outputLines.count
        guard kept <= maxLines else { return .failure(.outputTooLarge) }
        let cleanedText = outputLines.joined(separator: "\n") + "\n"
        guard cleanedText.utf8.count <= maxOutputBytes else {
            return .failure(.outputTooLarge)
        }

        var warnings: [String] = []
        let dropped = inputLines - kept
        if inputLines > 0 && dropped * 2 > inputLines {
            warnings.append("high-drop-ratio")
        }
        let stats = Stats(
            inputLines: inputLines, kept: kept, comments: comments, blank: blank,
            duplicates: duplicates, unsupported: unsupported,
            customCosmetic: cosmetic, unknown: unknown)
        return .success(Report(stats: stats, cleanedText: cleanedText,
                               samples: samples, warnings: warnings,
                               samplesTruncated: samplesTruncated))
    }

    // MARK: - Text helpers

    private static func startsWithRegex(_ line: String) -> Bool {
        let body = line.hasPrefix("@@") ? String(line.dropFirst(2)) : line
        return body.hasPrefix("/")
    }

    private static func collapseWhitespace(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var out = ""
        out.reserveCapacity(text.count)
        var pendingSpace = false
        for ch in text {
            if ch.isWhitespace {
                pendingSpace = !out.isEmpty
            } else {
                if pendingSpace {
                    out.append(" ")
                    pendingSpace = false
                }
                out.append(ch)
            }
        }
        return out
    }

    private static func previewText(_ line: String) -> String {
        if line.count <= maxPreviewChars { return line }
        return String(line.prefix(maxPreviewChars)) + "…"
    }
}
