import AppKit
import SwiftUI

/// v0.9.45 固定离屏夹具渲染（八项规划项的快照）。
/// 各 FixtureView 数据在 init 备好，不访问真实 Store/页面/网络。
extension AutomationServer {
    static func v0945FixtureSnapshot(name: String, width: CGFloat?,
                                     height: CGFloat?) async -> [String: Any]? {
        if name == "browsingdataclear" {
            return await browsingDataClearSnapshot(name: name, width: width, height: height)
        }
        if name == "videobatchdetail" {
            return await videoBatchSnapshot(name: name, width: width, height: height)
        }
        let view: AnyView?
        let defaultSize: NSSize
        switch name {
        case "promotionbusinesspack":
            view = AnyView(PromotionBusinessPackFixtureView())
            defaultSize = NSSize(width: 760, height: 600)
        case "memoryimportpreview":
            view = AnyView(MemoryImportPreviewFixtureView())
            defaultSize = NSSize(width: 760, height: 620)
        case "dppstudiodraft":
            view = AnyView(DPPStudioDraftFixtureView())
            defaultSize = NSSize(width: 720, height: 600)
        case "imagelayereddraft":
            view = AnyView(ImageDraftFixtureView())
            defaultSize = NSSize(width: 760, height: 600)
        case "pdfpageinsert":
            view = AnyView(PDFPageInsertFixtureView())
            defaultSize = NSSize(width: 560, height: 360)
        case "videoclipreplace":
            view = AnyView(VideoClipReplaceFixtureView())
            defaultSize = NSSize(width: 700, height: 560)
        default:
            view = nil
            defaultSize = .zero
        }
        guard let view else { return nil }
        let size = NSSize(width: max(360, width ?? defaultSize.width),
                          height: max(320, height ?? defaultSize.height))
        let host = NSHostingView(
            rootView: view
                .appAccent(AppAccent.current)
                .frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.effectiveAppearance
            ?? NSApp.effectiveAppearance
        host.layoutSubtreeIfNeeded()
        for _ in 0..<6 {
            try? await Task.sleep(for: .milliseconds(70))
            host.needsLayout = true
            host.layoutSubtreeIfNeeded()
        }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            return ["error": "bitmap alloc failed"]
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            return ["error": "encode failed"]
        }
        let path = AutomationOutput.path("desire_\(name)_panel.png")
        do {
            try png.write(to: URL(fileURLWithPath: path))
        } catch {
            return ["error": "write failed"]
        }
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh]
    }
}
