//
//  PinStore.swift
//  Desire
//
//  贴图（v0.8.91 件 2）：把图片钉在屏幕上——置顶、跨 Space、全屏之上可见、
//  **不夺焦点**（非激活面板：正在别的应用里打字不会被打断）。
//  生命周期：临时物，跨重启不恢复（启动即空）。入口：截图工具条「贴到屏幕」、
//  菜单「把剪贴板图片贴到屏幕」、桥 `POST /pins`。
//

import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

@MainActor
final class PinStore: ObservableObject {

    static let shared = PinStore()

    /// 贴图的可观察描述（图片本体与面板不进 Published）。
    struct PinInfo: Identifiable, Equatable {
        let id: UUID
        var scale: CGFloat
        var opacity: Double
        /// 度，90 的整数倍。
        var rotation: Double
        var collapsed: Bool
        var frame: CGRect
        let pixelSize: CGSize
        var sourcePath: String?
    }

    @Published private(set) var pins: [PinInfo] = []

    private var panels: [UUID: PinnedImagePanel] = [:]
    private var images: [UUID: NSImage] = [:]

    private init() {}

    var isEmpty: Bool { pins.isEmpty }

    func image(for id: UUID) -> NSImage? { images[id] }
    func isCollapsed(_ id: UUID) -> Bool { pins.first { $0.id == id }?.collapsed ?? false }
    func rotation(for id: UUID) -> Double { pins.first { $0.id == id }?.rotation ?? 0 }
    func scale(for id: UUID) -> CGFloat { pins.first { $0.id == id }?.scale ?? 1 }

    // MARK: - 创建

