import Foundation

/// `/safebrowsing` 的 POST 动作（v0.8.92 件 5）。放在 AutomationServer 的扩展里，
/// 与路由表和它的辅助函数住在一起（同 +Extract / +ModelServices）。
extension AutomationServer {

    /// 刷新 / 开关 / 注入 fixture 名单 / 模拟"继续访问"。fixture 不落盘、重启即清；
    /// `ageDays` 用来制造"名单过期"。
    static func safeBrowsingAction(_ body: [String: Any]) async -> [String: Any] {
        let store = SafeBrowsingStore.shared
        switch body["action"] as? String ?? "" {
        case "refresh":
            await store.refresh()
        case "enable":
            store.enabled = true
        case "disable":
            store.enabled = false
        case "fixture":
            let domains = body["domains"] as? [String] ?? []
            let ageDays = body["ageDays"] as? Double ?? 0
            store.installFixture(domains: domains,
                                 updatedAt: Date().addingTimeInterval(-ageDays * 86400))
        case "clearFixture":
            store.removeFixture()
        case "proceed":
            if let domain = body["domain"] as? String { store.proceed(domain: domain) }
        case "clearWarnings":
            store.clearLastWarning()
        case "revoke":
            // 设置页"移除"的桥等价：把一个域从白名单里删掉。
            if let domain = body["domain"] as? String { store.revokeWhitelist(domain) }
        case "sources":
            // 让 e2e 不依赖网络：先把默认打开的 OpenPhish 源关掉，只用 fixture 名单。
            if let on = body["openPhish"] as? Bool { store.openPhishEnabled = on }
        case "check":
            // 只读判定（不导航）：断言"拦 / 不拦"不必真的发请求。
            if let raw = body["url"] as? String, let url = URL(string: raw) {
                var status = store.bridgeStatus()
                if case .warn(let warning) = store.verdict(for: url) {
                    status["verdict"] = "warn"
                    status["matchedDomain"] = warning.domain
                    status["matchedSource"] = warning.source
                } else {
                    status["verdict"] = "allow"
                }
                return status
            }
        default:
            break
        }
        return store.bridgeStatus()
    }
}
