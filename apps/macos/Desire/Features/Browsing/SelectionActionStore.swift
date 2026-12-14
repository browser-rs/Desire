import Combine
import Foundation

/// 划词动作配置存储（v0.9.23 ③-1）：UserDefaults JSON（AppPrefs.defaults），
/// 缺键/损坏回退默认 8 条。默认项不可删，可禁用/改标题与提示词；自定义项可增删。
@MainActor
final class SelectionActionStore: ObservableObject {
    static let shared = SelectionActionStore()
    private static let key = "selectionActions.v1"

    @Published private(set) var actions: [SelectionActionCore.Action] =
        SelectionActionCore.defaultActions()

    init() { load() }

    func load() {
        guard let data = AppPrefs.defaults.data(forKey: Self.key),
              let stored = try? JSONDecoder().decode([SelectionActionCore.Action].self,
                                                     from: data) else {
            actions = SelectionActionCore.defaultActions()
            return
        }
        let repaired = Self.repair(stored)
        if SelectionActionCore.validate(repaired) == nil {
            actions = SelectionActionCore.normalized(repaired)
        } else {
            actions = SelectionActionCore.defaultActions()
        }
    }

    /// 合并缺失的内置动作（新版本新增内置项时旧配置不掉队），保留自定义项。
    private static func repair(_ stored: [SelectionActionCore.Action]) -> [SelectionActionCore.Action] {
        var result = stored
        for builtin in SelectionActionCore.defaults
        where !result.contains(where: { $0.id == builtin.id }) {
            var copy = builtin
            copy.order = (result.map(\.order).max() ?? -1) + 1
            result.append(copy)
        }
        return result
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(actions) {
            AppPrefs.defaults.set(data, forKey: Self.key)
        }
    }

    private func apply(_ next: [SelectionActionCore.Action]) -> String? {
        let normalized = SelectionActionCore.normalized(next)
        if let error = SelectionActionCore.validate(normalized) { return error }
        actions = normalized
        persist()
        return nil
    }

    var visibleActions: [SelectionActionCore.Action] {
        SelectionActionCore.visible(actions)
    }

    func action(id: String) -> SelectionActionCore.Action? {
        actions.first { $0.id == id }
    }

    @discardableResult
    func setEnabled(_ enabled: Bool, id: String) -> String? {
        var next = actions
        guard let index = next.firstIndex(where: { $0.id == id }) else {
            return "no such action"
        }
        next[index].enabled = enabled
        return apply(next)
    }

    @discardableResult
    func update(_ action: SelectionActionCore.Action) -> String? {
        var next = actions
        guard let index = next.firstIndex(where: { $0.id == action.id }) else {
            return "no such action"
        }
        var copy = action
        copy.isBuiltin = next[index].isBuiltin
        next[index] = copy
        return apply(next)
    }

    @discardableResult
    func addCustom(title: String, symbol: String, prompt: String) -> String? {
        var next = actions
        let trimmedSymbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        let action = SelectionActionCore.Action(
            id: "custom-" + UUID().uuidString.prefix(8).lowercased(),
            title: title, symbol: trimmedSymbol.isEmpty ? "text.bubble" : trimmedSymbol,
            prompt: prompt, enabled: true, order: next.count, isBuiltin: false)
        next.append(action)
        return apply(next)
    }

    @discardableResult
    func remove(id: String) -> String? {
        guard let action = actions.first(where: { $0.id == id }) else {
            return "no such action"
        }
        guard !action.isBuiltin else {
            return String(localized: "Built-in actions can be disabled but not deleted.")
        }
        return apply(actions.filter { $0.id != id })
    }

    @discardableResult
    func move(id: String, toIndex newIndex: Int) -> String? {
        var next = actions
        guard let index = next.firstIndex(where: { $0.id == id }) else {
            return "no such action"
        }
        let item = next.remove(at: index)
        next.insert(item, at: min(max(0, newIndex), next.count))
        for i in next.indices { next[i].order = i }
        return apply(next)
    }

    func resetDefaults() {
        actions = SelectionActionCore.defaultActions()
        persist()
    }
}
