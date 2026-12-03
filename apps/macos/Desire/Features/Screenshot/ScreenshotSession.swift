//
//  ScreenshotSession.swift
//  Desire
//
//  Created by mankong on 2026/7/5.
//

import AppKit
import ScreenCaptureKit

/// Borderless panel subclass that can become the key window.
///
/// `NSPanel` with `[.borderless, .fullSizeContentView]` returns `false` for
/// `canBecomeKey` by default — without overriding it, `makeFirstResponder`
/// silently fails and keyboard input (text annotation field, Cmd+Z undo, Esc
/// cancel) never reaches the overlay.
final class ScreenshotPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Orchestrator for the screenshot flow: permission check → screen capture → overlay → result.
/// Caseless namespace (per Plan agent S4). Holds session state in a private `Holder`.
///
/// 两种模式（v0.8.91 件 3）：**区域**（截整屏 → 框选）与**窗口**（拾取器悬停高亮 →
/// 单窗口截图 → 进同一个标注 overlay，选区预置为整窗）。两者用 Space 互切。
enum ScreenshotSession {
    private final class Holder {
        weak var panel: NSPanel?
        weak var pickerPanel: NSPanel?
        var browserKeyWindow: NSWindow?
    }
    private static let holder = Holder()

    /// 当前截图会话占用的窗口号——桥列窗口、拾取器列窗口时都要排除它们自己。
    @MainActor
    static var activeOverlayWindowIDs: Set<CGWindowID> {
        var ids: Set<CGWindowID> = []
        for panel in [holder.panel, holder.pickerPanel].compactMap({ $0 }) {
            ids.insert(CGWindowID(panel.windowNumber))
        }
        return ids
    }

    // MARK: - 区域模式

    @MainActor
    static func start(
        saveFolder: URL,
        onResult: @escaping (ScreenshotResult) -> Void
    ) {
        guard ensurePermission() else { return }
        guard let screen = targetScreen() else {
            onResult(.cancelled)
            return
        }
        holder.browserKeyWindow = NSApp.keyWindow
        beginRegion(on: screen, saveFolder: saveFolder, onResult: onResult)
    }

    // MARK: - 窗口模式（v0.8.91）

    @MainActor
    static func startWindow(
        saveFolder: URL,
        onResult: @escaping (ScreenshotResult) -> Void
    ) {
        guard ensurePermission() else { return }
        guard let screen = targetScreen() else {
            onResult(.cancelled)
            return
        }
        holder.browserKeyWindow = NSApp.keyWindow
        showWindowPicker(on: screen, saveFolder: saveFolder, onResult: onResult)
    }

