import Foundation

/// 划词动作配置的纯逻辑（v0.9.23 ③-1）：动作模型、默认 8 条、校验（标题 ≤20 /
/// 提示词 ≤2000 / 上限 12 / 至少一条启用）、排序归一化、`{selection}` 渲染。
/// Foundation-only，进 tests/run.sh。
nonisolated enum SelectionActionCore {
    struct Action: Codable, Equatable, Identifiable, Sendable {
        var id: String
        var title: String
        var symbol: String
        var prompt: String
        var enabled: Bool
        var order: Int
        /// 默认 8 条不可删除（可禁用/改标题与提示词）。
        var isBuiltin: Bool = false
    }

    static let maxActions = 12
    static let maxTitleLength = 20
    static let maxPromptLength = 2000
    static let placeholder = "{selection}"
    /// 划词条内联按钮预算（超出的收进「更多」菜单）。
    static let inlineButtonLimit = 5

    /// 默认 8 条：与旧硬编码划词条一一对应（id 是行为路由键）。
    static var defaults: [Action] {
        [
            Action(id: "search", title: String(localized: "Search"), symbol: "magnifyingglass",
                   prompt: placeholder, enabled: true, order: 0, isBuiltin: true),
            Action(id: "copy", title: String(localized: "Copy"), symbol: "doc.on.doc",
                   prompt: placeholder, enabled: true, order: 1, isBuiltin: true),
            Action(id: "excerpt", title: String(localized: "Excerpt"), symbol: "text.quote",
                   prompt: placeholder, enabled: true, order: 2, isBuiltin: true),
            Action(id: "explain", title: String(localized: "Explain"), symbol: "text.bubble",
                   prompt: String(localized: "Explain the selected text:\n{selection}"),
                   enabled: true, order: 3, isBuiltin: true),
            Action(id: "translate", title: String(localized: "Translate"),
                   symbol: "character.bubble",
                   prompt: String(localized: "Translate the selected text:\n{selection}"),
                   enabled: true, order: 4, isBuiltin: true),
            Action(id: "rewrite", title: String(localized: "Rewrite"),
                   symbol: "pencil.and.outline",
                   prompt: String(localized: "Rewrite the selected text more clearly:\n{selection}"),
                   enabled: true, order: 5, isBuiltin: true),
            Action(id: "ask", title: String(localized: "Ask Agent"), symbol: "wand.and.stars",
                   prompt: placeholder, enabled: true, order: 6, isBuiltin: true),
            Action(id: "highlight", title: String(localized: "Highlight"),
                   symbol: "highlighter", prompt: placeholder, enabled: true, order: 7,
                   isBuiltin: true),
        ]
    }

    static func defaultActions() -> [Action] { normalized(defaults) }

    /// 按 order 排序并重排 order = 0...n-1（同 order 用 id 稳定排序）。
    static func normalized(_ actions: [Action]) -> [Action] {
        let sorted = actions.sorted {
            $0.order != $1.order ? $0.order < $1.order : $0.id < $1.id
        }
        return sorted.enumerated().map { index, action in
            var copy = action
            copy.order = index
            return copy
        }
    }

    static func validate(_ actions: [Action]) -> String? {
        guard !actions.isEmpty else {
            return String(localized: "Keep at least one selection action.")
        }
        guard actions.count <= maxActions else {
            return String(localized: "At most 12 selection actions.")
        }
        guard actions.contains(where: { $0.enabled }) else {
            return String(localized: "Keep at least one selection action enabled.")
        }
        var seen = Set<String>()
        for action in actions {
            let title = action.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let prompt = action.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, title.count <= maxTitleLength else {
                return String(localized: "Action title must be 1–20 characters.")
            }
            guard !prompt.isEmpty, prompt.count <= maxPromptLength else {
                return String(localized: "Action prompt must be 1–2000 characters.")
            }
            let id = action.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else {
                return String(localized: "Action id is required.")
            }
            guard seen.insert(id).inserted else {
                return String(localized: "Duplicate action id.")
            }
        }
        return nil
    }

    /// 启用 + 排序后的可见动作（划词条渲染用）。
    static func visible(_ actions: [Action]) -> [Action] {
        normalized(actions).filter(\.enabled)
    }

    /// 提示词模板渲染：`{selection}` 替换为选中文本；没有占位符时把选中文本
    /// 附在末尾（不让自定义提示词丢掉选区）。
    static func render(prompt: String, selection: String) -> String {
        if prompt.contains(placeholder) {
            return prompt.replacingOccurrences(of: placeholder, with: selection)
        }
        return prompt + "\n\n" + selection
    }
}
