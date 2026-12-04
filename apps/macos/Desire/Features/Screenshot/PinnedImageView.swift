//
//  PinnedImageView.swift
//  Desire
//
//  贴图的视图（v0.8.91 件 2）：画图 + 拖动移动 + 滚轮缩放（光标为锚）+ ⌘滚轮调
//  不透明度 + 双击收起 + 右键菜单。面板是非激活的（PinnedImagePanel），所以这里
//  的所有交互都不把 Desire 带到前台。
//

import AppKit
import SwiftUI

final class PinnedImageView: NSView {

    private let id: UUID
    private let store: PinStore
    private let image: NSImage
    /// 右键按下的位置（菜单项被点时鼠标在菜单上，不是在图上）。
    private var menuPoint: CGPoint = .zero
    private var flashText: String?
    private var flashGeneration = 0

    init(frame: CGRect, id: UUID, store: PinStore) {
        self.id = id
        self.store = store
        self.image = store.image(for: id) ?? NSImage(size: .zero)
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    /// 非激活面板收得到第一下点击（面板永远不当 key window）。
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

    // MARK: - 绘制

    /// 画图用的矩形：奇数个 90° 时画布宽高已经对调，矩形换回图片自身的宽高比，
    /// 旋转后正好铺满。
    private var imageRect: CGRect {
        let turns = Int((store.rotation(for: id) / 90).rounded())
        guard abs(turns % 2) == 1 else { return bounds }
        return CGRect(x: bounds.midX - bounds.height / 2, y: bounds.midY - bounds.width / 2,
                      width: bounds.height, height: bounds.width)
    }

    override func draw(_ dirtyRect: NSRect) {
        if store.isCollapsed(id) {
            drawCollapsed()
        } else {
            drawImage()
            strokeBorder(bounds, color: .separatorColor)
        }
        drawFlash()
    }

    private func drawImage() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let rect = imageRect
        context.saveGState()
        context.translateBy(x: bounds.midX, y: bounds.midY)
        context.rotate(by: store.rotation(for: id) * .pi / 180)
        context.translateBy(x: -bounds.midX, y: -bounds.midY)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        context.restoreGState()
    }

