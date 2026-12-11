import Foundation

/// 压缩保留器（v0.9.18 ②-1，Foundation-only）。
///
/// 长会话自动压缩会把早前工具结果里的文件路径、URL、UUID、订单/任务编号一并
/// 裁掉，模型下一轮只能重新找/重新下载。这里从被裁文本里**确定性**抽出这些
/// 可复用工件，去重后随压缩摘要一起保留（总量硬上限，避免把摘要撑大）。
///
/// 边界：只认高置信形态；URL 去掉 query/fragment（凭据常在 query 里），带
/// user/password 的 URL 整条丢弃；不抽取页面正文、密码或 token 值。
nonisolated enum CompactionRetentionCore {
    /// 总行数上限（摘要里最多这么多条）。
    static let maxLines = 12
    /// 每个类别上限（路径/URL/ID 各自最多 4 条）。
    static let maxPerKind = 4
    /// 单条最大长度。
    static let maxItemLength = 300
    /// 单段文本扫描上限（工具结果可能很长；超出部分不改变用途）。
    static let maxScanLength = 50_000

    enum Kind: String, CaseIterable {
        case url
        case path
        case uuid
        case ticket
    }

    private static let urlPattern = #"https?://[^\s"'<>()\[\]{}，。；、）】]+"#
    private static let uuidPattern =
        #"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"#
    // 至少两段：`/Users/x/report.pdf`、`~/Downloads/a.zip`、`./out/video.mp4`。
    private static let pathPattern =
        #"(?:^|[\s"'\[(\{=,;:：，；])((?:~|\.{1,2})?/[A-Za-z0-9._@%+\-]+(?:/[A-Za-z0-9._@%+\-]+)+)"#
    private static let ticketPattern =
        #"(?i)\b(?:order|task|job|ticket|invoice)[-_ #:]{1,3}[A-Za-z0-9][A-Za-z0-9_-]{0,31}\b"#

    /// 抽取并去重；按 url → path → uuid → ticket 的稳定顺序输出。
    static func extract(from texts: [String]) -> [String] {
        var buckets: [Kind: [String]] = [:]
        var seen: Set<String> = []

        for raw in texts {
            let text = raw.count > maxScanLength ? String(raw.prefix(maxScanLength)) : raw
            guard !text.isEmpty else { continue }
            let ns = text as NSString
            let full = NSRange(location: 0, length: ns.length)

            let urlMatches = matches(urlPattern, in: text, full: full)
            let urlRanges = urlMatches.map(\.range)
            for match in urlMatches {
                guard let cleaned = normalizeURL(ns.substring(with: match.range)) else { continue }
                append(cleaned, kind: .url, buckets: &buckets, seen: &seen)
            }
            for match in matches(uuidPattern, in: text, full: full) {
                append(ns.substring(with: match.range).lowercased(),
                       kind: .uuid, buckets: &buckets, seen: &seen)
            }
            for match in matches(pathPattern, in: text, full: full) {
                // 第 1 组是路径本身（第 0 组带前导边界字符）。
                let range = match.numberOfRanges > 1 ? match.range(at: 1) : match.range
                guard range.location != NSNotFound else { continue }
                // URL 里的 path 段不重复算路径。
                guard !urlRanges.contains(where: {
                    NSIntersectionRange($0, range).length > 0
                }) else { continue }
                let hit = trimTrailingPunctuation(ns.substring(with: range))
                guard hit.count >= 4, !hit.contains("://") else { continue }
                append(hit, kind: .path, buckets: &buckets, seen: &seen)
            }
            for match in matches(ticketPattern, in: text, full: full) {
                let hit = trimTrailingPunctuation(ns.substring(with: match.range))
                // 编号必须含数字：挡掉 "order id" 这类普通短语。
                guard hit.count >= 5,
                      hit.rangeOfCharacter(from: .decimalDigits) != nil else { continue }
                append(hit, kind: .ticket, buckets: &buckets, seen: &seen)
            }
        }

        var out: [String] = []
        for kind in Kind.allCases {
            out.append(contentsOf: buckets[kind] ?? [])
        }
        return Array(out.prefix(maxLines))
    }

    /// 摘要里的一段（没有工件时返回 nil）。
    static func section(from texts: [String]) -> String? {
        let items = extract(from: texts)
        guard !items.isEmpty else { return nil }
        return "【保留工件（压缩时从被裁轮次提取，URL 已去 query）】\n"
            + items.map { "- \($0)" }.joined(separator: "\n")
    }

    // MARK: - 内部

    private static func matches(_ pattern: String, in text: String,
                                full: NSRange) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: full)
    }

    private static func append(_ value: String, kind: Kind,
                               buckets: inout [Kind: [String]],
                               seen: inout Set<String>) {
        guard value.count >= 4, value.count <= maxItemLength,
              !value.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }) else { return }
        let key = kind.rawValue + "\u{1F}" + value.lowercased()
        guard seen.insert(key).inserted else { return }
        var bucket = buckets[kind] ?? []
        guard bucket.count < maxPerKind else { return }
        bucket.append(value)
        buckets[kind] = bucket
    }

    /// 只保留 scheme + host + path；带用户/密码的 URL 丢弃。
    static func normalizeURL(_ raw: String) -> String? {
        var trimmed = trimTrailingPunctuation(raw)
        guard !trimmed.isEmpty, trimmed.count <= 2_000,
              var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil else { return nil }
        components.scheme = scheme
        components.query = nil
        components.fragment = nil
        let path = components.percentEncodedPath
        trimmed = "\(scheme)://\(host.lowercased())"
            + (components.port.map { ":\($0)" } ?? "")
            + path
        guard trimmed.count <= maxItemLength else { return nil }
        return trimmed
    }

    private static func trimTrailingPunctuation(_ text: String) -> String {
        var out = text
        let punctuation: Set<Character> = [".", ",", ";", ":", ")", "]", "}",
                                           "。", "，", "；", "：", "）", "】", "\"", "'"]
        while let last = out.last, punctuation.contains(last) { out.removeLast() }
        return out
    }
}
