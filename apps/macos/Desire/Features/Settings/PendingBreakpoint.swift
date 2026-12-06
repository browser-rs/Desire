import Foundation

/// 挂在代理里的一个断点请求（v0.8.100）：UI 显示并决策，30 秒后服务端自动放行。
nonisolated struct PendingBreakpoint: Identifiable, Equatable {
    let id: Int
    let host: String
    let method: String
    let url: String
    let headers: String
    let at: Date

    var jsonObject: [String: Any] {
        ["id": id, "host": host, "method": method, "url": url,
         "headers": headers, "at": at.timeIntervalSince1970]
    }
}
