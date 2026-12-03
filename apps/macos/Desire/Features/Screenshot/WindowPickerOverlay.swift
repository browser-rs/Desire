//
//  WindowPickerOverlay.swift
//  Desire
//
//  窗口拾取覆盖层（v0.8.91 件 3）：透明全屏面板，悬停高亮鼠标下的窗口，点击截取。
//  Space 切回区域截图、Esc 取消。
//  件 4（GIF）复用：给了 `onRegion` 就多一条"拖框选区域"——按下先记起点，抬起时
//  才决定是点选窗口（几乎没拖）还是框选区域（两边都 ≥ GIFPolicy.minRegionSide）。
//

import AppKit
import ScreenCaptureKit
import SwiftUI

final class WindowPickerOverlayView: NSView {

    var onPick: ((SCWindow) -> Void)?
    var onSwitchToRegion: (() -> Void)?
    var onCancel: (() -> Void)?
    /// 拖框选出来的区域（全局坐标，左下原点）。nil = 只能点选窗口（截图模式）。
    var onRegion: ((CGRect) -> Void)?
    /// 覆盖底部提示文字（模式不同措辞不同）。
    var hint: String?

    /// 面板所在屏幕的全局 frame（左下原点）——窗口 frame 换算到本视图（左上原点）用。
    private let screenFrame: CGRect
    private var windows: [SCWindow] = []
    private var hovered: SCWindow?
    private var isCapturing = false
    private var trackingArea: NSTrackingArea?
    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?
    private var isDragging = false

    init(screenFrame: CGRect) {
        self.screenFrame = screenFrame
        super.init(frame: NSRect(origin: .zero, size: screenFrame.size))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    func reload(_ windows: [SCWindow]) {
        self.windows = windows
        refreshHover()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    private func refreshHover() {
        hovered = WindowCapture.pick(windows, at: NSEvent.mouseLocation)
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) { refreshHover() }
    override func mouseEntered(with event: NSEvent) { refreshHover() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

    override func mouseDown(with event: NSEvent) {
        guard !isCapturing else { return }
        if onRegion != nil {
            // GIF 模式：先记起点，抬起时再决定是点选还是框选。
            dragStart = NSEvent.mouseLocation
            dragCurrent = dragStart
            return
        }
        guard let target = hovered else { return }
        isCapturing = true
        onPick?(target)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        dragCurrent = NSEvent.mouseLocation
        if !isDragging, let current = dragCurrent,
           hypot(current.x - start.x, current.y - start.y) > 6 {
            isDragging = true
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = dragStart else { return }
        let current = dragCurrent
        dragStart = nil
        dragCurrent = nil
        let wasDragging = isDragging
        isDragging = false
        needsDisplay = true
        if wasDragging, let current {
            let global = CGRect(x: min(start.x, current.x), y: min(start.y, current.y),
                                width: abs(current.x - start.x), height: abs(current.y - start.y))
            if global.width >= GIFPolicy.minRegionSide, global.height >= GIFPolicy.minRegionSide {
                isCapturing = true
                onRegion?(global)
                return
            }
        }
        guard let target = hovered else { return }
        isCapturing = true
        onPick?(target)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49 where !isCapturing: onSwitchToRegion?()   // Space
        case 53 where !isCapturing: onCancel?()           // Esc
        default: super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        if !isCapturing { onCancel?() }
    }

    private func localRect(for global: CGRect) -> CGRect {
        WindowPickCore.localRect(for: global, on: screenFrame)
    }

    /// 拖拽中的选区（视图坐标）。
    private var dragRect: CGRect? {
        guard isDragging, let start = dragStart, let current = dragCurrent else { return nil }
        let a = localRect(for: CGRect(origin: start, size: .zero))
        let b = localRect(for: CGRect(origin: current, size: .zero))
        return CGRect(x: min(a.minX, b.minX), y: min(a.minY, b.minY),
                      width: abs(a.minX - b.minX), height: abs(a.minY - b.minY))
    }

    override func draw(_ dirtyRect: NSRect) {
        let dim = NSColor.black.withAlphaComponent(0.18)
        if let rect = dragRect {
            let path = NSBezierPath(rect: bounds)
            path.appendRect(rect)
            path.windingRule = .evenOdd
            dim.setFill()
            path.fill()
            let border = NSBezierPath(rect: rect)
            border.lineWidth = 2
            NSColor(AppAccent.current).setStroke()
            border.stroke()
            let label = "\(Int(rect.width)) × \(Int(rect.height))"
            drawText(label, at: CGPoint(x: rect.minX + 4, y: max(4, rect.minY - 24)), size: 13)
        } else if let window = hovered {
            let rect = localRect(for: window.frame)
            // 遮罩挖出窗口区域（even-odd），再描强调色边框。
            let path = NSBezierPath(rect: bounds)
            path.appendRect(rect)
            path.windingRule = .evenOdd
            dim.setFill()
            path.fill()
            let border = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            border.lineWidth = 3
            NSColor(AppAccent.current).setStroke()
            border.stroke()
            let owner = window.owningApplication?.applicationName ?? ""
            let label = "\(Int(window.frame.width)) × \(Int(window.frame.height))  \(owner)".trimmingCharacters(in: .whitespaces)
            drawText(label, at: CGPoint(x: rect.minX + 4, y: max(4, rect.minY - 24)), size: 13)
        } else {
            dim.setFill()
            bounds.fill()
        }
        let text = windows.isEmpty
            ? String(localized: "No window can be captured here")
            : (hint ?? String(localized: "Click to capture this window · Space: region mode · Esc: cancel"))
        drawText(text, at: CGPoint(x: bounds.midX, y: bounds.maxY - 44), size: 14, centered: true)
    }

    private func drawText(_ text: String, at point: CGPoint, size: CGFloat, centered: Bool = false) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let string = text as NSString
        var origin = point
        if centered { origin.x -= string.size(withAttributes: attributes).width / 2 }
        string.draw(at: origin, withAttributes: attributes)
    }
}
