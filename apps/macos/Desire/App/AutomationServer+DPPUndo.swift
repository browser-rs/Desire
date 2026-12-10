import Foundation
import WebKit

/// DPP 动作撤销桥（v0.9.11 ⑧-1）：只读状态 + 显式执行最近一条已声明 undo。
extension AutomationServer {
    static func dppUndoState() -> [String: Any] {
        guard let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab,
              let record = tab.browser.lastDPPAction else {
            return ["ok": true, "undoable": false]
        }
        let action = tab.browser.effectiveProtocol?.actions.first {
            $0.name == record.actionName
        }
        let currentHost = tab.browser.webView.url?.host ?? ""
        let currentURL = tab.browser.webView.url?.absoluteString ?? ""
        let canUndo = action.map {
            DPPActionUndoCore.canUndo(record, action: $0,
                                      currentHost: currentHost, currentURL: currentURL)
        } ?? false
        return [
            "ok": true,
            "undoable": canUndo,
            "action": record.actionName,
            "host": record.host,
            "pageURL": record.pageURL,
            "hasUndo": record.hasUndo,
            "createdAt": ISO8601DateFormatter().string(from: record.createdAt),
        ]
    }

    static func dppUndo(_ body: [String: Any]) async -> [String: Any] {
        guard let provider = AgentScheduler.shared.deliveryTarget?.toolProvider else {
            return ["ok": false, "error": "no live agent session"]
        }
        let result = await provider.performPageUndo(body)
        if result.hasPrefix("Error:") {
            return ["ok": false, "error": String(result.dropFirst("Error:".count))
                .trimmingCharacters(in: .whitespaces)]
        }
        return ["ok": true, "result": result]
    }
}
