import SwiftUI

/// 扩展目录面板（v0.9.7 件 ①-2）：随包目录 / 用户本地目录，条目一键安装。
/// 安装前展示该条目声明的权限；下载源必须带校验和（远程还必须带签名）。
struct PluginCatalogSheet: View {
    @ObservedObject var catalog: PluginCatalogStore
    @ObservedObject var store: PluginStore
    @Environment(\.appAccent) private var appAccent
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var errorMessage: String?
    @State private var installingID: String?

    private var visibleEntries: [PluginCatalogEntry] {
        catalog.search(query)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "square.grid.2x2",
            title: String(localized: "Extension Catalog"),
            subtitle: catalog.sourceDescription,
            width: 720,
            height: 600,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSearchField(placeholder: String(localized: "Search extensions"),
                                      text: $query)
                        .accessibilityIdentifier("plugin.catalog.search")
                    if let errorMessage {
                        DesireSheetNotice(kind: .error, message: errorMessage)
                    }
                    if catalog.entries.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "square.grid.2x2",
                            title: String(localized: "No catalog entries yet. You can still install a local .msex package."),
                            message: nil)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                    } else if visibleEntries.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "magnifyingglass",
                            title: String(localized: "No matching extensions"),
                            message: String(localized: "Try a different name or keyword."))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(visibleEntries) { entry in
                                row(entry)
                            }
                        }
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Done")) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            })
        .accessibilityIdentifier("plugin.catalog.sheet")
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.grid.2x2")
                .font(.title2)
                .foregroundStyle(appAccent)
            Text("Extension Catalog")
                .font(.title2.bold())
            Spacer()
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                TextField("Search extensions", text: $query)
                    .textFieldStyle(.plain)
                    .frame(width: 180)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .textBackgroundColor)))
        }
        .padding(16)
    }

    private func row(_ entry: PluginCatalogEntry) -> some View {
        let permissions = PluginPackageCore.Permissions(
            declared: entry.permissions ?? [],
            hosts: entry.hostPermissions ?? [],
            optional: entry.optionalPermissions ?? [])
        let summary = PluginPackageCore.summarize(permissions)
        let installed = catalog.isInstalled(entry, in: store)
        let existing = store.plugins.first { $0.name == entry.name }
        let canUpdate = existing != nil && existing?.version != entry.version
        let installing = installingID == entry.id
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "puzzlepiece.extension")
                .font(.title3)
                .foregroundStyle(appAccent)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.name)
                        .font(.body.weight(.medium))
                    Text("v\(entry.version)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    if entry.isRemote {
                        Label("Signed", systemImage: "checkmark.seal")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                }
                if let description = entry.description, !description.isEmpty {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    if let author = entry.author, !author.isEmpty {
                        Text("by \(author)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Text(summary.capabilities.isEmpty
                         ? String(localized: "No special permissions")
                         : String(localized: "Has permissions"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
            if installed {
                Text("Installed")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            } else if installing {
                ProgressView().controlSize(.small)
            } else {
                Button(canUpdate ? "Update" : "Install") {
                    install(entry)
                }
                .buttonStyle(.bordered)
                .help(canUpdate
                      ? String(localized: "Replace the installed version with \(entry.version).")
                      : String(localized: "Install this extension."))
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
    }

    private func install(_ entry: PluginCatalogEntry) {
        installingID = entry.id
        Task { @MainActor in
            defer { installingID = nil }
            do {
                _ = try await catalog.install(entry, into: store)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