    /// 贴一张图。`center` 给了就以它为初始中心（屏幕坐标，左下原点）。
    @discardableResult
    func pin(image: NSImage, sourcePath: String? = nil, at center: CGPoint? = nil) -> UUID? {
        var rect = CGRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        let id = UUID()
        let screen = screen(containing: center) ?? NSScreen.main ?? NSScreen.screens.first
        let screenFrame = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = PinGeometry.initialFrame(imageSize: image.size, screen: screenFrame, center: center)
        let panel = PinnedImagePanel(contentRect: frame, styleMask: [.nonactivatingPanel, .borderless],
                                     backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        // 先登记图片再建视图：视图在 init 里从 store 取图（取不到就一直是空图）。
        images[id] = image
        let view = PinnedImageView(frame: NSRect(origin: .zero, size: frame.size), id: id, store: self)
        panel.contentView = view
        panels[id] = panel
        let info = PinInfo(id: id, scale: 1, opacity: PinGeometry.defaultOpacity, rotation: 0,
                           collapsed: false, frame: frame,
                           pixelSize: CGSize(width: cgImage.width, height: cgImage.height),
                           sourcePath: sourcePath)
        pins.append(info)
        // 不调 makeKey：贴图永远不当 key window。
        panel.orderFrontRegardless()
        return id
    }

    /// 贴一个图片文件。
    @discardableResult
    func pinFile(path: String, at center: CGPoint? = nil) throws -> UUID {
        guard let image = NSImage(contentsOf: URL(fileURLWithPath: path)) else {
            throw PinError(message: String(format: String(localized: "Not an image file: %@"),
                                     (path as NSString).lastPathComponent))
        }
        guard let id = pin(image: image, sourcePath: path, at: center) else {
            throw PinError(message: String(localized: "Could not pin this image."))
        }
        return id
    }

    /// 把剪贴板里的图片贴到屏幕；剪贴板没有图片返回 false。
    @discardableResult
    func pinClipboardImage(at center: CGPoint? = nil) -> UUID? {
        let pasteboard = NSPasteboard.general
        if let url = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])?.first as? URL,
           let image = NSImage(contentsOf: url) {
            return pin(image: image, sourcePath: url.path, at: center)
        }
        guard let image = NSImage(pasteboard: pasteboard) else { return nil }
        return pin(image: image, at: center)
    }

    struct PinError: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    // MARK: - 修改

    private func index(of id: UUID) -> Int? {
        pins.firstIndex { $0.id == id }
    }

    private func screen(containing point: CGPoint?) -> NSScreen? {
        guard let point else { return nil }
        return NSScreen.screens.first { $0.frame.contains(point) }
    }

    /// 以光标（屏幕坐标）为锚缩放。
    func setScale(_ scale: CGFloat, for id: UUID, anchorScreenPoint: CGPoint?) {
        guard let index = index(of: id), let panel = panels[id], !pins[index].collapsed else { return }
        let newScale = PinGeometry.clampedScale(scale)
        let anchor = anchorScreenPoint ?? CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        let anchorInFrame = CGPoint(x: anchor.x - panel.frame.minX, y: anchor.y - panel.frame.minY)
        var frame = PinGeometry.zoomed(frame: panel.frame, anchorInFrame: anchorInFrame,
                                       newScale: newScale, oldScale: pins[index].scale)
        if let screen = screen(containing: anchor) {
            frame = PinGeometry.keptVisible(frame, screen: screen.frame)
        }
        panel.setFrame(frame, display: true, animate: false)
        pins[index].scale = newScale
        pins[index].frame = frame
    }

    func adjustOpacity(for id: UUID, delta: Double) {
        setOpacity(pins.first { $0.id == id }?.opacity ?? 1, for: id, delta: delta)
    }

    func setOpacity(_ opacity: Double, for id: UUID, delta: Double = 0) {
        guard let index = index(of: id) else { return }
        let value = PinGeometry.clampedOpacity(opacity + delta)
        panels[id]?.alphaValue = value
        pins[index].opacity = value
    }

    /// 旋转 90° 的整数倍：frame 宽高对调，绕中心转。
    func rotate(by degrees: Double, for id: UUID) {
        guard let index = index(of: id), let panel = panels[id], !pins[index].collapsed else { return }
        let rotation = pins[index].rotation + degrees
        let size = PinGeometry.rotatedSize(panel.frame.size, degrees: degrees)
        let center = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        let frame = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                           width: size.width, height: size.height)
        panel.setFrame(frame, display: true, animate: false)
        pins[index].rotation = rotation
        pins[index].frame = frame
        panels[id]?.contentView?.needsDisplay = true
    }

    func moveTo(_ frame: CGRect, for id: UUID) {
        guard let index = index(of: id) else { return }
        panels[id]?.setFrame(frame, display: true, animate: false)
        pins[index].frame = frame
    }

    /// 收起成边缘小方块 / 展开还原。
    func toggleCollapsed(for id: UUID) {
        guard let index = index(of: id), let panel = panels[id] else { return }
        let info = pins[index]
        if info.collapsed {
            // 展开：回到收起前的尺寸（左下角不动）。
            let restored = CGRect(x: info.frame.minX, y: info.frame.minY,
                                  width: expandedSizes[id]?.width ?? info.frame.width,
                                  height: expandedSizes[id]?.height ?? info.frame.height)
            panel.setFrame(restored, display: true, animate: false)
            pins[index].frame = restored
            pins[index].collapsed = false
        } else {
            expandedSizes[id] = panel.frame.size
            let collapsed = PinGeometry.collapsedFrame(of: panel.frame)
            panel.setFrame(collapsed, display: true, animate: false)
            pins[index].frame = collapsed
            pins[index].collapsed = true
        }
        panel.contentView?.needsDisplay = true
    }

    private var expandedSizes: [UUID: CGSize] = [:]

    // MARK: - 动作

    func copyToClipboard(_ id: UUID) {
        guard let image = images[id] else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    func saveAs(_ id: UUID) {
        guard let image = images[id] else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = ScreenshotCapture.defaultFilename()
        // 保存面板需要应用在前台才拿得到焦点——这是用户点了菜单的显式动作。
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? ScreenshotCapture.writePNG(image, to: url)
    }

    func ocr(_ id: UUID) async throws -> String {
        guard let image = images[id] else {
            throw PinError(message: String(localized: "This pin no longer exists."))
        }
        return try await VisionOCRService.recognize(image: image).text
    }

    /// 取光标处颜色（"RRGGBB"）；光标不在图上返回 nil。
    func colorHex(at screenPoint: CGPoint, for id: UUID) -> String? {
        guard let panel = panels[id], let view = panel.contentView as? PinnedImageView else { return nil }
        let local = view.convert(NSPoint(x: screenPoint.x - panel.frame.minX,
                                         y: screenPoint.y - panel.frame.minY), from: nil)
        guard let color = view.imageColor(at: local) else { return nil }
        return String(format: "%02X%02X%02X", Int(round(color.redComponent * 255)),
                      Int(round(color.greenComponent * 255)), Int(round(color.blueComponent * 255)))
    }

    // MARK: - 关闭

    func close(_ id: UUID) {
        guard let panel = panels.removeValue(forKey: id) else { return }
        panel.orderOut(nil)
        images[id] = nil
        expandedSizes[id] = nil
        pins.removeAll { $0.id == id }
    }

    func closeAll() {
        for id in pins.map(\.id) { close(id) }
    }

    // MARK: - 桥

    func windowJSON() -> [String: Any] {
        let onscreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                  kCGNullWindowID) as? [[String: Any]] ?? []
        let onscreenNumbers = Set(onscreen.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue })
        let items: [[String: Any]] = pins.map { info in
            let number = panels[info.id]?.windowNumber ?? 0
            return [
                "id": info.id.uuidString, "scale": info.scale, "opacity": info.opacity,
                "rotation": info.rotation, "collapsed": info.collapsed,
                "pixelWidth": Int(info.pixelSize.width), "pixelHeight": Int(info.pixelSize.height),
                "sourcePath": info.sourcePath ?? "",
                "frame": ["x": info.frame.minX, "y": info.frame.minY,
                          "w": info.frame.width, "h": info.frame.height],
                "windowNumber": number, "onscreen": onscreenNumbers.contains(number),
            ]
        }
        return ["count": pins.count, "pins": items,
                "keyWindowIsPin": NSApp.keyWindow is PinnedImagePanel]
    }
}
