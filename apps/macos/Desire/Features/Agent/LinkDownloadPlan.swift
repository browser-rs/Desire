import Foundation

/// 批量下载页面链接的纯规划（v0.8.100）：模式、同主机、去重、上限、文件名。
nonisolated enum LinkDownloadPlan {
    static let maxCap = 20

    struct Plan: Equatable {
        var selected: [String] = []
        var skippedDuplicate = 0
        var skippedUnsupported = 0
        var skippedOffHost = 0
        var skippedPattern = 0
        var truncated = false
    }

    static func plan(links: [String], pattern: String?,
                     sameHost: Bool, pageHost: String?,
                     maxItems: Int) -> Plan {
        let cap = max(1, min(maxItems, maxCap))
        let needle = (pattern ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let host = (pageHost ?? "").lowercased()
        var result = Plan()
        var seen = Set<String>()
        for raw in links {
            guard let url = URL(string: raw),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                result.skippedUnsupported += 1
                continue
            }
            let normalized = url.absoluteString
            if seen.contains(normalized) {
                result.skippedDuplicate += 1
                continue
            }
            seen.insert(normalized)
            if sameHost, !host.isEmpty,
               (url.host ?? "").lowercased() != host {
                result.skippedOffHost += 1
                continue
            }
            if !needle.isEmpty, !matches(normalized, pattern: needle) {
                result.skippedPattern += 1
                continue
            }
            if result.selected.count >= cap {
                result.truncated = true
                continue
            }
            result.selected.append(normalized)
        }
        return result
    }

    static func matches(_ url: String, pattern: String) -> Bool {
        if pattern.contains("*") || pattern.contains("?") {
            let escaped = NSRegularExpression.escapedPattern(for: pattern)
                .replacingOccurrences(of: "\\*", with: ".*")
                .replacingOccurrences(of: "\\?", with: ".")
            return url.range(of: "^" + escaped + "$",
                             options: [.regularExpression, .caseInsensitive]) != nil
        }
        return url.localizedCaseInsensitiveContains(pattern)
    }

    static func filename(for url: URL, index: Int) -> String {
        var base = url.lastPathComponent
        if base.isEmpty || base == "/" {
            base = "download-\(index + 1)"
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._"))
        let cleaned = base.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let text = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return text.isEmpty ? "download-\(index + 1)" : String(text.prefix(120))
    }
}
