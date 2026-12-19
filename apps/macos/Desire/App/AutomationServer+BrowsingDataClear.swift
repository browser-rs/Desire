import AppKit
import Foundation
import SwiftUI

/// 清除浏览数据作用域桥（v0.9.45 B-16）。
///
/// 端点：`POST /privacy/clear`
/// Body：现有键 `range?` / `cookies?` / `cache?` / `storage?` / `history?` 不变，
/// 增加可选 `scope`（`default` / `profile:<uuid>` / `container:<uuid>` / `webapp:<uuid>`）。
/// 省略 `scope` 时默认当前 active scope（当前档案存在则 `profile:<active>`，否则 `default`）；
/// 显式 `scope:"default"` 只清 default store/default 历史。
///
/// 成功响应保留原键 `ok/range/types/historyRemoved`，并新增
/// `scope/scopeTitle/webDataCompleted/webKitTypesCleared/historyCleared/historySkipped/warnings`。
/// 失败形状：`{ok:false, code:"...", error:"Error: ..."}`，错误码
/// `invalid-scope` / `scope-unavailable` / `nothing-selected` / `clear-busy`。
///
/// 集成到共享 `AutomationServer.swift`（本项不改该文件）：
/// 把现有 `case ("POST", "/privacy/clear"): ...` 整段替换为
///   case ("POST", "/privacy/clear"):
///       return try Self.json(await Self.privacyClearScoped(body))
/// 并更新 `ep("POST", "/privacy/clear", ...)` 参数/说明。
///
/// 离屏快照：`browsingdataclear`（`browsingDataClearSnapshot(name:width:height:)` 或
/// 在 `AutomationServer+V0945Fixtures.swift` 中用 `BrowsingDataClearFixtureView()`）。
extension AutomationServer {
    private static func privacyClearFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    static func privacyClearScoped(_ body: [String: Any]) async -> [String: Any] {
        let scope: BrowsingDataClearCore.Scope
        if let rawScope = body["scope"], !(rawScope is NSNull) {
            guard let raw = rawScope as? String,
                  let parsed = BrowsingDataClearCore.Scope.parse(raw) else {
                return privacyClearFailure(BrowsingDataClearFailure.invalidScope.rawValue)
            }
            scope = parsed
        } else {
            scope = BrowsingDataClearService.defaultScope()
        }

        let range: BrowsingDataClearCore.Range
        let rangeEcho: String
        if let rawRange = Self.string(body, "range"),
           let parsedRange = BrowsingDataClearCore.Range.parse(rawRange) {
            range = parsedRange
            rangeEcho = rawRange
        } else {
            // 与旧 /privacy/clear 行为一致：缺省/未知 range 按全部时间处理。
            range = .allTime
            rangeEcho = "allTime"
        }

        let cookies = body["cookies"] as? Bool ?? true
        let cache = body["cache"] as? Bool ?? true
        let storage = body["storage"] as? Bool ?? true
        let history = body["history"] as? Bool ?? true
        let request = BrowsingDataClearCore.Request(
            scope: scope, cookies: cookies, cache: cache,
            storage: storage, history: history, range: range)

        let activeProfileID = ProfileStore.shared.activeProfileID
        switch await BrowsingDataClearService.shared.clear(
            request, activeProfileID: activeProfileID) {
        case .failure(let error):
            return privacyClearFailure(error.rawValue)
        case .success(let receipt):
            let requestedPlan = BrowsingDataClearCore.classify(request)
            let payload: [String: Any] = [
                "ok": true,
                "range": rangeEcho,
                "types": requestedPlan.webKitTypes,
                "historyRemoved": receipt.historyRemoved,
                "scope": receipt.scope.rawValue,
                "scopeTitle": receipt.scopeTitle,
                "webDataCompleted": receipt.webDataCompleted,
                "webKitTypesCleared": receipt.webKitTypesCleared,
                "historyCleared": receipt.historyCleared,
                "historySkipped": receipt.historySkipped ?? NSNull(),
                "warnings": receipt.warnings,
            ]
            return payload
        }
    }

    /// 固定离屏夹具渲染（`browsingdataclear`），由 `panelSnapshot`/V0945 fixtures 调用。
    static func browsingDataClearSnapshot(name: String, width: CGFloat?,
                                          height: CGFloat?) async -> [String: Any]? {
        guard name == "browsingdataclear" else { return nil }
        let defaultSize = NSSize(width: 720, height: 560)
        let size = NSSize(width: max(360, width ?? defaultSize.width),
                          height: max(320, height ?? defaultSize.height))
        let host = NSHostingView(
            rootView: AnyView(BrowsingDataClearFixtureView()
                .appAccent(AppAccent.current)
                .frame(width: size.width, height: size.height)))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
            ?? NSApp.effectiveAppearance
        host.layoutSubtreeIfNeeded()
        for _ in 0..<6 {
            try? await Task.sleep(for: .milliseconds(70))
            host.needsLayout = true
            host.layoutSubtreeIfNeeded()
        }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            return ["error": "bitmap alloc failed"]
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            return ["error": "encode failed"]
        }
        let path = AutomationOutput.path("desire_browsingdataclear_panel.png")
        do {
            try png.write(to: URL(fileURLWithPath: path))
        } catch {
            return ["error": "write failed"]
        }
        return [
            "path": path,
            "width": rep.pixelsWide,
            "height": rep.pixelsHigh,
            "scope": "profile:\(BrowsingDataClearFixtureView.profileID.uuidString)",
            "scopeTitle": "Work profile",
            "confirmationTitle": "Clear Work profile",
            "warnings": ["shared-session", "web-data-timeout"],
            "historySkipped": "not-applicable",
        ]
    }
}
