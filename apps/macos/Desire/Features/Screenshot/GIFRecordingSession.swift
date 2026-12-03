//
//  GIFRecordingSession.swift
//  Desire
//
//  GIF 录制的编排（v0.8.91 件 4），与 ScreenshotSession 同构（caseless 命名空间 +
//  私有 Holder）：权限 → 选目标（点窗口 / 拖框选区域）→ 录制悬浮条 → 停止/取消。
//  悬浮条是非激活面板：录别的应用时不抢它的焦点；区域录制把它排除在采集之外。
//

import AppKit
import ScreenCaptureKit
import SwiftUI

enum GIFRecordingSession {

    /// 用户取消（不是错误——宿主不弹提示）。
    struct Cancelled: Error {}

    private final class Holder {
        var pickerPanel: NSPanel?
        var hudPanel: PinnedImagePanel?
        var tickTask: Task<Void, Never>?
    }
    private static let holder = Holder()

    typealias Completion = (Result<GIFRecorder.Output, any Error>) -> Void

    /// 选目标中或录制中。
    @MainActor
    static var isActive: Bool {
        holder.pickerPanel != nil || holder.hudPanel != nil
    }

    // MARK: - 入口

    @MainActor
    static func start(fps: Int, outputDirectory: URL, onResult: @escaping Completion) {
        guard ScreenshotCapture.hasPermission else {
            // 懒请求：只在用户点了「录制 GIF」时才弹系统授权窗。
            _ = ScreenshotCapture.requestPermission()
            onResult(.failure(GIFRecorder.RecorderError.permissionDenied))
            return
        }
        guard !GIFRecorder.shared.isRecording, !isActive else {
            onResult(.failure(GIFRecorder.RecorderError.alreadyRecording))
            return
        }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else {
            onResult(.failure(GIFRecorder.RecorderError.invalidRegion))
            return
        }
        showPicker(on: screen, fps: fps, outputDirectory: outputDirectory, onResult: onResult)
    }

    // MARK: - 选目标

    @MainActor
    private static func showPicker(on screen: NSScreen, fps: Int, outputDirectory: URL,
                                   onResult: @escaping Completion) {
        let panel = makeOverlayPanel(contentRect: screen.frame)
        let view = WindowPickerOverlayView(screenFrame: screen.frame)
        view.hint = String(localized: "Click a window or drag to select an area · Esc: cancel")
        panel.contentView = view
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(view)
        holder.pickerPanel = panel

        func picked(_ target: GIFRecorder.Target) {
            panel.orderOut(nil)
            if holder.pickerPanel === panel { holder.pickerPanel = nil }
            begin(target, fps: fps, outputDirectory: outputDirectory, onResult: onResult)
        }
        view.onPick = { picked(.window($0)) }
        view.onRegion = { picked(.region($0)) }
        view.onCancel = {
            panel.orderOut(nil)
            if holder.pickerPanel === panel { holder.pickerPanel = nil }
            onResult(.failure(Cancelled()))
        }

        var excluded = ScreenshotSession.activeOverlayWindowIDs
        excluded.insert(CGWindowID(panel.windowNumber))
        Task {
            view.reload(await WindowCapture.shareableWindows(excluding: excluded))
        }
    }

    // MARK: - 录制

    @MainActor
    private static func begin(_ target: GIFRecorder.Target, fps: Int, outputDirectory: URL,
                              onResult: @escaping Completion) {
        let model = GIFHUDModel()
        let hud = makeHUDPanel(model: model, onResult: onResult)
        positionHUD(hud, for: target)
        hud.orderFrontRegardless()

        GIFRecorder.shared.onLimitReached = { finish(hud: hud, model: model, onResult: onResult) }
        GIFRecorder.shared.onStreamStopped = { error in
            stopTicker()
            model.phase = .failed(error.localizedDescription)
            onResult(.failure(error))
            scheduleHUDClose(of: hud, after: 8)
        }
        Task {
            do {
                try await GIFRecorder.shared.start(target: target, fps: fps, outputDirectory: outputDirectory,
                                                   excluding: await excludedWindows(matching: hud))
                startTicker(model: model)
            } catch {
                closeHUD()
                onResult(.failure(error))
            }
        }
    }

    /// 区域录制走显示器采集——悬浮条自己不能被录进去。
    @MainActor
    private static func excludedWindows(matching panel: NSPanel) async -> [SCWindow] {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else {
            return []
        }
        return content.windows.filter { $0.windowID == panel.windowNumber }
    }

