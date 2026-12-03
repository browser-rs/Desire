//
//  WindowCapture.swift
//  Desire
//
//  窗口捕获（v0.8.91 件 3）：ScreenCaptureKit 的单窗口过滤器——去阴影、不带桌面像素。
//  入口：截图态按 Space 切窗口模式（`WindowPickerOverlay`）、菜单「截取窗口…」、
//  桥 `POST /screenshot/window`。
//

import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

nonisolated enum WindowCapture {

    struct CaptureFailure: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// 可截窗口列表（前→后）。排除：截图面板自身、不在屏上的、桌面/壁纸层、
    /// 透明窗口、空 frame、Dock。
    ///
    /// 权限未授予时 `SCShareableContent` 会抛错——这里返回空数组，调用方先用
    /// `hasPermission` 判定并给出指引。（`SCWindow` 不是 Sendable：留在主 actor 上。）
    @MainActor
    static func shareableWindows(excluding windowIDs: Set<CGWindowID>) async -> [SCWindow] {
        guard hasPermission,
              let content = try? await SCShareableContent.excludingDesktopWindows(
                true, onScreenWindowsOnly: true) else {
            return []
        }
        return content.windows.filter { window in
            let frame = window.frame
            // 桌面/壁纸层（负 layer）与不在屏上的窗口不参与拾取。
            guard !windowIDs.contains(window.windowID),
                  frame.width > 1, frame.height > 1,
                  window.isOnScreen, window.windowLayer >= 0 else {
                return false
            }
            if window.owningApplication?.bundleIdentifier == "com.apple.dock" { return false }
            return true
        }
    }

    /// 全局屏幕坐标（左下原点）下的点命中哪个窗口：规则见 `WindowPickCore.pickIndex`
    /// （取包含该点的**最小**窗口——面板/弹窗优先于它的父窗）。
    static func pick(_ windows: [SCWindow], at point: CGPoint) -> SCWindow? {
        WindowPickCore.pickIndex(windows.map(\.frame), containing: point).map { windows[$0] }
    }

    /// 按标题子串（可选：再按 bundle 限定）找最前面的一个。规则见 `WindowPickCore.matchIndex`。
    static func match(_ windows: [SCWindow], title: String, bundle: String?) -> SCWindow? {
        WindowPickCore.matchIndex(titles: windows.map { $0.title ?? "" },
                                  bundles: windows.map { $0.owningApplication?.bundleIdentifier },
                                  title: title, bundle: bundle)
            .map { windows[$0] }
    }

    /// 截单个窗口（去阴影、不含桌面像素），位图按屏幕 scale。
    @MainActor
    static func capture(window: SCWindow, scale: CGFloat) async throws -> CGImage {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.width = max(1, Int((window.frame.width * scale).rounded()))
        config.height = max(1, Int((window.frame.height * scale).rounded()))
        config.scalesToFit = false
        config.showsCursor = false
        config.captureResolution = .best
        config.ignoreShadowsSingleWindow = true
        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter,
                                                               configuration: config)
        } catch {
            throw CaptureFailure(message: error.localizedDescription)
        }
    }

    /// 位图 → 带屏幕 scale 的 NSImage（与 `ScreenshotCapture.captureScreen` 同构）。
    static func makeImage(_ cgImage: CGImage, size: CGSize) -> NSImage {
        let image = NSImage(size: size)
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = size
        image.addRepresentation(rep)
        return image
    }
}
