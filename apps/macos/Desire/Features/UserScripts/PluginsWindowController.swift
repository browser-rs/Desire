//
//  PluginsWindowController.swift
//  Desire
//
//  Created by mankong on 2026/7/5.
//

import AppKit
import SwiftUI

/// Singleton controller that owns the independent Plugins window.
///
/// Same imperative NSWindow pattern as `SettingsWindowController`: standard
/// titled window (not NSPanel), `isReleasedWhenClosed = false`, and a
/// `NSWindowWillCloseNotification` observer that clears the reference so the
/// next `show(...)` re-creates the window fresh.
@MainActor
final class PluginsWindowController {
    static let shared = PluginsWindowController()

    private var window: NSWindow?
    private var closeObserver: NSObjectProtocol?

    private init() {}

    func show(pluginStore: PluginStore) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        let view = PluginPanel(store: pluginStore)
        let hosting = NSHostingView(rootView: view.appAccent(AppAccent.current))
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = String(localized: "Plugins")
        newWindow.minSize = NSSize(width: 700, height: 480)
        newWindow.contentView = hosting
        newWindow.isReleasedWhenClosed = false
        newWindow.center()
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate()

        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: newWindow,
            queue: .main
        ) { [weak self] note in
            // v0.9.19 F2：通知回调走 Task 跳主 actor；NSWindow 不 Sendable，
            // 只把它的 ObjectIdentifier 带过去比较身份。
            let closingID = (note.object as AnyObject?).map(ObjectIdentifier.init)
            guard let strong = self else { return }
            Task { @MainActor in
                guard closingID == strong.window.map(ObjectIdentifier.init) else { return }
                if let obs = strong.closeObserver {
                    NotificationCenter.default.removeObserver(obs)
                    strong.closeObserver = nil
                }
                strong.window = nil
            }
        }

        window = newWindow
    }
}
