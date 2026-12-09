import AppKit
import SwiftUI
import WebKit

/// 安装当前站点为 Web App（v0.8.0）：名称可编辑、登录会话可共享。
struct WebAppInstallSheet: View {
    let url: URL
    let webView: WKWebView?
    let suggestedName: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    @State private var name: String
    @State private var shareSession = false
    @State private var addToLaunchpad = true
    @State private var manifest: WebAppManifestCore.Manifest?
    @State private var manifestState = ManifestState.loading
    @State private var manifestIcon: NSImage?

    private enum ManifestState {
        case loading
        case found
        case none
    }

    init(url: URL, suggestedName: String, webView: WKWebView? = nil) {
        self.url = url
        self.webView = webView
        self.suggestedName = suggestedName
        _name = State(initialValue: suggestedName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Install as Web App")
                .font(.system(size: 16, weight: .semibold))
            HStack(spacing: 10) {
                Group {
                    if let manifestIcon {
                        Image(nsImage: manifestIcon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 22))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(url.absoluteString)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Text(manifestStatusText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(manifestState == .found ? Color.secondary : Color.orange)
                }
            }
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
            Toggle("Share sign-in with the main browser", isOn: $shareSession)
            Text(shareSession
                 ? "Uses the main browser's cookies — you stay signed in."
                 : "Uses an isolated data store — sign in once inside the app.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Toggle("Add to Launchpad", isOn: $addToLaunchpad)
            Text("Creates a small launcher in ~/Applications/Desire — double-click it to open this web app.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Install") { install() }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
        .task { await loadManifest() }
    }

    private var manifestStatusText: String {
        switch manifestState {
        case .loading:
            return String(localized: "Reading the site manifest…")
        case .none:
            return String(localized: "No manifest found — installing by URL")
        case .found:
            guard let manifest else { return "" }
            return String(format: String(localized: "Manifest found · %@"), manifest.display)
        }
    }

    private func loadManifest() async {
        guard let found = await WebAppManifestService.fetch(pageURL: url, webView: webView) else {
            manifestState = .none
            return
        }
        manifest = found
        manifestState = .found
        if name == suggestedName || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            name = found.name
        }
        if let iconURL = WebAppManifestCore.bestIcon(found.icons),
           let data = await WebAppManifestService.fetchIcon(iconURL) {
            manifestIcon = WebAppManifestService.image(from: data)
        }
    }

    private func install() {
        let app: WebApp?
        if let manifest {
            app = WebAppStore.shared.add(manifest: manifest, pageURL: url,
                                         name: name, shareSession: shareSession)
        } else {
            app = WebAppStore.shared.add(url: url, name: name,
                                         shareSession: shareSession)
        }
        guard let app else { return }
        if addToLaunchpad {
            let displayName = name
            let manifest = self.manifest
            Task { @MainActor in
                if let manifest {
                    await WebAppStore.shared.installManifestIcon(for: app.id,
                                                                 manifest: manifest)
                }
                await WebAppStore.shared.installLauncher(for: app.id, name: displayName)
            }
        }
        dismiss()
        openWindow(id: "webapp", value: app.id)
    }
}
