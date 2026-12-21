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
    @Environment(\.appAccent) private var appAccent: Color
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
        DesireSheetScaffold(
            icon: "square.grid.2x2",
            title: String(localized: "Install as Web App"),
            subtitle: manifestStatusText,
            accent: manifestState == .none ? .orange : appAccent,
            width: 500,
            height: 420,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    heroCard
                    formCard
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button(String(localized: "Cancel")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Install")) { install() }
                        .buttonStyle(.borderedProminent)
                        .tint(appAccent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            })
        .accessibilityIdentifier("webapp.install.sheet")
        .task { await loadManifest() }
    }

    private var heroCard: some View {
        DesireSectionCard {
            HStack(spacing: 12) {
                Group {
                    if let manifestIcon {
                        Image(nsImage: manifestIcon)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                    } else {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(appAccent)
                    }
                }
                .frame(width: 46, height: 46)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(appAccent.opacity(0.1))
                )
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(url.absoluteString)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(2)
                        .truncationMode(.middle)
                    HStack(spacing: 5) {
                        Image(systemName: manifestState == .found
                              ? "checkmark.circle.fill"
                              : manifestState == .none ? "info.circle.fill" : "arrow.triangle.2.circlepath")
                            .font(.system(size: 10, weight: .semibold))
                        Text(manifestStatusText)
                            .font(.system(size: 11))
                            .lineLimit(1)
                    }
                    .foregroundStyle(manifestState == .none ? Color.orange : Color.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var formCard: some View {
        DesireSectionCard {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "Name"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField(String(localized: "Name"), text: $name)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                }
                Divider().opacity(0.5)
                toggleRow(
                    title: String(localized: "Share sign-in with the main browser"),
                    detail: shareSession
                        ? String(localized: "Uses the main browser's cookies — you stay signed in.")
                        : String(localized: "Uses an isolated data store — sign in once inside the app."),
                    isOn: $shareSession)
                Divider().opacity(0.5)
                toggleRow(
                    title: String(localized: "Add to Launchpad"),
                    detail: String(localized: "Creates a small launcher in ~/Applications/Desire — double-click it to open this web app."),
                    isOn: $addToLaunchpad)
            }
        }
    }

    private func toggleRow(title: String, detail: String, isOn: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(title, isOn: isOn)
                .font(.system(size: 12, weight: .medium))
            Text(detail)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 20)
        }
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
