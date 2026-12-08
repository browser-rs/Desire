import Foundation

/// 就地改写选区的纯逻辑（v0.9.4 件 3-1）：锚点校验、敏感输入拒绝、
/// 改写预设与状态机。真正的 DOM 读写由 `selection-edit.js` 完成——这里只放
/// 可以在 harness 里断言的规则，JS 侧照抄同一套判据（改一处要同步另一处）。
nonisolated struct SelectionEditAnchor: Equatable, Codable {
    enum Kind: String, Codable {
        case contenteditable
        case textarea
        case input
    }

    let elementID: String
    let kind: Kind
    /// contenteditable 里选中的文本节点序号（TreeWalker 顺序）；输入框为 nil。
    let nodeIndex: Int?
    let start: Int
    let end: Int
    let selectedText: String
    let fingerprintBefore: String
    let fingerprintAfter: String

    init?(dictionary: [String: Any]) {
        guard let elementID = dictionary["id"] as? String, !elementID.isEmpty,
              let rawKind = dictionary["kind"] as? String,
              let kind = Kind(rawValue: rawKind),
              let start = (dictionary["start"] as? NSNumber)?.intValue,
              let end = (dictionary["end"] as? NSNumber)?.intValue,
              start >= 0, end >= start,
              let selectedText = dictionary["text"] as? String,
              !selectedText.isEmpty else { return nil }
        self.elementID = elementID
        self.kind = kind
        self.nodeIndex = (dictionary["nodeIndex"] as? NSNumber)?.intValue
        self.start = start
        self.end = end
        self.selectedText = selectedText
        self.fingerprintBefore = dictionary["before"] as? String ?? ""
        self.fingerprintAfter = dictionary["after"] as? String ?? ""
    }

    init(elementID: String, kind: Kind, nodeIndex: Int?, start: Int, end: Int,
         selectedText: String, fingerprintBefore: String, fingerprintAfter: String) {
        self.elementID = elementID
        self.kind = kind
        self.nodeIndex = nodeIndex
        self.start = start
        self.end = end
        self.selectedText = selectedText
        self.fingerprintBefore = fingerprintBefore
        self.fingerprintAfter = fingerprintAfter
    }

    var dictionary: [String: Any] {
        var out: [String: Any] = [
            "id": elementID,
            "kind": kind.rawValue,
            "start": start,
            "end": end,
            "text": selectedText,
            "before": fingerprintBefore,
            "after": fingerprintAfter,
        ]
        if let nodeIndex { out["nodeIndex"] = nodeIndex }
        return out
    }
}

nonisolated enum SelectionRewritePreset: String, CaseIterable, Identifiable {
    case shorter
    case formal
    case casual
    case polish

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shorter: String(localized: "Shorter")
        case .formal: String(localized: "More formal")
        case .casual: String(localized: "Casual")
        case .polish: String(localized: "Polish")
        }
    }

    /// 只描述目标，不改写用户原意；长度约束放在提示词里，便于逐档验收。
    var instruction: String {
        switch self {
        case .shorter:
            "Make it shorter and tighter while keeping every fact and the original language."
        case .formal:
            "rewrite it in a more formal, professional tone in the original language"
        case .casual:
            "rewrite it in a relaxed, conversational tone in the original language"
        case .polish:
            "polish the wording for clarity and flow without changing the meaning or language"
        }
    }
}

nonisolated enum SelectionEditCore {
    /// 与 `selection-edit.js` 的敏感字段判据一致：密码/邮箱/支付/验证码等
    /// 一律不参与就地改写，避免把凭据或一次性验证码送到模型/写回页面。
    static func isSensitiveField(type: String?, autocomplete: String?, hints: [String]) -> Bool {
        let loweredType = (type ?? "text").lowercased()
        if ["password", "email", "tel", "number", "search", "url", "hidden"].contains(loweredType) {
            return true
        }
        let auto = (autocomplete ?? "").lowercased()
        if auto.split(whereSeparator: { $0 == " " || $0 == "," }).contains(where: { token in
            token.hasPrefix("cc-") || token == "current-password" || token == "new-password"
                || token == "one-time-code"
        }) {
            return true
        }
        // 字段名/占位符里的线索（text 型也可能承载邮箱或验证码）。
        let blob = hints.joined(separator: " ").lowercased()
        let words = ["password", "passwd", "pwd", "e-mail", "email", "credit", "card",
                     "cvv", "cvc", "otp", "one-time", "verification", "secret", "token"]
        return words.contains { blob.contains($0) }
    }

    /// 锚点落地的二次校验（应用/撤销前都跑）：偏移、选中文本与前后指纹
    /// 全部一致才算命中。偏移按 UTF-16 码元计算，与 JS 的 `slice` 同口径。
    static func staleReason(_ anchor: SelectionEditAnchor, currentValue: String) -> String? {
        let text = currentValue as NSString
        guard anchor.start >= 0, anchor.end >= anchor.start, anchor.end <= text.length else {
            return "selection-changed"
        }
        let selected = text.substring(with: NSRange(location: anchor.start,
                                                    length: anchor.end - anchor.start))
        guard selected == anchor.selectedText else { return "selection-changed" }
        let beforeStart = max(0, anchor.start - 32)
        let before = text.substring(with: NSRange(location: beforeStart,
                                                  length: anchor.start - beforeStart))
        guard before == anchor.fingerprintBefore else { return "context-changed" }
        let afterLength = min(32, text.length - anchor.end)
        let after = text.substring(with: NSRange(location: anchor.end, length: afterLength))
        guard after == anchor.fingerprintAfter else { return "context-changed" }
        return nil
    }

    /// 为什么不能就地改写（JS 锚点为 nil 时的诊断/提示文案来源）。
    static func rejectionMessage(_ reason: String) -> String {
        switch reason {
        case "not-editable":
            String(localized: "This page does not allow in-place editing here.")
        case "selection-changed":
            String(localized: "The selected text changed; rewrite it again.")
        case "context-changed":
            String(localized: "The surrounding text changed; rewrite it again.")
        case "element-gone":
            String(localized: "The target element is gone.")
        case "nothing-to-undo":
            String(localized: "Nothing to undo.")
        case "reverted":
            String(localized: "The page reverted the change; in-place rewriting is not supported here.")
        case "empty":
            String(localized: "The rewrite came back empty.")
        default:
            String(localized: "Could not apply the rewrite on this page.")
        }
    }

    static func systemPrompt() -> String {
        "You rewrite the user's selected text. Output only the rewritten text in the same language as the selection; no quotes, no explanations, no markdown."
    }

    static func userPrompt(text: String, instruction: String) -> String {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        let goal = trimmed.isEmpty ? SelectionRewritePreset.polish.instruction : trimmed
        return "Rewrite the following selection. \(goal)\n\n\(text)"
    }
}

/// 预览 → 应用 → 撤销 的状态机（卡片与桥共用；非法转换返回 false）。
nonisolated struct SelectionRewriteSession: Equatable {
    enum Status: String, Equatable {
        case preview
        case applied
        case undone
        case rejected
    }

    private(set) var status: Status = .preview
    private(set) var reason: String?

    mutating func apply() -> Bool {
        guard status == .preview || status == .undone else { return false }
        status = .applied
        reason = nil
        return true
    }

    mutating func undo() -> Bool {
        guard status == .applied else { return false }
        status = .undone
        reason = nil
        return true
    }

    mutating func reject(_ reason: String) {
        status = .rejected
        self.reason = reason
    }

    mutating func preview() {
        status = .preview
        reason = nil
    }
}
