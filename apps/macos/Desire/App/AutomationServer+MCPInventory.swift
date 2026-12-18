import Foundation

extension AutomationServer {
    static func mcpInventoryPayload(_ query: [String: String]) -> [String: Any] {
        MCPToolInventoryService.payload(serverName: query["server"])
    }

    static func mcpInventoryAcceptPayload(_ body: [String: Any]) -> [String: Any] {
        guard let server = Self.string(body, "server"), !server.isEmpty else {
            return MCPToolInventoryService.failurePayload("invalid-input")
        }
        let confirm = (body["confirm"] as? Bool) ?? false
        return MCPToolInventoryService.acceptPayload(
            serverName: server, confirm: confirm)
    }
}
