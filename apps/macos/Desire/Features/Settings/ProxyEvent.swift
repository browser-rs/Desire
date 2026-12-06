import Foundation

/// 本地代理的一条请求事件（v0.8.98 检查器）：来自 Rust 服务的 `request` 事件。
nonisolated struct ProxyEvent: Identifiable, Equatable {
    let id = UUID()
    let at: Date
    let host: String
    let kind: String
    let method: String
    let status: Int
    let bytesIn: Int
    let bytesOut: Int
    let ms: Int
    let blocked: Bool
    let url: String?
    let mocked: Bool

    var totalBytes: Int { bytesIn + bytesOut }

    /// 由这条事件生成 mock 规则时的匹配串：URL 的 path（去掉 query），退化为 host。
    var mockMatcher: String {
        guard let url, let parsed = URL(string: url) else { return host }
        let path = parsed.path
        return (path.isEmpty || path == "/") ? host : path
    }

    /// 导出用（复制 JSON / 测试断言）。
    var jsonObject: [String: Any] {
        var object: [String: Any] = [
            "at": at.timeIntervalSince1970,
            "host": host,
            "kind": kind,
            "method": method,
            "status": status,
            "bytesIn": bytesIn,
            "bytesOut": bytesOut,
            "ms": ms,
            "blocked": blocked,
            "mocked": mocked,
        ]
        if let url {
            object["url"] = url
        }
        return object
    }
}
