import AppKit
import SwiftUI

/// v0.9.46 固定离屏夹具渲染（八项规划项快照）。数据在 init 备好，不访问真实 Store/页面/网络。
extension AutomationServer {
    static func v0946FixtureSnapshot(name: String, width: CGFloat?,
                                     height: CGFloat?) async -> [String: Any]? {
        let view: AnyView?
        let defaultSize: NSSize
        switch name {
        case "videotimelinerange":
            view = AnyView(VideoTimelineRangeFixtureView())
            defaultSize = NSSize(width: 760, height: 360)
        case "readerfindprint":
            view = AnyView(ReaderFindFixtureView())
            defaultSize = NSSize(width: 760, height: 420)
        case "conversationforklineage":
            view = AnyView(ConversationForkFixtureView())
            defaultSize = NSSize(width: 760, height: 420)
        case "dppactionpreflight":
            view = AnyView(DPPActionPreflightFixtureView())
            defaultSize = NSSize(width: 760, height: 440)
        case "triggerdecisions":
            view = AnyView(TriggerDecisionFixtureView())
            defaultSize = NSSize(width: 760, height: 420)
        case "promotionrunbookedit":
            view = AnyView(PromotionRunbookEditFixtureView())
            defaultSize = NSSize(width: 760, height: 440)
        default:
            view = nil
            defaultSize = .zero
        }
        guard let view else { return nil }
        let size = NSSize(width: max(360, width ?? defaultSize.width),
                          height: max(240, height ?? defaultSize.height))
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
