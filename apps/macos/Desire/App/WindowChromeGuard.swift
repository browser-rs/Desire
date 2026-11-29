import AppKit
import os
import SwiftUI

struct WindowChromeGuard: NSViewRepresentable {
    /// Fired on the host window's every `didBecomeKey`. Used to re-bind
    /// per-window state (the AI tool surface's TabManager) so the agent and
    /// window-scoped tools always target the ACTIVE window.
    /// Fired once the host window resolves — lets the view scope app-wide
    /// command broadcasts to the KEY window only.
    var onWindow: ((NSWindow) -> Void)? = nil
    var onBecomeKey: (() -> Void)? = nil

    func makeNSView(context: Context) -> NSView {
        // **不能用"async 后查一次 view.window"**——慢盘/慢窗口服务器（CI
        // runner）上此刻视图可能还没进窗口层级，静默 return 后 attach 永不
        // 发生：标签页管理器挂不上，/navigate 全部 "no such tab"（0.7.0
        // 发版 CI 三连红才现形）。改为 viewDidMoveToWindow 生命周期驱动，
        // 视图何时进窗口就何时触发。
        let probe = AttachProbe()
        probe.onWindow = { window in
            onWindow?(window)
            context.coordinator.protect(window: window, onBecomeKey: onBecomeKey)
        }
        return probe
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    /// 进窗口层级即触发一次 onWindow（viewDidMoveToWindow 对"晚挂载"可靠）。
    private final class AttachProbe: NSView {
        var onWindow: ((NSWindow) -> Void)?
        private var fired = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard !fired, let window else { return }
            fired = true
            onWindow?(window)
        }
    }

    final class Coordinator {
        private var observations: [NSKeyValueObservation] = []
        private var keyObserver: NSObjectProtocol?
        private weak var protectedWindow: NSWindow?
        /// True while a fullscreen enter/exit ANIMATION is running. macOS
        /// intentionally strips .fullSizeContentView mid-transition; our
        /// styleMask observer must NOT put it back during that window or
        /// the layout jumps mid-animation (visible tearing).
        private var inFullscreenTransition = false
        private var fullscreenObservers: [NSObjectProtocol] = []

        func protect(window: NSWindow, onBecomeKey: (() -> Void)?) {
            protectedWindow = window
            // 关掉 macOS 的窗口级还原（NSPersistentUI）：实测它会把关掉的
            // 窗口在下次启动"复活"（App 自己有会话恢复，这份重复的窗口集
            // 只会制造幽灵窗口与 session-index 污染）。
            window.isRestorable = false
            // **封闭实例不写真实偏好里的窗口位置**：SwiftUI 的 Window 场景自己给
            // 窗口挂了 frameAutosaveName（"NSWindow Frame main-AppWindow-1"），它走
            // UserDefaults.standard、绕过 AppPrefs 的隔离域——实例把自己居中的
            // 900×632 写进了用户的主窗口记忆（2026-11-30 偏好指纹核对逮到）。
            // 独立 bundle id 的 SwiftUI 探针对照：不清名 → 启动即落盘；清名 → 域里
            // 没有这个键。SwiftUI 之后若重新挂名，KVO 再清一次。
            if AppPrefs.isIsolated {
                let previous = window.frameAutosaveName
                _ = window.setFrameAutosaveName("")
                Logger(subsystem: "me.siwi.Desire", category: "launch").info(
                    "hermetic: window frame autosave cleared (was '\(previous, privacy: .public)')")
                observations.append(window.observe(\.frameAutosaveName, options: [.new]) { wv, _ in
                    guard !wv.frameAutosaveName.isEmpty else { return }
                    _ = wv.setFrameAutosaveName("")
                    Logger(subsystem: "me.siwi.Desire", category: "launch").info(
                        "hermetic: window frame autosave re-cleared")
                })
            }
            let center = NotificationCenter.default
            fullscreenObservers.append(center.addObserver(
                forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main
            ) { [weak self] _ in self?.inFullscreenTransition = true })
            fullscreenObservers.append(center.addObserver(
                forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main
            ) { [weak self] _ in self?.inFullscreenTransition = true })
            fullscreenObservers.append(center.addObserver(
                forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main
            ) { [weak self] _ in self?.inFullscreenTransition = false })
            fullscreenObservers.append(center.addObserver(
                forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main
            ) { [weak self] _ in
                self?.inFullscreenTransition = false
                if let w = self?.protectedWindow { self?.applyChrome(w) }
            })

            applyChrome(window)

            observations.append(
                window.observe(\.titlebarAppearsTransparent, options: [.new]) { [weak self] wv, _ in
                    DispatchQueue.main.async { self?.applyChrome(wv) }
                }
            )
            observations.append(
                window.observe(\.styleMask, options: [.new]) { [weak self] wv, _ in
                    DispatchQueue.main.async {
                        guard self?.inFullscreenTransition != true else { return }
                        self?.applyChrome(wv)
                    }
                }
            )
            observations.append(
                window.observe(\.titleVisibility, options: [.new]) { [weak self] wv, _ in
                    DispatchQueue.main.async { self?.applyChrome(wv) }
                }
            )

            if let onBecomeKey {
                keyObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.didBecomeKeyNotification,
                    object: window,
                    queue: .main
                ) { _ in
                    onBecomeKey()
                }
            }
        }

        func teardown() {
            if let observer = keyObserver {
                NotificationCenter.default.removeObserver(observer)
                keyObserver = nil
            }
            fullscreenObservers.forEach { NotificationCenter.default.removeObserver($0) }
            fullscreenObservers.removeAll()
            observations.removeAll()
        }

        private func applyChrome(_ window: NSWindow) {
            // Mid-transition the mask is the SYSTEM's business; re-applying
            // here is what caused the fullscreen tearing. The didExit
            // handler re-runs this once the animation has settled.
            if inFullscreenTransition || window.styleMask.contains(.fullScreen) {
                return
            }
            if !window.titlebarAppearsTransparent {
                window.titlebarAppearsTransparent = true
            }
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }
            if window.titleVisibility != .hidden {
                window.titleVisibility = .hidden
            }
            if !window.title.isEmpty {
                window.title = ""
            }
        }
    }
}
