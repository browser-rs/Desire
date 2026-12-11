import Foundation

/// 记忆作用域（v0.9.14 ④-2，Foundation-only）。
///
/// 旧实现用 `host.contains(scope)`，`example.com` 会误命中 `myexample.com`；
/// 这里改为精确相等或 `.` 后缀，并把站点写入默认落 host。
nonisolated enum MemoryScopeCore {
    static let globalScope = "global"

    static func normalizedHost(_ raw: String) -> String {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !host.isEmpty else { return "" }
        if host.hasPrefix("http://") { host.removeFirst(7) }
        if host.hasPrefix("https://") { host.removeFirst(8) }
        if let slash = host.firstIndex(of: "/") { host = String(host[..<slash]) }
        if let colon = host.lastIndex(of: ":") { host = String(host[..<colon]) }
        while host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    /// nil/空/global = 全局；返回规范化 host。
    static func normalizedScope(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let scope = normalizedHost(raw)
        if scope.isEmpty || scope == globalScope { return nil }
        return scope
    }

    /// 站点作用域是否命中 host：精确相等或 host 是 `.scope` 的子域。
    static func matches(scope: String?, host: String) -> Bool {
        guard let scope = normalizedScope(scope) else { return true }
        let target = normalizedHost(host)
        guard !target.isEmpty else { return false }
        return target == scope || target.hasSuffix("." + scope)
    }

    /// 写入默认：显式 global 保持全局；显式 host 用 host；没有显式 scope 时
    /// 有页面 host 就落站点，否则落全局。
    static func writeScope(explicit: String?, pageHost: String?) -> String? {
        if let explicit {
            let trimmed = explicit.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.lowercased() == globalScope { return nil }
            return normalizedScope(trimmed)
        }
        return normalizedScope(pageHost)
    }

    /// Forget this site：只匹配该 host 的 scoped facts，不碰全局。
    static func shouldForget(scope: String?, host: String) -> Bool {
        guard let scope = normalizedScope(scope) else { return false }
        return matches(scope: scope, host: host)
    }

    /// 遗忘方向：在 `example.com` 点“Forget This Site”时，`example.com` 与
    /// `sub.example.com` 的 facts 都算本站；父域/无关域不删。
    static func forgetMatches(scope: String?, host: String) -> Bool {
        guard let scope = normalizedScope(scope) else { return false }
        let target = normalizedHost(host)
        guard !target.isEmpty else { return false }
        return scope == target || scope.hasSuffix("." + target)
    }
}
