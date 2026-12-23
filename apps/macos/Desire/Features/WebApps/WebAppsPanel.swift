import AppKit
import SwiftUI

/// Web Apps 管理器：卡片式列表 + 过滤 + 打开/启动器/更新/删除动作。
struct WebAppsPanel: View {
    @ObservedObject private var store = WebAppStore.shared
    @State private var activeSheet: ActiveSheet?
    @State private var query = ""
    @State private var hoveredID: UUID?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    @Environment(\.appAccent) private var appAccent: Color

    private enum ActiveSheet: Identifiable {
        case update(WebApp)
        case edit(WebApp)
        case packImport

        var id: String {
            switch self {
            case .update(let app): return "update-\(app.id.uuidString)"
            case .edit(let app): return "edit-\(app.id.uuidString)"
            case .packImport: return "pack-import"
            }
        }
    }

    private var filteredApps: [WebApp] {
        let apps = store.orderedApps()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return apps }
        let folded = BallOpenModeCore.folded(trimmed)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !folded.isEmpty else { return apps }
        return apps.filter { app in
            let haystack = BallOpenModeCore.folded(app.name + " " + app.host)
            return folded.allSatisfy { haystack.contains($0) }
        }
    }

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
            VStack(spacing: 0) {
                header
                Divider().opacity(0.5)
                if store.apps.isEmpty {
                    emptyState
                } else {
                    searchField
                    if filteredApps.isEmpty {
                        noResultsState
                    } else {
                        appList
                    }
                }
            }
        }
        .frame(width: 640, height: 500)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .update(let app):
                WebAppManifestUpdateSheet(appID: app.id)
            case .edit(let app):
                WebAppEditSheet(app: app)
            case .packImport:
                WebAppPackImportSheet()
            }
        }
    }

    /// Native List enables swipe actions on macOS: swipe right for Edit,
    /// swipe left for Delete (buttons stay hidden until revealed).
    private var appList: some View {
        List {
            ForEach(filteredApps) { app in
                appCard(app)
                    .listRowInsets(EdgeInsets(top: 4, leading: 18, bottom: 4, trailing: 18))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            store.remove(app)
                        } label: {
                            Label(String(localized: "Delete"), systemImage: "trash")
                        }
                        .accessibilityIdentifier("webapp.swipe.delete")
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        Button {
                            activeSheet = .edit(app)
                        } label: {
                            Label(String(localized: "Edit"), systemImage: "pencil")
                        }
                        .tint(appAccent)
                        .accessibilityIdentifier("webapp.swipe.edit")
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    // MARK: - Header / states

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(appAccent.opacity(0.14))
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(appAccent)
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(String(localized: "Web Apps"))
                        .font(.system(size: 18, weight: .semibold))
                    if !store.apps.isEmpty {
                        Text("\(store.apps.count)")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.primary.opacity(0.07)))
                    }
                }
                Text(String(localized: "Sites installed as standalone windows."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Menu {
                Button(String(localized: "Export Configuration…")) { exportConfiguration() }
                    .disabled(store.apps.isEmpty)
                    .accessibilityIdentifier("webapp.pack.export")
                Button(String(localized: "Import Configuration…")) {
                    activeSheet = .packImport
                }
                .accessibilityIdentifier("webapp.pack.import")
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(String(localized: "Export or import Web Apps configuration"))
            Button {
                dismiss()
            } label: {
                Text(String(localized: "Close"))
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private func exportConfiguration() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "WebApps.\(WebAppPackCore.fileExtension)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        switch WebAppPackService.export(to: url) {
        case .success:
            break
        case .failure(let failure):
            let alert = NSAlert()
            alert.messageText = String(localized: "Export failed")
            alert.informativeText = failure.code
            alert.alertStyle = .warning
            alert.runModal()
        }
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField(String(localized: "Filter Web Apps"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(String(localized: "Clear")))
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        )
        .padding(.horizontal, 18)
        .padding(.top, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            ZStack {
                Circle()
                    .fill(appAccent.opacity(0.1))
                    .frame(width: 64, height: 64)
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 25, weight: .medium))
                    .foregroundStyle(appAccent.opacity(0.85))
            }
            Text(String(localized: "No web apps yet. Open a site, then use ⋯ → Install as Web App…"))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noResultsState: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            Image(systemName: "magnifyingglass")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.tertiary)
            Text(String(localized: "No matching Web Apps"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Rows

    private func appCard(_ app: WebApp) -> some View {
        let isHovered = hoveredID == app.id
        let launcherInstalled = store.launcherURL(for: app) != nil
        return HStack(spacing: 12) {
            appIcon(app, size: 42)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Label {
                        Text(app.host).lineLimit(1)
                    } icon: {
                        Image(systemName: "globe").font(.system(size: 9))
                    }
                    .labelStyle(.titleAndIcon)
                    sessionBadge(app)
                    if let last = app.lastVisitedAt {
                        Label {
                            Text(relativeVisit(last)).lineLimit(1)
                        } icon: {
                            Image(systemName: "clock").font(.system(size: 9))
                        }
                        .labelStyle(.titleAndIcon)
                    }
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                openMenu(app)
                launcherMenu(app, installed: launcherInstalled)
                updateButton(app)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isHovered
                      ? Color.primary.opacity(0.06)
                      : Color(nsColor: .controlBackgroundColor).opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(isHovered ? 0.12 : 0.06), lineWidth: 0.5)
        )
        .onHover { hovering in
            if hovering {
                hoveredID = app.id
            } else if hoveredID == app.id {
                hoveredID = nil
            }
        }
        .accessibilityIdentifier("webapp.row.\(app.id.uuidString)")
    }

    @ViewBuilder
    private func appIcon(_ app: WebApp, size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        Group {
            if let icon = store.icon(for: app) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                FaviconView(urlString: app.startURL, size: size * 0.56)
            }
        }
        .frame(width: size, height: size)
        .background(shape.fill(Color.primary.opacity(0.06)))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5))
    }

    private func sessionBadge(_ app: WebApp) -> some View {
        HStack(spacing: 3) {
            Image(systemName: app.shareSession ? "person.2.fill" : "lock.shield.fill")
                .font(.system(size: 8.5))
            Text(app.shareSession
                 ? String(localized: "Shared sign-in")
                 : String(localized: "Isolated"))
                .font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.vertical, 1.5)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }

    private func openMenu(_ app: WebApp) -> some View {
        Menu {
            Button(String(localized: "Resume Last Page")) {
                openWindow(id: "webapp", value: app.id)
                dismiss()
            }
            .disabled(app.lastURL == nil)
            Button(String(localized: "Start Page")) {
                store.clearLastVisit(id: app.id)
                openWindow(id: "webapp", value: app.id)
                dismiss()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "play.fill").font(.system(size: 8.5, weight: .semibold))
                Text(String(localized: "Open")).font(.system(size: 11.5, weight: .semibold))
                Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold))
            }
            .foregroundStyle(appAccent)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(appAccent.opacity(0.13)))
            .overlay(Capsule().strokeBorder(appAccent.opacity(0.22), lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text(String(localized: "Open")))
    }

    private func launcherMenu(_ app: WebApp, installed: Bool) -> some View {
        let help = installed
            ? String(localized: "Remove from Launchpad")
            : String(localized: "Add to Launchpad")
        return Menu {
            if let launcher = store.launcherURL(for: app) {
                Button(String(localized: "Show in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([launcher])
                }
                Button(String(localized: "Remove from Launchpad"), role: .destructive) {
                    store.removeLauncher(for: app.id)
                }
            } else {
                Button(String(localized: "Add to Launchpad")) {
                    Task { await store.installLauncher(for: app.id) }
                }
            }
        } label: {
            Image(systemName: installed ? "square.grid.2x2.fill" : "square.grid.2x2")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(installed ? appAccent : Color.secondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(installed ? 0.08 : 0.055)))
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(help)
        .accessibilityLabel(Text(help))
    }

    private func updateButton(_ app: WebApp) -> some View {
        Button {
            activeSheet = .update(app)
        } label: {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(0.055)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(String(localized: "Check Update"))
        .accessibilityLabel(Text(String(localized: "Check Update")))
        .accessibilityIdentifier("webapp.manifest.check")
    }

    private func relativeVisit(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
