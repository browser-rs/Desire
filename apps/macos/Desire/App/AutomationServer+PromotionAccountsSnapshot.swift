import AppKit
import Foundation
import SwiftUI

extension AutomationServer {
    static func promotionAccountsSnapshot(width: CGFloat?, height: CGFloat?, accountID: String? = nil) async throws -> [String: Any] {
        let content: AnyView
        if let accountID {
            guard let id = UUID(uuidString: accountID), let account = PromotionStore.shared.accounts.first(where: { $0.id == id }) else { return ["error": "Error: account-not-found"] }
            content = AnyView(PromotionAccountSessionSheet(account: account))
        } else { content = AnyView(PromotionAccountManagementPanel()) }
        let size = NSSize(width: max(accountID == nil ? 820 : 680, width ?? 1000), height: max(520, height ?? (accountID == nil ? 720 : 900)))
        let host = NSHostingView(rootView: content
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
