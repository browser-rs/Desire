import AppKit
import SwiftUI

/// 表单预览窗口（v0.9.5 件 3-1）：用**非模态 NSWindow** 承载审查界面，而不是
/// SwiftUI `.sheet`——模态 sheet 会让 AppKit 在 `terminate:` 前直接拒绝退出
/// （日志 "App termination blocked by modal sheet"，2026-12-09 实测：预览开着时
/// ⌘Q/桥退出永久挂住，连 applicationShouldTerminate 都不会被调用）。
/// 非模态窗口还能让用户对照页面逐项确认。
@MainActor
final class FormFillPreviewWindowController: NSObject, NSWindowDelegate {
    static let shared = FormFillPreviewWindowController()

    private var window: NSWindow?
    private weak var store: FormFillPreviewStore?

    private override init() { super.init() }

    func present(store: FormFillPreviewStore) {
        self.store = store
        if let window {
            // 内容由 @ObservedObject 自动刷新；已开着就提到前面。
            if NSApp.isActive {
                window.makeKeyAndOrderFront(nil)
            } else {
                window.orderFront(nil)
            }
            return
        }
        let hosting = NSHostingController(rootView: FormFillPreviewSheet(store: store))
        let window = NSWindow(contentViewController: hosting)
        window.title = String(localized: "Review Form Fill")
        window.styleMask = [.titled, .closable, .resizable]
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.setContentSize(NSSize(width: 720, height: 600))
        window.center()
        window.delegate = self
        self.window = window
        if NSApp.isActive {
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFront(nil)
        }
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        store?.windowDidClose()
        window = nil
    }
}
