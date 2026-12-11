import Foundation

/// 破坏性动作词表与判定（v0.9.17 ③-2，Foundation-only）。
///
/// 只用于 **Agent 发起的 click/clickAt**：命中“删除/发布/发送/提交/支付…”时每次
/// 强制审批（不提供 Always Allow），普通“保存/下一步/查看更多/搜索”不拦。
/// 这是确认围栏，不是通用页面撤销——导航/提交本身不可逆，别在文档里承诺 undo。
nonisolated enum ActionIntentCore {
    struct Match: Equatable, Sendable {
        /// 命中的词/短语（原样展示给用户）。
        var phrase: String
        /// "button" | "selector"
        var source: String
    }

    /// 短放行词只按“整段等于”放行（`Cancel` 安全，`Cancel order` 不安全）；
    /// 多词放行短语按包含判断（`清除筛选` 先于 `清除`）。
    static let safeExact: Set<String> = [
        "查看更多", "查看全部", "展开", "搜索", "筛选", "保存", "下一步",
        "上一步", "返回", "取消", "关闭", "编辑", "复制", "预览",
        "view more", "show more", "see more", "expand", "search", "filter",
        "save", "next", "previous", "back", "cancel", "close", "edit",
        "copy", "preview",
    ]
    static let safePhrases: [String] = [
        "清除筛选", "清除过滤", "重置筛选", "查看更多",
    ]
    static let safeEnglishPhrases: [String] = [
        "clear filters", "reset filters", "view more", "show more", "see more",
    ]
    static let destructivePhrases: [String] = [
        "删除", "移除", "清除", "销毁", "注销", "发布", "上线", "发送", "提交",
        "支付", "付款", "购买", "下单", "取消订单", "退订", "退款", "停用",
        "关闭账户", "解散", "踢出",
    ]
    static let destructiveEnglish: [String] = [
        "delete", "remove", "erase", "trash", "discard", "unpublish", "publish",
        "send", "submit", "pay", "buy", "purchase", "place order", "order now",
        "cancel order", "cancel subscription", "refund", "deactivate",
        "close account", "delete account", "remove member", "kick",
    ]

    static func normalize(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func tokens(_ text: String) -> String {
        " " + text.split { !($0.isLetter || $0.isNumber) }
            .map(String.init).joined(separator: " ") + " "
    }

    private static func isSafe(_ text: String, joined: String) -> Bool {
        if safeExact.contains(text) { return true }
        for phrase in safePhrases where text.contains(phrase) { return true }
        for phrase in safeEnglishPhrases where joined.contains(" \(phrase) ") {
            return true
        }
        return false
    }

    /// 按钮文字/选择器提示 → 破坏性命中；nil = 普通动作。
    static func classify(text: String, selector: String? = nil) -> Match? {
        let normalized = normalize(text)
        if !normalized.isEmpty {
            let joined = tokens(normalized)
            if isSafe(normalized, joined: joined) { return nil }
            for phrase in destructivePhrases where normalized.contains(phrase) {
                return Match(phrase: phrase, source: "button")
            }
            for phrase in destructiveEnglish where joined.contains(" \(phrase) ") {
                return Match(phrase: phrase, source: "button")
            }
        }
        if let selector, let hint = selectorHint(selector) {
            return Match(phrase: hint, source: "selector")
        }
        return nil
    }

    /// `#delete-btn` / `.publish` / `[data-action="remove"]` 里的提示词。
    static func selectorHint(_ selector: String) -> String? {
        let lowered = selector.lowercased()
        let probes = destructiveEnglish + destructivePhrases
        for probe in probes where lowered.contains(probe.lowercased()) {
            return probe
        }
        return nil
    }
}
