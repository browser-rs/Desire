import Foundation

/// Web Inspector 的可检查性（v0.8.94 件 6，DEVTOOLS2 决策稿 §4）。
///
/// 公开 API `WKWebView.isInspectable`（macOS 13.3+）打开后，Safari 的「开发」菜单
/// 里才列得出本应用的页面——这是决策稿选的 A 路线（真调试器，不自绘）。口径：
/// - **Debug 构建**与 **`--automation` 实例**默认开（开发/测试要真调试）；
/// - **Release 默认关**（不扩大用户侧零信任面），设置 → Developer 可手动打开。
///
/// 纯判定进 harness（`isEnabled(prefOn:debugBuild:automation:)`）。
nonisolated enum InspectorAccess {
    /// 设置 → Developer 的开关（Release 用户唯一入口）。
    static let prefKey = "dev.webInspector"

    #if DEBUG
    static let isDebugBuild = true
    #else
    static let isDebugBuild = false
    #endif

    static var isAutomation: Bool {
        CommandLine.arguments.contains("--automation")
    }

    /// 纯判定：任一来源为真即可检查。
    static func isEnabled(prefOn: Bool, debugBuild: Bool, automation: Bool) -> Bool {
        prefOn || debugBuild || automation
    }

    static var current: Bool {
        isEnabled(prefOn: AppPrefs.defaults.bool(forKey: prefKey),
                  debugBuild: isDebugBuild,
                  automation: isAutomation)
    }

    /// 桥 `/diag/health` 的诊断视图。
    static var healthState: [String: Any] {
        ["enabled": current,
         "debugBuild": isDebugBuild,
         "automation": isAutomation,
         "preference": AppPrefs.defaults.bool(forKey: prefKey)]
    }
}
