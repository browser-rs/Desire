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
    /// Agent 工作台模式复用标准窗口 chrome（与设置页一致）：显示原生
    /// toolbar 标题/侧栏开关，不再把 titlebar 透明化并把 title 清空。
    /// 浏览器模式保持原隐藏标题栏（自绘标签栏/工具栏贴顶）。
    var standardChrome: Bool = false

    func makeNSView(context: Context) -> NSView {
        // **不能用"async 后查一次 view.window"**——慢盘/慢窗口服务器（CI
        // runner）上此刻视图可能还没进窗口层级，静默 return 后 attach 永不
        // 发生：标签页管理器挂不上，/navigate 全部 "no such tab"（0.7.0
        // 发版 CI 三连红才现形）。改为 viewDidMoveToWindow 生命周期驱动，
        // 视图何时进窗口就何时触发。
        let probe = AttachProbe()
        context.coordinator.standardChrome = standardChrome
        probe.onWindow = { window in
            onWindow?(window)
            context.coordinator.protect(window: window, onBecomeKey: onBecomeKey)
        }
        return probe
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.setStandardChrome(standardChrome)
    }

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
        var standardChrome = false
        /// True while a fullscreen enter/exit ANIMATION is running. macOS
        /// intentionally strips .fullSizeContentView mid-transition; our
        /// styleMask observer must NOT put it back during that window or
        /// the layout jumps mid-animation (visible tearing).
        private var inFullscreenTransition = false
        private var fullscreenObservers: [NSObjectProtocol] = []

        func setStandardChrome(_ standard: Bool) {
            guard standardChrome != standard else { return }
            standardChrome = standard
            if let window = protectedWindow { applyChrome(window) }
        }

        func protect(window: NSWindow, onBecomeKey: (() -> Void)?) {
            protectedWindow = window
            // 同时禁止手动「显示标签栏」/窗口合并，避免与浏览器标签栏重复。
            window.tabbingMode = .disallowed
            // 关掉 macOS 的窗口级还原（NSPersistentUI）：实测它会把关掉的
            // 窗口在下次启动"复活"（App 自己有会话恢复，这份重复的窗口集
            // 只会制造幽灵窗口与 session-index 污染）。
            window.isRestorable = false
            // **封闭实例不写真实偏好里的窗口位置**：SwiftUI 的 Window 场景存窗口位置
            // （"NSWindow Frame main-AppWindow-1"）走 UserDefaults.standard、绕过 AppPrefs 的
            // 隔离域——实例把自己居中的 900×632 写进了用户的主窗口记忆。
            // 入口在 DesireApp.init 里整体掐断（HermeticWindowAutosave；2026-11-30 那版
            // "KVO 听名字、变了再清"是死的——setFrameAutosaveName: 返回 Bool，不自动通知）。
            // 这里补两件事：窗口自己的类若覆写了这两个方法，单独替换一份；进窗口时
            // 已经挂着名字的（之前实例的窗口）摘掉。
            if AppPrefs.isIsolated {
                HermeticWindowAutosave.neutralize(window)
                let previous = window.frameAutosaveName
                if !previous.isEmpty {
                    _ = window.setFrameAutosaveName("")
                    Log.app.info("hermetic: window frame autosave name removed (was '\(previous, privacy: .public)')")
                }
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

            // 窗口尺寸变化后给 hosting view 补一轮布局（v0.9.2 件 15）：窗口
            // 还原/缩放与 SwiftUI 首轮布局的时序会让标签的 WKWebView 停在启动
            // 时的默认 900×558，页面还没画出来时露出一块纯白、四周是窗口底色
            // （用户截图实证）。SwiftUI 自己的 resize 布局大多数时候够用，这里
            // 只做幂等兜底：标脏 + 立即布局，不动任何 frame。
            let nudgeContentLayout: (Bool) -> Void = { [weak window] force in
                guard let content = window?.contentView else { return }
                content.needsLayout = true
                // 连续 resize 事件只标脏（AppKit 下一轮自然会布局）；收尾与
                // 启动后的两次兜底同步跑一轮，确保 representable 拿到新尺寸。
                if force { content.layoutSubtreeIfNeeded() }
            }
            fullscreenObservers.append(center.addObserver(
                forName: NSWindow.didResizeNotification, object: window, queue: .main
            ) { _ in nudgeContentLayout(false) })
            fullscreenObservers.append(center.addObserver(
                forName: NSWindow.didEndLiveResizeNotification, object: window, queue: .main
            ) { _ in nudgeContentLayout(true) })
            DispatchQueue.main.async { nudgeContentLayout(true) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { nudgeContentLayout(true) }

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
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }
            if standardChrome {
                // 与默认 SwiftUI NavigationSplitView 窗口一致：fullSizeContentView
                // + 非透明 titlebar。透明 titlebar 会让滚动内容直接从 header
                // 透出来，且与默认窗口的列分隔/滚动边缘效果不符。
                if window.titlebarAppearsTransparent {
                    window.titlebarAppearsTransparent = false
                }
                if window.titleVisibility != .visible {
                    window.titleVisibility = .visible
                }
                if window.title.isEmpty {
                    window.title = "Agent"
                }
                return
            }
            if !window.titlebarAppearsTransparent {
                window.titlebarAppearsTransparent = true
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
