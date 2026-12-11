import AppKit
import SwiftUI
import WebKit

/// 扩展 options 页宿主（v0.9.16 ①-1）：独立窗口 + 扩展 origin。
@MainActor
final class ExtensionOptionsWindowController: NSObject, NSWindowDelegate {
    static let shared = ExtensionOptionsWindowController()

    private var windows: [UUID: NSWindow] = [:]

    func open(pluginID: UUID) {
        if let window = windows[pluginID] {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        guard let plugins = AppState.live?.pluginStore.plugins,
              let plugin = plugins.first(where: { $0.id == pluginID }),
              plugin.optionsPage != nil else { return }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = plugin.name
        window.center()
        window.delegate = self
        window.contentView = NSHostingView(
            rootView: ExtensionOptionsView(plugin: plugin))
        windows[pluginID] = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        windows = windows.filter { $0.value !== window }
    }
}

private struct ExtensionOptionsView: View {
    let plugin: Plugin

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "gearshape")
                    .foregroundStyle(.secondary)
                Text(plugin.name)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
            ExtensionOptionsWebView(plugin: plugin)
        }
        .frame(minWidth: 520, minHeight: 360)
    }
}

private struct ExtensionOptionsWebView: NSViewRepresentable {
    let plugin: Plugin

    func makeCoordinator() -> ExtensionPopupWebView.Coordinator {
        ExtensionPopupWebView.Coordinator(pluginID: plugin.id.uuidString)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        if let resourcesPath = plugin.resourcesPath {
            config.setURLSchemeHandler(
                ExtensionResourceSchemeHandler(
                    resources: [plugin.id: resourcesPath],
                    war: [plugin.id: plugin.webAccessibleResources ?? []],
                    restrictedTo: plugin.id),
                forURLScheme: "desire-extension")
        }
        let content = config.userContentController
        content.removeScriptMessageHandler(forName: "desireExt", contentWorld: .page)
        content.add(context.coordinator, contentWorld: .page, name: "desireExt")
        let runtime = UserScriptLoader.load("webext-api")
        if !runtime.isEmpty {
            content.addUserScript(WKUserScript(
                source: PluginI18N.prologue(resourcesPath: plugin.resourcesPath)
                    + runtime
                    + "\nwindow.__desireExtID = '\(plugin.id.uuidString)';"
                    + "\nwindow.__desireURLScheme = 'desire-extension';",
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
                in: .page))
        }
        let web = WKWebView(frame: .zero, configuration: config)
        if let page = plugin.optionsPage,
           let encoded = page.addingPercentEncoding(
            withAllowedCharacters: .urlPathAllowed),
           let url = URL(string:
            "desire-extension://\(plugin.id.uuidString)/\(encoded)") {
            web.load(URLRequest(url: url))
        }
        return web
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
