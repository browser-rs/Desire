import Foundation

/// 挂在代理里的一个断点请求（v0.8.100）：UI 显示并决策，30 秒后服务端自动放行。
/// v0.9.0 件 6：带请求体预览（Fixed ≤ 64KB 才预读；chunked/超大体为空）。
nonisolated struct PendingBreakpoint: Identifiable, Equatable {
    let id: Int
    let host: String
    let method: String
    let url: String
    let headers: String
    let requestBody: String
    let requestBodyTruncated: Bool
    let at: Date

    var jsonObject: [String: Any] {
        ["id": id, "host": host, "method": method, "url": url,
         "headers": headers, "requestBody": requestBody,
         "requestBodyTruncated": requestBodyTruncated,
         "at": at.timeIntervalSince1970]
    }
}
