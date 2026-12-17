import Foundation

/// 研究简报机械证据（v0.9.34 W-05，Foundation-only 进 harness）：只验证
/// “引用编号有效 + 来源状态 + 引文逐句命中 + 时间来源分开”，不做语义蕴含裁判。
nonisolated struct ResearchReadback: Codable, Equatable, Sendable {
    var at: Date
    var ok: Bool
    var issues: [String]
    var documentVersion: Int = 1
}

nonisolated enum ResearchEvidenceCore {
    struct QuoteFinding: Equatable, Sendable {
        var sourceID: Int
        var sourceTitle: String
        var point: String
        var quote: String

        var bridgeJSON: [String: Any] {
            ["sourceID": sourceID, "sourceTitle": sourceTitle,
             "point": point, "quote": quote]
        }
    }

    enum ClaimStatus: String, Equatable, Sendable {
        case uncited
        case invalidRef = "invalid-ref"
        case partialInvalidRef = "partial-invalid-ref"
        case citedUnavailableSource = "cited-unavailable-source"
        case citedReadable = "cited-readable"
    }

    struct Claim: Equatable, Sendable {
        var index: Int
        var sectionIndex: Int
        var heading: String
        var text: String
        var citations: [Int]
        var invalidCitations: [Int]
        var unavailableSourceIDs: [Int]
        var status: ClaimStatus

        var bridgeJSON: [String: Any] {
            ["index": index, "sectionIndex": sectionIndex, "heading": heading,
             "text": text, "citations": citations,
             "invalidCitations": invalidCitations,
             "unavailableSourceIDs": unavailableSourceIDs,
             "status": status.rawValue]
        }
    }

    struct TimeInfo: Equatable, Sendable {
        var sourceID: Int
        var publishedRaw: String?
        var publishedDate: Date?
        var publishedPrecision: String
        var updatedRaw: String?
        var updatedDate: Date?
        var fetchedAt: Date
        var fetchedAtIsActual: Bool

        var bridgeJSON: [String: Any] {
            [
                "sourceID": sourceID,
                "publishedRaw": publishedRaw ?? NSNull(),
                "publishedDate": publishedDate?.timeIntervalSince1970 ?? NSNull(),
                "publishedPrecision": publishedPrecision,
                "updatedRaw": updatedRaw ?? NSNull(),
                "updatedDate": updatedDate?.timeIntervalSince1970 ?? NSNull(),
                "fetchedAt": fetchedAt.timeIntervalSince1970,
                "fetchedAtIsActual": fetchedAtIsActual,
            ]
        }
    }

    struct Coverage: Equatable, Sendable {
        var total: Int
        var readable: Int
        var gated: Int
        var failed: Int
        var skippedCandidates: Int
        var searchFailureCount: Int
        var uniqueDomains: Int
        var citedSourceIDs: [Int]
        var uncitedSourceIDs: [Int]
        var uncitedClaims: Int
        var unverifiedQuotes: Int
        var droppedRefs: Int

        var bridgeJSON: [String: Any] {
            [
                "total": total, "readable": readable, "gated": gated, "failed": failed,
                "skippedCandidates": skippedCandidates,
                "searchFailureCount": searchFailureCount,
                "uniqueDomains": uniqueDomains,
                "citedSourceIDs": citedSourceIDs,
                "uncitedSourceIDs": uncitedSourceIDs,
                "uncitedClaims": uncitedClaims,
                "unverifiedQuotes": unverifiedQuotes,
                "droppedRefs": droppedRefs,
            ]
        }
    }

    struct EvidenceReport: Equatable, Sendable {
        var claims: [Claim]
        var quoteFindings: [QuoteFinding]
        var coverage: Coverage
        var times: [TimeInfo]
        /// 明确：未做语义蕴含裁决（不宣称模型论断被语义证实）。
        var semanticEntailmentChecked: Bool = false

        var bridgeJSON: [String: Any] {
            [
                "claims": claims.map(\.bridgeJSON),
                "quoteFindings": quoteFindings.map(\.bridgeJSON),
                "coverage": coverage.bridgeJSON,
                "times": times.map(\.bridgeJSON),
                "semanticEntailmentChecked": semanticEntailmentChecked,
            ]
        }
    }

    // MARK: - 失败归因

    static func failureKind(note: String?, gated: Bool) -> String? {
        if gated { return "fetch-login" }
        guard let note, !note.isEmpty else { return nil }
        let lower = note.lowercased()
        if lower == "login" || lower == "gated" || lower.contains("login") || lower.contains("paywall") {
            return "fetch-login"
        }
        if lower.contains("timeout") || lower.contains("timed out") { return "fetch-timeout" }
        if lower.contains("404") { return "fetch-http" }
        if lower == "empty" || lower.contains("empty") { return "fetch-empty" }
        if lower.contains("budget") || lower.contains("truncat") { return "fetch-budget" }
        if lower == "http" || lower.contains("invalid") { return "fetch-invalid-url" }
        if lower.contains("search") { return "fetch-search-failed" }
        return "unknown"
    }

    static func failureKindLabel(_ kind: String?) -> String? {
        guard let kind else { return nil }
        switch kind {
        case "fetch-login": return String(localized: "login wall")
        case "fetch-timeout": return String(localized: "timeout")
        case "fetch-http": return String(localized: "HTTP error")
        case "fetch-empty": return String(localized: "empty content")
        case "fetch-budget": return String(localized: "budget/truncated")
        case "fetch-invalid-url": return String(localized: "invalid URL")
        case "fetch-search-failed": return String(localized: "search failed")
        case "unknown": return String(localized: "unknown failure")
        default: return kind
        }
    }

    static func sourceFailureKind(_ source: ResearchBriefSource) -> String? {
        if let kind = source.failureKind, !kind.isEmpty { return kind }
        return failureKind(note: source.note, gated: source.gated)
    }

    static func sourceReadable(_ source: ResearchBriefSource) -> Bool {
        !source.gated && source.note == nil && !source.excerpt.isEmpty
            && sourceFailureKind(source) == nil
    }

    // MARK: - 时间

    /// 支持 ISO8601（带时区）、RFC1123、yyyy-MM-dd HH:mm[:ss] 带时区、纯日期。
    /// 纯日期 precision=day；无时区的日期时间不猜测，保留原串由 UI 标“原始标注”。
    static func parseTime(_ raw: String?) -> (date: Date?, precision: String) {
        guard let raw else { return (nil, "missing") }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return (nil, "missing") }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: text) { return (d, "instant") }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: text) { return (d, "instant") }
        let rfc = DateFormatter()
        rfc.locale = Locale(identifier: "en_US_POSIX")
        rfc.timeZone = TimeZone(secondsFromGMT: 0)
        rfc.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        if let d = rfc.date(from: text) { return (d, "instant") }
        let offsetFmt = DateFormatter()
        offsetFmt.locale = Locale(identifier: "en_US_POSIX")
        for pattern in ["yyyy-MM-dd HH:mm:ss Z", "yyyy-MM-dd HH:mm Z",
                        "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd'T'HH:mm:ssXXXXX"] {
            offsetFmt.dateFormat = pattern
            if let d = offsetFmt.date(from: text) { return (d, "instant") }
        }
        let dayFmt = DateFormatter()
        dayFmt.locale = Locale(identifier: "en_US_POSIX")
        dayFmt.timeZone = TimeZone(secondsFromGMT: 0)
        dayFmt.dateFormat = "yyyy-MM-dd"
        if let d = dayFmt.date(from: text) { return (d, "day") }
        return (nil, "raw")
    }

    // MARK: - 证据报告

    static func report(for document: ResearchBriefDocument) -> EvidenceReport {
        let sources = document.sources
        let byID = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0) })
        let sourceCount = sources.count
        let readableIDs = Set(sources.filter(sourceReadable).map(\.id))
        let unavailableIDs = Set(sources.map(\.id)).subtracting(readableIDs)
        let claims = extractClaims(from: document, sources: sources)
        let cited = Set(claims.flatMap(\.citations))
        let quoteFindings: [QuoteFinding] = document.points.filter { !$0.verified }.map { point in
            let source = byID[point.sourceID]
            return QuoteFinding(sourceID: point.sourceID,
                                sourceTitle: source?.title ?? "",
                                point: point.point, quote: point.quote)
        }
        let times = sources.sorted { $0.id < $1.id }.map { source in
            let pub = parseTime(source.publishedAt)
            let upd = parseTime(source.updatedAtRaw)
            return TimeInfo(
                sourceID: source.id,
                publishedRaw: source.publishedAt,
                publishedDate: pub.date,
                publishedPrecision: pub.precision,
                updatedRaw: source.updatedAtRaw,
                updatedDate: upd.date,
                fetchedAt: source.fetchedAt,
                fetchedAtIsActual: source.fetchedAtIsActual == true)
        }
        let domains = Set(sources.map { $0.domain.lowercased() }.filter { !$0.isEmpty })
        let coverage = Coverage(
            total: sourceCount,
            readable: readableIDs.count,
            gated: sources.filter { $0.gated }.count,
            failed: sources.filter { !$0.gated && !sourceReadable($0) }.count,
            skippedCandidates: document.skippedCandidates ?? 0,
            searchFailureCount: document.searchFailureCount ?? 0,
            uniqueDomains: domains.count,
            citedSourceIDs: cited.sorted(),
            uncitedSourceIDs: Set(sources.map(\.id)).subtracting(cited).sorted(),
            uncitedClaims: claims.filter { $0.status == .uncited }.count,
            unverifiedQuotes: quoteFindings.count,
            droppedRefs: document.droppedRefs)
        // unavailableIDs used indirectly in claim statuses; retain explicit to avoid compiler warning.
        _ = unavailableIDs
        return EvidenceReport(claims: claims, quoteFindings: quoteFindings,
                              coverage: coverage, times: times)
    }

    // MARK: - 论断解析

    private static func extractClaims(from document: ResearchBriefDocument,
                                      sources: [ResearchBriefSource]) -> [Claim] {
        let sourceIDs = Set(sources.map(\.id))
        let readable = Set(sources.filter(sourceReadable).map(\.id))
        var claims: [Claim] = []
        var inFence = false
        for (sectionIndex, section) in document.sections.enumerated() {
            for rawLine in section.markdown.components(separatedBy: .newlines) {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("```") || line.hasPrefix("~~~") {
                    inFence.toggle()
                    continue
                }
                if inFence || line.isEmpty { continue }
                if line.hasPrefix("#") { continue }
                // 列表项去掉前缀；表格行/段落按整行作为 claim；引用块去掉 `>`。
                var text = line
                if text.hasPrefix("- ") || text.hasPrefix("* ") || text.hasPrefix("+ ") {
                    text.removeFirst(2)
                } else if let range = text.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
                    text.removeSubrange(range)
                }
                if text.hasPrefix(">") { text.removeFirst() }
                text = text.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { continue }
                let refs = citationNumbers(in: text)
                let valid = refs.filter { sourceIDs.contains($0) }
                let invalid = refs.filter { !sourceIDs.contains($0) }
                let unavailable = valid.filter { !readable.contains($0) }.sorted()
                let status: ClaimStatus
                if refs.isEmpty {
                    status = .uncited
                } else if valid.isEmpty {
                    status = .invalidRef
                } else if !unavailable.isEmpty {
                    status = .citedUnavailableSource
                } else if !invalid.isEmpty {
                    status = .partialInvalidRef
                } else {
                    status = .citedReadable
                }
                claims.append(Claim(
                    index: claims.count, sectionIndex: sectionIndex,
                    heading: section.heading, text: text,
                    citations: valid.sorted(), invalidCitations: invalid.sorted(),
                    unavailableSourceIDs: unavailable, status: status))
            }
        }
        return claims
    }

    /// 抽取 `[n]` 数值引用（不支持 `[1,2]` 语法，与既有契约一致；忽略非数字方括号）。
    static func citationNumbers(in text: String) -> [Int] {
        var out: [Int] = []
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "[",
               let close = text[index...].firstIndex(of: "]") {
                let inner = text[text.index(after: index)..<close]
                if let number = Int(inner), number >= 1 {
                    out.append(number)
                }
                index = text.index(after: close)
                continue
            }
            index = text.index(after: index)
        }
        return out
    }

    static func normalizeURL(_ raw: String) -> String {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        comps.fragment = nil
        comps.scheme = comps.scheme?.lowercased()
        comps.host = comps.host?.lowercased()
        var path = comps.path
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        comps.path = path
        return comps.string ?? raw.lowercased()
    }

    // MARK: - 渲染辅助

    /// 附加到 `brief.md` 的核查附录行（确定性、按来源/论断顺序）。
    static func renderEvidenceAppendix(_ document: ResearchBriefDocument) -> [String] {
        let report = report(for: document)
        let zh = document.isChinese
        var lines: [String] = []
        lines.append(zh ? "## 核查摘要" : "## Evidence summary")
        lines.append("")
        let c = report.coverage
        lines.append(zh
            ? "- 来源 \(c.total) 篇 · 可读 \(c.readable) · 门控 \(c.gated) · 失败 \(c.failed) · 唯一域名 \(c.uniqueDomains) · 未抓取候选 \(c.skippedCandidates) · 搜索失败 \(c.searchFailureCount) 次"
            : "- Sources \(c.total) · readable \(c.readable) · gated \(c.gated) · failed \(c.failed) · unique domains \(c.uniqueDomains) · skipped candidates \(c.skippedCandidates) · search failures \(c.searchFailureCount)")
        if c.uncitedClaims > 0 || c.unverifiedQuotes > 0 || c.droppedRefs > 0 {
            lines.append(zh
                ? "- 无引用论断 \(c.uncitedClaims) 条 · 未核验引文 \(c.unverifiedQuotes) 条 · 丢弃越界引用 \(c.droppedRefs) 处"
                : "- Uncited claims \(c.uncitedClaims) · unverified quotes \(c.unverifiedQuotes) · dropped out-of-range refs \(c.droppedRefs)")
        }
        let failedSources = document.sources.filter { !sourceReadable($0) }
        if !failedSources.isEmpty {
            lines.append("")
            lines.append(zh ? "### 不可用来源" : "### Unavailable sources")
            for source in failedSources.sorted(by: { $0.id < $1.id }) {
                let kind = failureKindLabel(sourceFailureKind(source)) ?? String(localized: "unavailable")
                lines.append("- [\(source.id)] \(source.title.isEmpty ? source.url : source.title) — \(kind)")
            }
        }
        if !report.quoteFindings.isEmpty {
            lines.append("")
            lines.append(zh ? "### 未核验引文" : "### Unverified quotes")
            for item in report.quoteFindings {
                lines.append("- [#\(item.sourceID) \(item.sourceTitle)] \(item.point) — “\(item.quote)”")
            }
        }
        let uncited = report.claims.filter { $0.status == .uncited }
        if !uncited.isEmpty {
            lines.append("")
            lines.append(zh ? "### 无引用论断" : "### Uncited claims")
            for claim in uncited {
                let snippet = claim.text.count > 80 ? String(claim.text.prefix(80)) + "…" : claim.text
                lines.append("- §\(claim.sectionIndex + 1) \(snippet)")
            }
        }
        lines.append("")
        lines.append(zh
            ? "_机械证据：仅核对引用编号、来源可读性与逐句引文命中；不做语义蕴含判断。_"
            : "_Mechanical evidence: citation numbers, source readability and verbatim quote matches only; no semantic entailment judgment._")
        return lines
    }
}
