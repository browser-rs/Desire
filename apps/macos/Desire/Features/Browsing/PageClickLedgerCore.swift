import Foundation

/// 点击账本纯逻辑（v0.9.24 ③-1，Foundation-only，进 harness）：主框架点击条目
/// 清洗、环形上限（30）、URL 变更插 navigate、转工作流草稿。值永不入账。
nonisolated enum PageClickLedgerCore {
    static let cap = 30
    static let textLimit = 80
    static let selectorLimit = 200

    struct Entry: Codable, Equatable, Sendable {
        var selector: String
        var tag: String
        var role: String
        var text: String
        var href: String?
        var url: String
        var at: Double

        var id: String { "\(at)|\(selector)" }
    }

    /// 去 query/fragment，只保留 scheme://host/path（非法返回 nil）。
    static func normalizedURL(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty, let comps = URLComponents(string: raw),
              let scheme = comps.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = comps.host?.lowercased(), !host.isEmpty else { return nil }
        var path = comps.path
        if path.isEmpty { path = "/" }
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        var port = ""
        if let value = comps.port, !(scheme == "http" && value == 80),
           !(scheme == "https" && value == 443) {
            port = ":\(value)"
        }
        return "\(scheme)://\(host)\(port)\(path)"
    }

    private static func clean(_ raw: String, limit: Int) -> String {
        let stripped = raw.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F }
        return String(String.UnicodeScalarView(stripped))
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
            .prefix(limit).description
    }

    static func sanitized(_ raw: Entry) -> Entry? {
        var entry = raw
        entry.selector = clean(raw.selector, limit: selectorLimit)
        entry.tag = clean(raw.tag, limit: 24).lowercased()
        entry.role = clean(raw.role, limit: 24)
        entry.text = clean(raw.text, limit: textLimit)
        entry.url = normalizedURL(raw.url) ?? ""
        entry.href = raw.href.flatMap { normalizedURL($0) }
        guard !entry.selector.isEmpty, !entry.url.isEmpty else { return nil }
        return entry
    }

    static func entry(from dict: [String: Any], fallbackURL: String?) -> Entry? {
        let raw = Entry(
            selector: dict["selector"] as? String ?? "",
            tag: dict["tag"] as? String ?? "",
            role: dict["role"] as? String ?? "",
            text: dict["text"] as? String ?? "",
            href: dict["href"] as? String,
            url: dict["url"] as? String ?? fallbackURL ?? "",
            at: (dict["at"] as? Double) ?? Date().timeIntervalSince1970 * 1000)
        return sanitized(raw)
    }

    /// 追加：同 selector 300ms 内去重；超过上限丢最旧。
    static func appended(_ entries: [Entry], entry: Entry, cap: Int = cap) -> [Entry] {
        guard let entry = sanitized(entry) else { return entries }
        if let last = entries.last, last.selector == entry.selector,
           abs(entry.at - last.at) < 300 { return entries }
        var next = entries
        next.append(entry)
        if next.count > max(1, cap) { next.removeFirst(next.count - max(1, cap)) }
        return next
    }

    struct Draft: Equatable, Sendable {
        var name: String
        var host: String
        var startURL: String
        var steps: [Workflow.Step]
        var skipped: Int
    }

    /// 账本 → 工作流草稿：换页插入 navigate 步；每条点击转 click 步（selector + text:）；无合法步返回 nil。
    static func draft(from entries: [Entry], name: String) -> Draft? {
        guard let firstURL = entries.first.flatMap({ normalizedURL($0.url) }),
              let host = URLComponents(string: firstURL)?.host?.lowercased() else { return nil }
        var steps: [Workflow.Step] = []
        var lastURL: String?
        var skipped = 0
        var clicks = 0
        for entry in entries {
            if let url = normalizedURL(entry.url), url != lastURL {
                steps.append(.init(kind: .navigate, url: url, note: url))
                lastURL = url
            }
            var selectors: [String] = []
            if WorkflowLogic.isValidSelector(entry.selector) { selectors.append(entry.selector) }
            if !entry.text.isEmpty {
                let byText = "text:" + entry.text
                if WorkflowLogic.isValidSelector(byText) { selectors.append(byText) }
            }
            guard !selectors.isEmpty else {
                skipped += 1
                continue
            }
            steps.append(.init(kind: .click, selectors: selectors,
                               note: entry.text.isEmpty ? entry.selector : entry.text))
            clicks += 1
        }
        guard clicks > 0 else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Clicks on \(host)" : trimmed
        return Draft(name: finalName, host: host, startURL: firstURL, steps: steps, skipped: skipped)
    }
}
