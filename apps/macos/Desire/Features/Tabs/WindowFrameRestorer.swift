import AppKit
import Dispatch
import os

/// 窗口 frame 还原（v0.8.52 批 1）：窗口挂载后按快照设置位置/尺寸。
///
/// 时序（实测 2026-11-11）：SwiftUI 建窗后要过一会儿才 attach NSWindow；
/// **多窗同时建窗时它还会在 ~1s 处自己做一次级联排列**——只设一次会被覆盖
/// 回去（E2E 实测两窗都回到默认级联位）。所以这里持有真实 NSWindow 引用
/// （由窗口标记在同一次挂载里给出，不靠 sessionKey 反查注册表），在 4 秒
/// 窗口内持续校正，一旦一致就收手（不跟用户的窗口拖动抢）。
@MainActor
enum WindowFrameRestorer {
    static func apply(window: NSWindow, sessionKey: String,
                      frame: WindowFrame?, cascade: Int = 0) {
        guard let frame else { return }
        Task { @MainActor in
            var applied = 0
            for attempt in 0..<7 {
                // 首轮立即套用：等 300ms 会让刚恢复的标签先按默认 900×600
                // 建好 webview（大窗启动时左上角先出现一块默认尺寸的页面，
                // 用户截图的白块就是这个时序）。后面几轮继续校正 SwiftUI
                // 自己的级联排列。
                if attempt > 0 {
                    try? await Task.sleep(for: .milliseconds(300 + attempt * 150))
                }
                let screens = NSScreen.screens.map { screen -> WindowFrame in
                    let visible = screen.visibleFrame
                    return WindowFrame(x: visible.origin.x, y: visible.origin.y,
                                       width: visible.size.width, height: visible.size.height)
                }
                let clamped = WindowRestoreCore.clampedFrame(
                    frame, screens: screens, cascadeIndex: cascade)
                let target = NSRect(x: clamped.x, y: clamped.y,
                                    width: clamped.width, height: clamped.height)
                let current = window.frame
                let matches = abs(current.origin.x - target.origin.x) <= 1
                    && abs(current.origin.y - target.origin.y) <= 1
                    && abs(current.size.width - target.size.width) <= 1
                    && abs(current.size.height - target.size.height) <= 1
                if matches {
                    if applied > 0 {
                        Log.tabs.info("window-restore: frame settled for \(sessionKey, privacy: .public) after \(applied, privacy: .public) apply(ies)")
                    }
                    nudgeContentLayout(window: window)
                    return
                }
                window.setFrame(target, display: true)
                applied += 1
            }
            if applied > 0 {
                Log.tabs.fault("window-restore: frame for \(sessionKey, privacy: .public) kept being reset (\(applied, privacy: .public) applies)")
            }
            nudgeContentLayout(window: window)
        }
    }

    /// 窗口从默认 900×600 还原到大尺寸后，SwiftUI/WebKit 的首次布局可能还停在
    /// 默认内容区（用户截图：页面左上角一块 900×558 纯白，四周是窗口底色）。
    /// 还原 frame 后连续补几轮布局——只标脏/布局，不改任何 frame（WebKit 全屏
    /// 期间不碰：全屏窗口由 WebKit 自己管几何）。
    @MainActor
    static func nudgeContentLayout(window: NSWindow) {
        for delay in [0.0, 0.12, 0.45, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak window] in
                guard let window, !window.styleMask.contains(.fullScreen) else { return }
                window.contentView?.needsLayout = true
                window.contentView?.layoutSubtreeIfNeeded()
            }
        }
    }
}
