import Foundation

/// Cookie 策略的诚实化约定（v0.9.7 件 ①-1，Foundation-only）。
///
/// 实测（2026-12-09，WKWebView + 跨站 iframe）：WebKit **默认就拦第三方
/// Cookie**，`WKHTTPCookieStore.CookiePolicy` 只有 allow/disallow，无法用
/// `.always` 把第三方 Cookie 放回来。因此设置页不该承诺一个引擎做不到的
/// 「阻止第三方」开关；本版把文案改成「WebKit 默认阻止」，只保留
/// allow/block-all 的真实效果，并让追踪保护默认开启。
nonisolated enum CookiePolicyCore {
    /// 追踪保护缺省值（新装/从未设置过 = 开；显式关 = 保持关）。
    static func trackingProtectionDefault(stored: Any?) -> Bool {
        (stored as? Bool) ?? true
    }
}