    /// 收起态：64pt 的缩略方块。
    private func drawCollapsed() {
        let side = min(bounds.width, bounds.height)
        let box = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        NSColor.black.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8).fill()
        let inset = box.insetBy(dx: 6, dy: 6)
        let ratio = image.size.width > 0 ? image.size.height / image.size.width : 1
        var thumb = inset
        if ratio >= 1 {
            thumb.size = CGSize(width: inset.width / ratio, height: inset.height)
        } else {
            thumb.size = CGSize(width: inset.width, height: inset.height * ratio)
        }
        thumb.origin = CGPoint(x: box.midX - thumb.width / 2, y: box.midY - thumb.height / 2)
        image.draw(in: thumb, from: .zero, operation: .sourceOver, fraction: 1)
        strokeBorder(box, color: NSColor(AppAccent.current))
    }

    private func strokeBorder(_ rect: CGRect, color: NSColor) {
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 1, yRadius: 1)
        path.lineWidth = 1
        color.setStroke()
        path.stroke()
    }

    private func drawFlash() {
        guard let flashText else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let text = flashText as NSString
        let size = text.size(withAttributes: attributes)
        let pill = CGRect(x: bounds.midX - size.width / 2 - 10, y: 6, width: size.width + 20, height: size.height + 8)
        NSColor.black.withAlphaComponent(0.8).setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        text.draw(at: CGPoint(x: pill.minX + 10, y: pill.minY + 4), withAttributes: attributes)
    }

    /// 短暂提示（复制成功之类），1.6 秒后消失。
    private func flash(_ text: String) {
        flashText = text
        needsDisplay = true
        flashGeneration += 1
        let generation = flashGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            guard let self, self.flashGeneration == generation else { return }
            self.flashText = nil
            self.needsDisplay = true
        }
    }

    // MARK: - 鼠标

    override func mouseDown(with event: NSEvent) {
        // 收起态：点一下展开。展开态：双击收起，否则开始拖动。
        if store.isCollapsed(id) || event.clickCount >= 2 {
            store.toggleCollapsed(for: id)
            return
        }
        beginDrag()
    }

    private func beginDrag() {
        guard let window else { return }
        let startMouse = NSEvent.mouseLocation
        let startFrame = window.frame
        // 跟踪循环封顶 2 分钟：鼠标抬起事件万一丢了，也不能把主线程钉死在这里。
        let deadline = Date(timeIntervalSinceNow: 120)
        let mask: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp]
        while let next = window.nextEvent(matching: mask, until: deadline, inMode: .eventTracking, dequeue: true) {
            if next.type == .leftMouseUp { break }
            let now = NSEvent.mouseLocation
            var frame = startFrame
            frame.origin.x += now.x - startMouse.x
            frame.origin.y += now.y - startMouse.y
            store.moveTo(frame, for: id)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY
        let precise = event.hasPreciseScrollingDeltas
        if event.modifierFlags.contains(.command) {
            // ⌘+滚轮：上滚更不透明。
            let step = min(max(delta, precise ? -50 : -3), precise ? 50 : 3)
            store.adjustOpacity(for: id, delta: step * (precise ? 0.004 : 0.05))
        } else {
            // 滚轮缩放：上滚放大，以光标为锚。
            let step = min(max(delta, precise ? -50 : -3), precise ? 50 : 3)
            let factor = CGFloat(exp(step * (precise ? 0.02 : 0.15)))
            store.setScale(store.scale(for: id) * factor, for: id, anchorScreenPoint: NSEvent.mouseLocation)
        }
    }

    // MARK: - 右键菜单

    override func menu(for event: NSEvent) -> NSMenu? {
        menuPoint = NSEvent.mouseLocation
        let collapsed = store.isCollapsed(id)
        let menu = NSMenu()
        menu.addItem(item("Copy Image", #selector(copyImage(_:))))
        menu.addItem(item("Save As…", #selector(saveAs(_:))))
        if !collapsed {
            // 素材互通（v0.8.91 件 10）：贴图 → 编辑器 / 白板 / VideoPro。
            menu.addItem(.separator())
            menu.addItem(item("Edit with Desire", #selector(editInImagePro(_:))))
            menu.addItem(item("Add to Whiteboard", #selector(addToWhiteboard(_:))))
            menu.addItem(item("Add to VideoPro", #selector(addToVideoPro(_:))))
            menu.addItem(.separator())
            menu.addItem(item("Recognize Text", #selector(recognizeText(_:))))
            menu.addItem(item("Copy Color Here", #selector(copyColor(_:))))
            menu.addItem(item("Rotate 90°", #selector(rotate(_:))))
            menu.addItem(opacityMenu())
        }
        menu.addItem(.separator())
        menu.addItem(item(collapsed ? "Expand" : "Collapse Pin", #selector(toggleCollapsed(_:))))
        if store.pins.count > 1 {
            menu.addItem(item("Close All Pins", #selector(closeAll(_:))))
        }
        menu.addItem(item("Close", #selector(close(_:))))
        return menu
    }

    private func item(_ title: String.LocalizationValue, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: String(localized: title), action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func opacityMenu() -> NSMenuItem {
        let parent = NSMenuItem(title: String(localized: "Opacity"), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for percent in [25, 50, 75, 100] {
            let entry = NSMenuItem(title: "\(percent)%", action: #selector(setOpacity(_:)), keyEquivalent: "")
            entry.target = self
            entry.tag = percent
            if Int((store.pins.first { $0.id == id }?.opacity ?? 1) * 100) == percent {
                entry.state = .on
            }
            submenu.addItem(entry)
        }
        parent.submenu = submenu
        return parent
    }

    @objc private func copyImage(_ sender: NSMenuItem) { store.copyToClipboard(id) }
    @objc private func saveAs(_ sender: NSMenuItem) { store.saveAs(id) }
    // 去向：与桥 `POST /pins {action:"handoff"}`、右键菜单同一条路（CreativeHandoffActions）。
    @objc private func editInImagePro(_ sender: NSMenuItem) { handOff(.imagePro) }
    @objc private func addToWhiteboard(_ sender: NSMenuItem) { handOff(.whiteboard) }
    @objc private func addToVideoPro(_ sender: NSMenuItem) { handOff(.videoPro) }

    private func handOff(_ destination: CreativeHandoff.Destination) {
        Task { @MainActor in
            guard let asset = CreativeHandoffActions.pinAsset(id) else { return }
            await CreativeHandoffActions.perform(destination, asset: asset)
        }
    }

    @objc private func rotate(_ sender: NSMenuItem) { store.rotate(by: 90, for: id) }
    @objc private func toggleCollapsed(_ sender: NSMenuItem) { store.toggleCollapsed(for: id) }
    @objc private func close(_ sender: NSMenuItem) { store.close(id) }
    @objc private func closeAll(_ sender: NSMenuItem) { store.closeAll() }
    @objc private func setOpacity(_ sender: NSMenuItem) { store.setOpacity(Double(sender.tag) / 100, for: id) }

    @objc private func recognizeText(_ sender: NSMenuItem) {
        Task { @MainActor in
            do {
                let text = try await store.ocr(id)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                flash(text.isEmpty ? String(localized: "No text found") : String(localized: "Text copied"))
            } catch {
                flash(error.localizedDescription)
            }
        }
    }

    @objc private func copyColor(_ sender: NSMenuItem) {
        guard let hex = store.colorHex(at: menuPoint, for: id) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("#" + hex, forType: .string)
        flash("#" + hex)
    }

    // MARK: - 取色

    /// 视图坐标处的像素颜色（视图外的点返回 nil）。
    func imageColor(at point: NSPoint) -> NSColor? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              cgImage.width > 0, cgImage.height > 0 else { return nil }
        // 逆旋转回图片矩形，再归一化到像素。
        let angle = -store.rotation(for: id) * .pi / 180
        let dx = point.x - bounds.midX
        let dy = point.y - bounds.midY
        let rect = imageRect
        let localX = dx * cos(angle) - dy * sin(angle) + bounds.midX
        let localY = dx * sin(angle) + dy * cos(angle) + bounds.midY
        guard rect.contains(CGPoint(x: localX, y: localY)) else { return nil }
        let column = (localX - rect.minX) / rect.width * CGFloat(cgImage.width)
        let row = (localY - rect.minY) / rect.height * CGFloat(cgImage.height)
        // 1×1 位图上下文采样（关闭插值 = 取原像素）。
        guard let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.interpolationQuality = .none
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        // CGImage 第 0 行是顶部；位图上下文原点在左下，行号要从底数。
        context.draw(cgImage, in: CGRect(x: -column, y: -(height - 1 - row), width: width, height: height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        let alpha = CGFloat(bytes[3]) / 255
        guard alpha > 0 else { return nil }
        func channel(_ value: UInt8) -> CGFloat { min(1, CGFloat(value) / 255 / alpha) }
        return NSColor(srgbRed: channel(bytes[0]), green: channel(bytes[1]), blue: channel(bytes[2]), alpha: alpha)
    }
}
