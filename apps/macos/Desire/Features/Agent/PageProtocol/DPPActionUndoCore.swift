import Foundation

/// DPP 动作撤销契约（v0.9.11 ⑧-1，Foundation-only）。
///
/// 只允许 `effects=local|persist` 且非 danger 的动作声明 `undo`；undo 步骤
/// 禁止 navigate/open/upload/mcp 与提交类 click/pressKey Enter。宿主只保存
/// 最近一条成功动作（每 tab 一条，导航即失效），不建多级撤销栈。
nonisolated enum DPPActionUndoCore {
    struct Record: Codable, Equatable, Sendable {
        var actionName: String
        var argsJSON: String
        var host: String
        var pageURL: String
        var hasUndo: Bool
        var createdAt: Date = Date()
    }

    static func validationMessages(for proto: DesireProtocol) -> [String] {
        var out: [String] = []
        for action in proto.actions {
            guard let undo = action.undo?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !undo.isEmpty else { continue }
            let effects = (action.effects ?? "local").lowercased()
            if action.danger == true || effects == "outbound" {
                out.append("action '\(action.name)' declares undo but is outbound/danger — use a separate cancel/refund action instead")
                continue
            }
            if !["local", "persist"].contains(effects) {
                out.append("action '\(action.name)' undo requires effects=local/persist")
            }
            guard let data = undo.data(using: .utf8),
                  let steps = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  !steps.isEmpty else {
                out.append("action '\(action.name)' undo is not a non-empty JSON step array")
                continue
            }
            for (index, step) in steps.enumerated() {
                for (op, operand) in step {
                    let key = op.lowercased()
                    if ["navigate", "open", "upload", "mcp"].contains(key) {
                        out.append("action '\(action.name)' undo step \(index + 1) uses '\(key)' — undo must stay on this page and cannot use host capabilities")
                    }
                    if key == "click" {
                        let sel: String?
                        if let dict = operand as? [String: Any] {
                            sel = dict.keys.first
                        } else {
                            sel = operand as? String
                        }
                        if let sel = sel?.lowercased(),
                           sel.contains("submit") || sel.contains("[type=submit]") {
                            out.append("action '\(action.name)' undo step \(index + 1) clicks a submit control")
                        }
                    }
                    if key == "presskey" {
                        let text = String(describing: operand).lowercased()
                        if text.contains("enter") {
                            out.append("action '\(action.name)' undo step \(index + 1) presses Enter — undo must not submit")
                        }
                    }
                }
            }
        }
        return out
    }

    static func steps(from action: DesireProtocol.ProtocolAction) -> [[String: Any]]? {
        guard let raw = action.undo, let data = raw.data(using: .utf8),
              let steps = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !steps.isEmpty else { return nil }
        return steps
    }

    static func canUndo(_ record: Record?, action: DesireProtocol.ProtocolAction,
                        currentHost: String, currentURL: String) -> Bool {
        guard let record, record.hasUndo, record.actionName == action.name,
              record.host == currentHost, record.pageURL == currentURL,
              action.danger != true,
              ["local", "persist"].contains((action.effects ?? "local").lowercased())
        else { return false }
        return steps(from: action) != nil
    }
}
