import Foundation

/// 站点通知的纯逻辑（v0.9.8 件 ①-1，Foundation-only）：
/// 权限状态机、tag 去重键、每分钟限流、点击目标解析。投递与 UI 在宿主侧。
nonisolated enum WebNotificationCore {
    static let perMinuteLimit = 5

    /// 页面可见的通知权限：`default`（还没决定）/ `granted` / `denied`。
    /// 总开关关闭时一律 denied。
    static func permissionState(rule: PermissionDecision?,
                                transient: PermissionDecision? = nil,
                                enabled: Bool = true) -> String {
        guard enabled else { return "denied" }
        if let transient {
            return transient == .allow ? "granted" : "denied"
        }
        switch rule {
        case .allow: return "granted"
        case .deny: return "denied"
        case nil: return "default"
        }
    }

    /// 当前这一条是否允许投递：已授权且该站点最近 60 秒内 < 5 条。
    static func allowedToShow(host: String,
                              rule: PermissionDecision?,
                              transient: PermissionDecision? = nil,
                              enabled: Bool = true,
                              deliveredAt: [Date],
                              now: Date = Date()) -> Bool {
        guard permissionState(rule: rule, transient: transient, enabled: enabled) == "granted" else {
            return false
        }
        let recent = deliveredAt.filter { now.timeIntervalSince($0) < 60 }
        return recent.count < perMinuteLimit
    }

    /// 同站点同 tag 的通知替换旧记录；空 tag 不参与去重。
    static func tagKey(host: String, tag: String) -> String? {
        guard !tag.isEmpty else { return nil }
        return host + "\u{1F}" + tag
    }

    struct TabRef: Equatable {
        let id: String
        let url: String

        init(id: String, url: String) {
            self.id = id
            self.url = url
        }
    }

    enum ClickTarget: Equatable {
        case tab(String)
        case newTab(String)
        case none
    }

    /// 点击通知时的目标：tabID 优先（标签还在），其次按 URL 找同页，
    /// 都没有则按 URL 新开。URL 为空 → none。
    static func clickTarget(tabID: String?, url: String,
                            tabs: [TabRef]) -> ClickTarget {
        if let tabID, !tabID.isEmpty, tabs.contains(where: { $0.id == tabID }) {
            return .tab(tabID)
        }
        if !url.isEmpty, let match = tabs.first(where: { $0.url == url }) {
            return .tab(match.id)
        }
        guard !url.isEmpty, URL(string: url) != nil else { return .none }
        return .newTab(url)
    }
}
