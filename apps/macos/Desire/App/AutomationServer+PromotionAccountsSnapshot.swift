import AppKit
import Foundation
import SwiftUI

extension AutomationServer {
    static func promotionAccountsSnapshot(width: CGFloat?, height: CGFloat?) async throws -> [String: Any] {
        let size = NSSize(width: max(820, width ?? 1000), height: max(520, height ?? 720))
        let host = NSHostingView(rootView: PromotionAccountManagementPanel()
            .appAccent(AppAccent.current).background(Color(nsColor: .windowBackgroundColor))
            .frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSApp.effectiveAppearance
        for _ in 0..<6 {
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(70))
        }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return ["error": "Error: snapshot-bitmap-unavailable"] }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return ["error": "Error: snapshot-png-unavailable"] }
        let path = AutomationOutput.path("desire_operations_accounts.png")
        try png.write(to: URL(fileURLWithPath: path))
        return ["path": path, "width": rep.pixelsWide, "height": rep.pixelsHigh,
                "accounts": PromotionAccountManagementStore.shared.rows.count]
    }
}
