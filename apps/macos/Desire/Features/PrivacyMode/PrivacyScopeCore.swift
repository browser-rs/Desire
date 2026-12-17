import Foundation

/// 隐私控件作用域矩阵（v0.9.32 B-03，Foundation-only，进 harness）。
///
/// 事实表与 `PrivacyModeStore`/WebView/WebApp 接线同源：浏览器普通/无痕/访客/
/// 容器标签与 WebApp 应用窗接收 Cookie 策略（已注册窗口即时）和 WebRTC JS 限制
/// （新页面/重载）；扩展宿主与离屏助手不是用户浏览上下文，明确标未应用。
nonisolated enum PrivacyScopeCore {
    enum Target: String, Codable, Equatable, CaseIterable, Sendable {
        case browserTab = "browserTab"
        case incognitoTab = "incognitoTab"
        case guestWindow = "guestWindow"
        case containerTab = "containerTab"
        case webApp = "webApp"
        case extensionHost = "extensionHost"
        case offscreenHelper = "offscreenHelper"
    }

    enum Control: String, Codable, Equatable, CaseIterable, Sendable {
        case cookiePolicy = "cookiePolicy"
        case webRTCBlock = "webRTCBlock"
        case trackingProtection = "trackingProtection"
        case httpsUpgrade = "httpsUpgrade"
        case clearData = "clearData"
    }

    enum Timing: String, Codable, Equatable, Sendable {
        case atCreation = "atCreation"
        case newPages = "newPages"
        case currentAndNew = "currentAndNew"
        case notApplied = "notApplied"
    }

    struct Row: Codable, Equatable, Sendable {
        var control: Control
        var target: Target
        var timing: Timing
        var note: String
    }

    struct Matrix: Codable, Equatable, Sendable {
        var rows: [Row]
        var limitations: [String]

        func row(_ control: Control, _ target: Target) -> Row? {
            rows.first { $0.control == control && $0.target == target }
        }

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "version": 1,
                "controls": Control.allCases.map(\.rawValue),
                "targets": Target.allCases.map(\.rawValue),
                "rows": rows.map { row -> [String: Any] in
                    ["control": row.control.rawValue,
                     "target": row.target.rawValue,
                     "timing": row.timing.rawValue,
                     "note": row.note]
                },
                "limitations": limitations,
            ]
        }
    }

    static let limitations: [String] = [
        "third-party-cookies-webkit-default",
        "webrtc-js-level-not-network-kill-switch",
    ]

    static let matrix: Matrix = {
        var rows: [Row] = []
        for control in Control.allCases {
            for target in Target.allCases {
                let (timing, note) = entry(control: control, target: target)
                rows.append(Row(control: control, target: target,
                                timing: timing, note: note))
            }
        }
        return Matrix(rows: rows, limitations: limitations)
    }()

    private static func entry(control: Control, target: Target)
        -> (Timing, String) {
        let isolatedTarget: Bool = target == .extensionHost || target == .offscreenHelper
        switch control {
        case .cookiePolicy:
            if isolatedTarget {
                return (.notApplied, target == .extensionHost
                        ? "extension-host-isolated" : "offscreen-helper-isolated")
            }
            if target == .webApp {
                return (.currentAndNew, "webapp-window-registered")
            }
            return (.currentAndNew, "registered-pages")
        case .webRTCBlock:
            if isolatedTarget {
                return (.notApplied, target == .extensionHost
                        ? "extension-host-isolated" : "offscreen-helper-isolated")
            }
            return (.newPages, "js-script-at-creation")
        case .trackingProtection:
            if isolatedTarget {
                return (.notApplied, target == .extensionHost
                        ? "extension-host-isolated" : "offscreen-helper-isolated")
            }
            return (.newPages, "content-blocker-rules")
        case .httpsUpgrade:
            if isolatedTarget {
                return (.notApplied, target == .extensionHost
                        ? "extension-host-isolated" : "offscreen-helper-isolated")
            }
            if target == .webApp {
                return (.notApplied, "webapp-not-covered")
            }
            return (.newPages, "browser-navigation-only")
        case .clearData:
            if target == .extensionHost {
                return (.notApplied, "extension-storage-separate")
            }
            if target == .offscreenHelper {
                return (.notApplied, "helper-temporary-store")
            }
            switch target {
            case .browserTab:
                return (.currentAndNew, "default-profile-container-stores")
            case .incognitoTab, .guestWindow:
                return (.currentAndNew, "temporary-data-store")
            case .containerTab:
                return (.currentAndNew, "default-profile-container-stores")
            case .webApp:
                return (.currentAndNew, "isolated-webapp-store")
            case .extensionHost, .offscreenHelper:
                return (.notApplied, "extension-host-isolated")
            }
        }
    }
}