    /// 停录并编码；悬浮条转到「编码中」。
    @MainActor
    private static func finish(hud: PinnedImagePanel, model: GIFHUDModel, onResult: @escaping Completion) {
        guard model.phase == .recording else { return }
        model.phase = .encoding
        stopTicker()
        Task {
            do {
                let output = try await GIFRecorder.shared.stop()
                let attributes = try? FileManager.default.attributesOfItem(atPath: output.url.path)
                let bytes = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
                model.phase = .done(path: output.url.path, frames: output.frames, bytes: bytes)
                onResult(.success(output))
                scheduleHUDClose(of: hud, after: 12)
            } catch {
                model.phase = .failed(error.localizedDescription)
                onResult(.failure(error))
                scheduleHUDClose(of: hud, after: 8)
            }
        }
    }

    /// 放弃这次录制：不留帧序列、不出成品。
    @MainActor
    private static func cancel(model: GIFHUDModel, onResult: @escaping Completion) {
        guard model.phase == .recording else { return }
        stopTicker()
        Task {
            await GIFRecorder.shared.cancel()
            closeHUD()
            onResult(.failure(Cancelled()))
        }
    }

    // MARK: - 悬浮条

    @MainActor
    private static func makeHUDPanel(model: GIFHUDModel, onResult: @escaping Completion) -> PinnedImagePanel {
        let panel = PinnedImagePanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 44),
                                     styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        let view = GIFHUDView(
            model: model,
            onStop: { finish(hud: panel, model: model, onResult: onResult) },
            onCancel: { cancel(model: model, onResult: onResult) },
            onCopy: {
                guard case .done(let path, _, _) = model.phase else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([URL(fileURLWithPath: path) as NSURL])
            },
            onReveal: {
                guard case .done(let path, _, _) = model.phase else { return }
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            },
            onClose: { closeHUD() })
        let hosting = NSHostingView(rootView: AnyView(view.appAccent(AppAccent.current)))
        panel.contentView = hosting
        panel.setContentSize(hosting.fittingSize)
        holder.hudPanel = panel
        return panel
    }

    /// 悬浮条摆在目标下沿之外（贴目标水平居中）；下面放不下就翻到上面，再不行压在目标上
    /// （区域录制会把它排除在采集之外）。
    @MainActor
    private static func positionHUD(_ hud: NSPanel, for target: GIFRecorder.Target) {
        let targetFrame: CGRect
        switch target {
        case .window(let window): targetFrame = window.frame
        case .region(let rect): targetFrame = rect
        }
        let center = CGPoint(x: targetFrame.midX, y: targetFrame.midY)
        let visible = (NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main)?.visibleFrame
            ?? targetFrame
        let size = hud.frame.size
        var origin = CGPoint(x: targetFrame.midX - size.width / 2, y: targetFrame.minY - size.height - 12)
        if origin.y < visible.minY {
            origin.y = min(visible.maxY - size.height, targetFrame.maxY + 12)
        }
        origin.x = min(max(visible.minX + 8, origin.x), visible.maxX - size.width - 8)
        hud.setFrameOrigin(origin)
    }

    @MainActor
    private static func closeHUD() {
        stopTicker()
        holder.hudPanel?.orderOut(nil)
        holder.hudPanel = nil
        GIFRecorder.shared.onLimitReached = nil
        GIFRecorder.shared.onStreamStopped = nil
    }

    /// 完成态多停一会儿让用户点「复制/显示」，到点自己收起。只收起**这一块**悬浮条：
    /// 用户要是已经开始了下一段录制，新的悬浮条不能被旧定时器带走。
    @MainActor
    private static func scheduleHUDClose(of panel: PinnedImagePanel, after seconds: TimeInterval) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard holder.hudPanel === panel else { return }
            closeHUD()
        }
    }

    /// 每 250ms 刷计时/帧数（主 actor 上的轻量循环，停录即取消）。
    @MainActor
    private static func startTicker(model: GIFHUDModel) {
        stopTicker()
        holder.tickTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let startedAt = GIFRecorder.shared.startedAt else { return }
                let elapsed = Date().timeIntervalSince(startedAt)
                model.elapsed = elapsed
                model.remaining = max(0, GIFPolicy.maxDuration - elapsed)
                model.frames = GIFRecorder.shared.frameCount
            }
        }
    }

    @MainActor
    private static func stopTicker() {
        holder.tickTask?.cancel()
        holder.tickTask = nil
    }

    // MARK: - 选目标的全屏覆盖层（与截图会话同参数）

    @MainActor
    private static func makeOverlayPanel(contentRect: CGRect) -> ScreenshotPanel {
        let panel = ScreenshotPanel(contentRect: contentRect, styleMask: [.borderless, .fullSizeContentView],
                                    backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        return panel
    }
}
