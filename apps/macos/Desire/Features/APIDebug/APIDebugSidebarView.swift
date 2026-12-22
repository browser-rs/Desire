import SwiftUI

/// Left rail with Collections / History search, folder grouping and the
/// active-environment quick entry.
struct APIDebugSidebarView: View {
    @ObservedObject var store: APIDebugStore
    let onNew: () -> Void
    let onImportCurl: () -> Void
    let onManageEnvironments: () -> Void

    @Environment(\.appAccent) private var appAccent: Color
    @State private var mode: SidebarMode = .collections
    @State private var query = ""
    @State private var collapsedFolders: Set<String> = []
    @State private var showEnvQuick = false

    private enum SidebarMode: String {
        case collections, history
    }

    private var needle: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredSaved: [APIDebugSavedRequest] {
        guard !needle.isEmpty else { return store.savedRequests }
        return store.savedRequests.filter { entry in
            entry.name.lowercased().contains(needle)
                || entry.request.url.lowercased().contains(needle)
                || entry.request.method.rawValue.lowercased().contains(needle)
                || (entry.folder ?? "").lowercased().contains(needle)
        }
    }

    private var groupedSaved: [(folder: String, entries: [APIDebugSavedRequest])] {
        var order: [String] = []
        var map: [String: [APIDebugSavedRequest]] = [:]
        for entry in filteredSaved {
            let folder = APIDebugDesign.normalizedFolder(entry.folder)
            if map[folder] == nil {
                order.append(folder)
                map[folder] = []
            }
            map[folder]?.append(entry)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    private var filteredHistory: [APIDebugHistoryEntry] {
        guard !needle.isEmpty else { return store.history }
        return store.history.filter { entry in
            entry.request.url.lowercased().contains(needle)
                || entry.request.name.lowercased().contains(needle)
                || entry.request.method.rawValue.lowercased().contains(needle)
                || String(entry.statusCode ?? 0).contains(needle)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.55)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if mode == .collections {
                        collectionsSection
                    } else {
                        historySection
                    }
                }
                .padding(.horizontal, 6)
                .padding(.top, 6)
                .padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().opacity(0.55)
            environmentFooter
        }
        .background(APIDebugDesign.surfaceBackground)
        .accessibilityIdentifier("apiDebug.sidebar")
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Button(action: onNew) {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                        Text(String(localized: "New Request"))
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer(minLength: 4)
                        Text(verbatim: "⌘T")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .opacity(0.6)
                    }
                    .foregroundStyle(appAccent)
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(appAccent.opacity(0.13))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(appAccent.opacity(0.22), lineWidth: 0.5)
                    )
                }
                .buttonStyle(.plain)
                .help(String(localized: "New Request"))
                .accessibilityIdentifier("apiDebug.new")

                Button(action: onImportCurl) {
                    Image(systemName: "square.and.arrow.down.on.square")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(APIDebugDesign.subtleFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
                .help(String(localized: "Import cURL"))
                .accessibilityIdentifier("apiDebug.sidebar.importCurl")
            }

            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                TextField(String(localized: "Search requests"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .accessibilityIdentifier("apiDebug.sidebar.search")
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(APIDebugDesign.fieldBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
            )

            HStack(spacing: 2) {
                sideTab(title: String(localized: "Collections"),
                        count: store.savedRequests.count,
                        active: mode == .collections) {
                    mode = .collections
                }
                .accessibilityIdentifier("apiDebug.sidebar.collections")
                sideTab(title: String(localized: "History"),
                        count: store.history.count,
                        active: mode == .history) {
                    mode = .history
                }
                .accessibilityIdentifier("apiDebug.sidebar.history")
                Spacer(minLength: 4)
                if mode == .history, !store.history.isEmpty {
                    Button {
                        store.clearHistory()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Clear History"))
                    .accessibilityIdentifier("apiDebug.history.clear")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 7)
    }

    private func sideTab(title: String, count: Int, active: Bool,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(verbatim: title)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(verbatim: "\(count)")
                    .font(.system(size: 9.5, weight: .medium))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule().fill(active ? appAccent.opacity(0.18) : APIDebugDesign.subtleFill)
                    )
            }
            .foregroundStyle(active ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(active ? appAccent.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Collections

    @ViewBuilder
    private var collectionsSection: some View {
        let groups = groupedSaved
        if groups.isEmpty {
            emptyHint(
                icon: "folder",
                text: store.savedRequests.isEmpty
                    ? String(localized: "No saved requests yet.")
                    : String(localized: "No matching requests."))
        } else {
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                folderHeader(group.folder, count: group.entries.count)
                if !collapsedFolders.contains(group.folder) {
                    ForEach(group.entries) { entry in
                        savedRow(entry)
                    }
                }
            }
            Text(String(localized: "Collections are stored locally on this Mac."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
                .padding(.top, 10)
        }
    }

    private func folderHeader(_ folder: String, count: Int) -> some View {
        let collapsed = collapsedFolders.contains(folder)
        return Button {
            if collapsed {
                collapsedFolders.remove(folder)
            } else {
                collapsedFolders.insert(folder)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 10)
                Image(systemName: "folder")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Text(verbatim: folder)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: "\(count)")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 7)
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 2)
    }

    private func savedRow(_ entry: APIDebugSavedRequest) -> some View {
        let selected = store.selectedSavedID == entry.id
        let openDirty = store.tabs.contains { $0.savedID == entry.id && store.isDirty($0.id) }
        return Button {
            store.loadSaved(entry)
        } label: {
            HStack(spacing: 6) {
                APIDebugMethodBadge(method: entry.request.method,
                                    protocolKind: entry.request.protocolKind,
                                    width: 30)
                Text(verbatim: entry.name.isEmpty ? String(localized: "Untitled Request") : entry.name)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
                if openDirty {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 5, height: 5)
                }
            }
            .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .padding(.leading, 22)
            .padding(.trailing, 7)
            .frame(height: 29)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? appAccent.opacity(0.13) : Color.clear)
            )
            .overlay(alignment: .leading) {
                if selected {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(appAccent)
                        .frame(width: 2, height: 14)
                        .padding(.leading, 7)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(String(localized: "Open")) {
                store.loadSaved(entry)
            }
            Divider()
            Button(String(localized: "Delete"), role: .destructive) {
                store.deleteSaved(entry.id)
            }
        }
        .accessibilityIdentifier("apiDebug.saved.\(entry.id.uuidString)")
    }

    // MARK: - History

    @ViewBuilder
    private var historySection: some View {
        let rows = filteredHistory
        if rows.isEmpty {
            emptyHint(
                icon: "clock.arrow.circlepath",
                text: store.history.isEmpty
                    ? String(localized: "No request history yet.")
                    : String(localized: "No matching requests."))
        } else {
            ForEach(rows) { entry in
                historyRow(entry)
            }
        }
    }

    private func historyRow(_ entry: APIDebugHistoryEntry) -> some View {
        Button {
            store.loadHistory(entry)
        } label: {
            HStack(alignment: .top, spacing: 6) {
                APIDebugMethodBadge(method: entry.request.method,
                                    protocolKind: entry.request.protocolKind,
                                    width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: entry.request.url.isEmpty ? "—" : entry.request.url)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 5) {
                        if let status = entry.statusCode {
                            Text(verbatim: "\(status)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(APIDebugDesign.statusTextColor(status))
                        } else if entry.errorMessage != nil {
                            Text(String(localized: "Error"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.red)
                        }
                        if let ms = entry.durationMs {
                            Text(verbatim: APIDebugDesign.durationText(ms))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 2)
                        Text(verbatim: entry.timestamp.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 9))
                            .foregroundStyle(.quaternary)
                    }
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.clear)
        )
        .accessibilityIdentifier("apiDebug.history.\(entry.id.uuidString)")
    }

    private func emptyHint(icon: String, text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(.quaternary)
            Text(text)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.vertical, 26)
    }

    // MARK: - Environment footer

    private var environmentFooter: some View {
        let env = store.activeEnvironment
        return Button {
            showEnvQuick.toggle()
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(env == nil ? Color.secondary.opacity(0.5) : Color.green)
                    .frame(width: 7, height: 7)
                    .shadow(color: env == nil ? .clear : Color.green.opacity(0.35), radius: 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: env?.name ?? String(localized: "No Environment"))
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                    Text(env.map { String(format: String(localized: "%lld variables"), $0.variables.count) }
                         ?? String(localized: "No variables"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(APIDebugDesign.subtleFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .accessibilityIdentifier("apiDebug.environment.footer")
        .popover(isPresented: $showEnvQuick, arrowEdge: .trailing) {
            APIDebugEnvironmentQuickView(store: store) {
                showEnvQuick = false
                onManageEnvironments()
            }
        }
    }
}
