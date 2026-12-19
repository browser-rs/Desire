import AppKit
import SwiftUI

/// v0.9.43 固定离屏夹具渲染（八项规划项的快照）。
/// 各 FixtureView 数据在 init 备好，不访问 Store/页面/网络。
extension AutomationServer {
    static func v0943FixtureSnapshot(name: String, width: CGFloat?,
                                     height: CGFloat?) async -> [String: Any]? {
        let view: AnyView?
        let defaultSize: NSSize
        switch name {
        case "promotionpostrevisions":
            view = AnyView(PromotionPostRevisionFixtureView())
            defaultSize = NSSize(width: 760, height: 580)
        case "pluginhistory":
            view = AnyView(PluginHistoryFixtureView())
            defaultSize = NSSize(width: 760, height: 560)
        case "approvalhistoryaudit":
            view = AnyView(ApprovalHistoryAuditFixtureView())
            defaultSize = NSSize(width: 760, height: 580)
        case "dppstudiorepair":
            view = AnyView(DPPStudioRepairFixtureView())
            defaultSize = NSSize(width: 720, height: 480)
        case "taskconfighistory":
            view = AnyView(TaskConfigHistoryFixtureView())
            defaultSize = NSSize(width: 760, height: 580)
        case "videoproxycleanup":
            view = AnyView(VideoProxyCleanupFixtureView())
            defaultSize = NSSize(width: 720, height: 540)
        case "imagetemplatelibrary":
            view = AnyView(ImageTemplateLibraryFixtureView())
            defaultSize = NSSize(width: 760, height: 560)
        case "pdfcleanup":
            view = AnyView(PDFCleanupFixtureView())
            defaultSize = NSSize(width: 760, height: 580)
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
