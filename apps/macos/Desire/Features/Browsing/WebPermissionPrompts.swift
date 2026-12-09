import AppKit
import WebKit

/// 网页权限提示（v0.8.96 件 1）：主窗口与网页应用窗口共用一套。
///
/// 决定存 `PermissionStore`——隐私页的权限矩阵与站点控制里改的就是它；
/// 记住过一次的站点不再弹。没记住时弹 sheet 问一次（"记住这个决定"勾选）。
@MainActor
enum WebPermissionPrompts {
    /// 摄像头 / 麦克风（`WKMediaCaptureType` → 权限类型；`cameraAndMicrophone` 单独一条）。
    static func mediaCapture(origin: WKSecurityOrigin,
                             type: WKMediaCaptureType,
                             window: NSWindow?,
                             store: PermissionStore,
                             decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let pType: PermissionType = switch type {
        case .camera: .camera
        case .microphone: .microphone
        case .cameraAndMicrophone: .cameraAndMicrophone
        @unknown default: .camera
        }
        let host = origin.host
        if let saved = store.decision(for: host, type: pType) {
            decisionHandler(saved == .allow ? .grant : .deny)
            return
        }
        let deviceName: String = switch type {
        case .camera: String(localized: "Camera")
        case .microphone: String(localized: "Microphone")
        case .cameraAndMicrophone: String(localized: "Camera and Microphone")
        @unknown default: String(localized: "Media Device")
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "\(host) wants to access your \(deviceName)")
        alert.informativeText = String(localized: "Allow this website to access your \(deviceName)?")
        alert.addButton(withTitle: String(localized: "Allow"))
        alert.addButton(withTitle: String(localized: "Deny"))
        let checkbox = NSButton(checkboxWithTitle: String(localized: "Remember this decision"),
                                target: nil, action: nil)
        alert.accessoryView = checkbox
        // PERF-6：sheet 异步 + 无窗口兜底拒绝（后台页面不弹 app 模态）。
        guard let window else {
            decisionHandler(.deny)
            return
        }
        alert.beginSheetModal(for: window) { response in
            let granted = response == .alertFirstButtonReturn
            if checkbox.state == .on {
                store.set(host: host, type: pType, decision: granted ? .allow : .deny)
            }
            decisionHandler(granted ? .grant : .deny)
        }
    }

    /// 站点通知（v0.9.8 件 ①-1）：与摄像头/定位同一套 sheet 样式。
    /// `completion(granted, remembered)`；没勾记住时由调用方决定临时状态。
    static func notifications(host: String,
                              window: NSWindow?,
                              store: PermissionStore,
                              completion: @escaping (_ granted: Bool, _ remembered: Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = String(localized: "\(host) wants to send notifications")
        alert.informativeText = String(localized: "Allow this website to show notifications while Desire is running? Background push is not supported.")
        alert.addButton(withTitle: String(localized: "Allow"))
        alert.addButton(withTitle: String(localized: "Deny"))
        let checkbox = NSButton(checkboxWithTitle: String(localized: "Remember this decision"),
                                target: nil, action: nil)
        alert.accessoryView = checkbox
        guard let window else {
            completion(false, false)
            return
        }
        alert.beginSheetModal(for: window) { response in
            let granted = response == .alertFirstButtonReturn
            completion(granted, checkbox.state == .on)
        }
    }

    /// 定位。
    static func geolocation(origin: WKSecurityOrigin,
                            window: NSWindow?,
                            store: PermissionStore,
                            decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let host = origin.host
        if let saved = store.decision(for: host, type: .geolocation) {
            decisionHandler(saved == .allow ? .grant : .deny)
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "\(host) wants to access your location")
        alert.informativeText = String(localized: "Allow this website to access your location?")
        alert.addButton(withTitle: String(localized: "Allow"))
        alert.addButton(withTitle: String(localized: "Deny"))
        let checkbox = NSButton(checkboxWithTitle: String(localized: "Remember this decision"),
                                target: nil, action: nil)
        alert.accessoryView = checkbox
        // PERF-6：sheet 异步 + 无窗口兜底拒绝（后台页面不弹 app 模态）。
        guard let window else {
            decisionHandler(.deny)
            return
        }
        alert.beginSheetModal(for: window) { response in
            let granted = response == .alertFirstButtonReturn
            if checkbox.state == .on {
                store.set(host: host, type: .geolocation, decision: granted ? .allow : .deny)
            }
            decisionHandler(granted ? .grant : .deny)
        }
    }
}
