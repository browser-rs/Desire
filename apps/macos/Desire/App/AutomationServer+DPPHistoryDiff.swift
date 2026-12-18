import Foundation

extension AutomationServer {
    static func dppAdapterHistoryDiffPayload(_ query: [String: String]) -> [String: Any] {
        DPPAdapterHistoryDiffService.payload(
            name: query["name"] ?? "",
            targetID: query["id"] ?? "",
            base: query["base"])
    }
}
