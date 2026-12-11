import Foundation

/// 扩展 `commands` 的解析与键规范化（v0.9.17 ①-2，Foundation-only）。
///
/// 只做应用内快捷键：manifest 的 `global:true` 会记录并标注“仅应用内”，
/// 不注册系统级 hotkey（需要事件 tap/辅助功能授权，违反项目红线）。
nonisolated enum ExtensionCommandsCore {
    struct Command: Codable, Equatable, Sendable {
        var name: String
        var description: String
        /// 规范键，如 `cmd+shift+y`；nil = 未声明可用键。
        var key: String?
        var global: Bool
    }

    static func parse(manifest: [String: Any]) -> [Command] {
        guard let raw = manifest["commands"] as? [String: Any] else { return [] }
        var out: [Command] = []
        for (name, value) in raw {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let entry = value as? [String: Any] else { continue }
            let suggested = entry["suggested_key"] as? [String: Any]
            let mac = suggested?["mac"] as? String
            let fallback = suggested?["default"] as? String
            let key = normalizedKey(mac) ?? normalizedKey(fallback)
            let description = (entry["description"] as? String) ?? trimmed
            out.append(Command(name: trimmed,
                               description: String(description.prefix(200)),
                               key: key,
                               global: (entry["global"] as? Bool) ?? false))
        }
        return out.sorted { $0.name < $1.name }
    }

    /// `Command+Shift+Y` / `MacCtrl+Alt+1` → `cmd+shift+y`。
    static func normalizedKey(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let pieces = raw.split(whereSeparator: { $0 == "+" || $0 == "-" })
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard pieces.count >= 2 else { return nil }
        var modifiers = Set<String>()
        var key: String?
        for piece in pieces {
            switch piece {
            case "command", "cmd", "meta": modifiers.insert("cmd")
            case "ctrl", "control", "macctrl": modifiers.insert("ctrl")
            case "alt", "option", "opt": modifiers.insert("opt")
            case "shift": modifiers.insert("shift")
            default:
                guard key == nil, isValidKey(piece) else { return nil }
                key = piece
            }
        }
        guard !modifiers.isEmpty, let key else { return nil }
        let order = ["cmd", "ctrl", "opt", "shift"].filter { modifiers.contains($0) }
        return (order + [key]).joined(separator: "+")
    }

    static func isValidKey(_ key: String) -> Bool {
        if key.count == 1, key.range(of: "^[a-z0-9]$", options: .regularExpression) != nil {
            return true
        }
        return key.range(of: "^(f([1-9]|1[0-2]))$", options: .regularExpression) != nil
    }

    static func display(_ canonical: String) -> String {
        let map = ["cmd": "⌘", "ctrl": "⌃", "opt": "⌥", "shift": "⇧"]
        return canonical.split(separator: "+").map { part in
            let text = String(part)
            return map[text] ?? text.uppercased()
        }.joined()
    }

    /// NSEvent 修饰键 → 规范键（与 `normalizedKey` 同一顺序）。
    static func canonicalKey(key: String, modifiers: Set<String>) -> String? {
        let allowed = Set(["cmd", "ctrl", "opt", "shift"])
        let active = modifiers.intersection(allowed)
        guard !active.isEmpty else { return nil }
        let lowered = key.lowercased()
        guard isValidKey(lowered) else { return nil }
        let order = ["cmd", "ctrl", "opt", "shift"].filter { active.contains($0) }
        return (order + [lowered]).joined(separator: "+")
    }
}
