import AppKit
import Foundation
import os

/// 外部协议链接（tg://、mailto: 等）交给系统应用打开（v0.8.96 件 2：从主窗口
/// 抽出，主窗口与网页应用窗口共用）。Sheet 而非 runModal——模态会冻住导航决策。
@MainActor
enum WebExternalLink {
    static func confirmAndOpen(_ url: URL, window: NSWindow?) {
        Log.agent.error("EXTERNAL HANDOFF entered for \(url.absoluteString, privacy: .public)")
        let appURL = NSWorkspace.shared.urlForApplication(toOpen: url)
        let bundle = appURL.flatMap(Bundle.init(url:))
        let appName = bundle?.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? bundle?.infoDictionary?["CFBundleName"] as? String
            ?? url.scheme?.uppercased()
            ?? String(localized: "the external application")

        guard let window else { return }

        guard appURL != nil else {
            let alert = NSAlert()
            alert.messageText = String(localized: "No application can open this link")
            alert.informativeText = String(localized: "Desire couldn't find an app registered for:\n\(url.absoluteString)")
            alert.beginSheetModal(for: window, completionHandler: nil)
            return
        }

        let alert = NSAlert()
        alert.messageText = String(localized: "Open \(appName)?")
        alert.informativeText = String(localized: "This page wants to open:\n\(url.absoluteString)")
        alert.addButton(withTitle: String(localized: "Open"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            NSWorkspace.shared.open(url)
        }
    }
}
