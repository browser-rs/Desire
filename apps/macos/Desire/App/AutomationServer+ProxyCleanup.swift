import CoreFoundation
import Foundation

/// VideoPro 代理缓存清理策略与安全清理计划桥端点（v0.9.43 V-15）。
///
/// 路由（由 `AutomationServer.swift` 登记到 `route(_:)`）：
/// - `POST /video/proxies/cleanup/preview` `{policy?:{maxBytes?,maxAgeDays?,removeOrphans?,removeStale?}}`
/// - `POST /video/proxies/cleanup/apply` 同上 + `confirm:true`
extension AutomationServer {
    private static func proxyCleanupInt64(_ raw: Any?) -> Int64? {
        if let number = raw as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
            let value = number.doubleValue
            guard value.isFinite, value.rounded() == value,
                  value >= Double(Int64.min), value <= Double(Int64.max) else { return nil }
            return number.int64Value
        }
        if let value = raw as? Int64 { return value }
        if let value = raw as? Int { return Int64(value) }
        if let value = raw as? Double, value.isFinite, value.rounded() == value,
           value >= Double(Int64.min), value <= Double(Int64.max) {
            return Int64(value)
        }
        return nil
    }

    private static func proxyCleanupBool(_ raw: Any?) -> Bool? {
        if let number = raw as? NSNumber {
            guard CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
            return number.boolValue
        }
        return raw as? Bool
    }

    private static func proxyCleanupPolicy(from body: [String: Any])
        -> Result<ProxyCacheCleanupCore.CleanupPolicy?, ProxyCacheCleanupCore.Failure> {
        guard let raw = body["policy"], !(raw is NSNull) else { return .success(nil) }
        guard let dict = raw as? [String: Any] else { return .failure(.invalidPolicy) }
        var policy = ProxyCacheCleanupCore.CleanupPolicy()
        if let value = dict["maxBytes"] {
            guard let parsed = proxyCleanupInt64(value) else { return .failure(.invalidPolicy) }
            policy.maxBytes = parsed
        }
        if let value = dict["maxAgeDays"] {
            guard let parsed = proxyCleanupInt64(value),
                  parsed >= Int64(Int.min), parsed <= Int64(Int.max) else {
                return .failure(.invalidPolicy)
            }
            policy.maxAgeDays = Int(parsed)
        }
        if let value = dict["removeOrphans"] {
            guard let parsed = proxyCleanupBool(value) else { return .failure(.invalidPolicy) }
            policy.removeOrphans = parsed
        }
        if let value = dict["removeStale"] {
            guard let parsed = proxyCleanupBool(value) else { return .failure(.invalidPolicy) }
            policy.removeStale = parsed
        }
        return .success(policy)
    }

    /// `POST /video/proxies/cleanup/preview`：只读扫描并返回清理计划（路径/字节/原因/计数）。
    static func videoProxyCleanupPreview(_ body: [String: Any]) async -> [String: Any] {
        switch proxyCleanupPolicy(from: body) {
        case .failure(let failure):
            return ProxyCacheCleanupService.failurePayload(failure)
        case .success(let policyOverride):
            return await ProxyCacheCleanupService.preview(policyOverride: policyOverride)
        }
    }

    /// `POST /video/proxies/cleanup/apply`：必须 `confirm:true`；确认后重新扫描计划并逐项删除。
    static func videoProxyCleanupApply(_ body: [String: Any]) async -> [String: Any] {
        guard ((body["confirm"] as? Bool) ?? false) else {
            return ProxyCacheCleanupService.failurePayload(.confirmRequired)
        }
        switch proxyCleanupPolicy(from: body) {
        case .failure(let failure):
            return ProxyCacheCleanupService.failurePayload(failure)
        case .success(let policyOverride):
            return await ProxyCacheCleanupService.apply(
                policyOverride: policyOverride, confirm: true)
        }
    }
}