    @MainActor
    private static func targetScreen() -> NSScreen? {
        NSApp.keyWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Permission: preflight first; if missing, request and prompt (permission
    /// only takes effect on the next launch, so we never capture immediately
    /// after a fresh grant — that would yield a black image).
    @MainActor
    @discardableResult
    private static func ensurePermission() -> Bool {
        guard ScreenshotCapture.hasPermission else {
            let granted = ScreenshotCapture.requestPermission()
            if granted {
                showAlert(
                    title: String(localized: "Screenshot"),
                    message: String(localized: "Permission granted. Trigger the screenshot shortcut again to capture."),
                    buttonTitle: String(localized: "OK")
                )
            } else {
                showAlert(
                    title: String(localized: "Screenshot"),
                    message: String(localized: "Screen Recording permission is required. Open System Settings → Privacy & Security → Screen Recording."),
                    buttonTitle: String(localized: "Open Settings")
                ) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            return false
        }
        return true
    }

    @MainActor
    private static func beginRegion(
        on screen: NSScreen,
        saveFolder: URL,
        onResult: @escaping (ScreenshotResult) -> Void
    ) {
        // Capture the screen async, then show the overlay.
        Task {
            guard let image = await ScreenshotCapture.captureScreen(screen) else {
                onResult(.cancelled)
                return
            }
            showOverlay(image: image, on: screen, rect: screen.frame, preselected: false,
                        saveFolder: saveFolder, onResult: onResult)
        }
    }

    // MARK: - Overlay

    @MainActor
    private static func showOverlay(
        image: NSImage,
        on screen: NSScreen,
        rect: CGRect,
        preselected: Bool,
        saveFolder: URL,
        onResult: @escaping (ScreenshotResult) -> Void
    ) {
        let panel = makePanel(contentRect: rect)
        let view = ScreenshotOverlayView(frame: NSRect(origin: .zero, size: rect.size),
                                         capturedImage: image, saveFolder: saveFolder)
        view.onResult = { result in
            end(result, panel: panel, onResult: onResult)
        }
        // Space → 窗口模式：只换面板，会话不结束（不回调 onResult）。
        view.onSwitchToWindow = {
            panel.orderOut(nil)
            if holder.panel === panel { holder.panel = nil }
            showWindowPicker(on: screen, saveFolder: saveFolder, onResult: onResult)
        }
        panel.contentView = view
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(view)

        holder.panel = panel
        if preselected {
            view.selectAllForEditing()
        }
    }

    @MainActor
    private static func makePanel(contentRect: CGRect) -> ScreenshotPanel {
        let panel = ScreenshotPanel(
            contentRect: contentRect,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        return panel
    }

    @MainActor
    private static func end(_ result: ScreenshotResult, panel: NSPanel, onResult: @escaping (ScreenshotResult) -> Void) {
        panel.orderOut(nil)
        if holder.panel === panel { holder.panel = nil }
        if holder.pickerPanel === panel { holder.pickerPanel = nil }
        // Restore the browser window as key so Cmd+L / Cmd+T / Cmd+R work after the session.
        holder.browserKeyWindow?.makeKey()
        holder.browserKeyWindow = nil
        onResult(result)
    }

    // MARK: - 窗口拾取

    @MainActor
    private static func showWindowPicker(
        on screen: NSScreen,
        saveFolder: URL,
        onResult: @escaping (ScreenshotResult) -> Void
    ) {
        let panel = makePanel(contentRect: screen.frame)
        let view = WindowPickerOverlayView(screenFrame: screen.frame)
        panel.contentView = view
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(view)
        holder.pickerPanel = panel

        view.onPick = { target in
            captureAndEdit(target, fallbackScreen: screen, picker: panel,
                           saveFolder: saveFolder, onResult: onResult)
        }
        view.onSwitchToRegion = {
            panel.orderOut(nil)
            if holder.pickerPanel === panel { holder.pickerPanel = nil }
            beginRegion(on: screen, saveFolder: saveFolder, onResult: onResult)
        }
        view.onCancel = {
            end(.cancelled, panel: panel, onResult: onResult)
        }

        let excluded = activeOverlayWindowIDs
        Task {
            view.reload(await WindowCapture.shareableWindows(excluding: excluded))
        }
    }

    /// 截到单窗口位图后，用**窗口自己的 frame** 开标注面板，选区预置为整窗。
    @MainActor
    private static func captureAndEdit(
        _ target: SCWindow,
        fallbackScreen: NSScreen,
        picker: NSPanel,
        saveFolder: URL,
        onResult: @escaping (ScreenshotResult) -> Void
    ) {
        let frame = target.frame
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? fallbackScreen
        Task {
            do {
                let cgImage = try await WindowCapture.capture(window: target, scale: screen.backingScaleFactor)
                picker.orderOut(nil)
                if holder.pickerPanel === picker { holder.pickerPanel = nil }
                let image = WindowCapture.makeImage(cgImage, size: frame.size)
                showOverlay(image: image, on: screen, rect: frame, preselected: true,
                            saveFolder: saveFolder, onResult: onResult)
            } catch {
                end(.failed(String(format: String(localized: "Window capture failed: %@"), error.localizedDescription)),
                    panel: picker, onResult: onResult)
            }
        }
    }

    // MARK: - Alerts

    @MainActor
    private static func showAlert(title: String, message: String, buttonTitle: String, onOk: (() -> Void)? = nil) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: buttonTitle)
        alert.runModal()
        onOk?()
    }
}
