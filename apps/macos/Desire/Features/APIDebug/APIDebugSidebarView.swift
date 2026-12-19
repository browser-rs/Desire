import SwiftUI

/// Left rail: saved requests (collections) + send history with quick search.
struct APIDebugSidebarView: View {
    @ObservedObject var store: APIDebugStore
    let onNew: () -> Void
    let onImportCurl: () -> Void
    @Environment(\.appAccent) private var appAccent: Color
    @State private var query = ""

    private var filteredSaved: [APIDebugSavedRequest] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return store.savedRequests }
        return store.savedRequests.filter {
            $0.name.lowercased().contains(needle)
                || $0.request.url.lowercased().contains(needle)
                || $0.request.method.rawValue.lowercased().contains(needle)
        }
    }

    private var filteredHistory: [APIDebugHistoryEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return store.history }
        return store.history.filter {
            $0.request.url.lowercased().contains(needle)
                || $0.request.name.lowercased().contains(needle)
                || $0.request.method.rawValue.lowercased().contains(needle)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button(action: onNew) {
                    Label(String(localized: "New"), systemImage: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(appAccent.opacity(0.14)))
                        .foregroundStyle(appAccent)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("apiDebug.new")
                Spacer()
                Button(action: onImportCurl) {
                    Image(systemName: "square.and.arrow.down.on.square")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Import cURL"))
                .accessibilityIdentifier("apiDebug.sidebar.importCurl")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                TextField(String(localized: "Search requests"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .accessibilityIdentifier("apiDebug.sidebar.search")
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7)
                .fill(Color(nsColor: .textBackgroundColor).opacity(0.75)))
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    sidebarSection(
                        title: String(localized: "Collections"),
                        count: store.savedRequests.count,
                        trailing: nil)
                    if filteredSaved.isEmpty {
                        emptyHint(String(localized: "No saved requests yet."))
                    } else {
                        ForEach(filteredSaved) { entry in
                            savedRow(entry)
                        }
                    }
                    sidebarSection(
                        title: String(localized: "History"),
                        count: store.history.count,
                        trailing: store.history.isEmpty ? nil : {
                            store.clearHistory()
                        })
                    if filteredHistory.isEmpty {
                        emptyHint(String(localized: "No request history yet."))
                    } else {
                        ForEach(filteredHistory) { entry in
                            historyRow(entry)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .accessibilityIdentifier("apiDebug.sidebar")
    }

    private func sidebarSection(title: String, count: Int, trailing: (() -> Void)?) -> some View {
        HStack(spacing: 5) {
            Text(title.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.tertiary)
            Text(verbatim: "\(count)")
                .font(.system(size: 9, weight: .medium).monospacedDigit())
                .foregroundStyle(.tertiary)
            Spacer()
            if let trailing {
                Button(action: trailing) {
                    Image(systemName: "trash")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Clear History"))
                .accessibilityIdentifier("apiDebug.history.clear")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 3)
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
    }

    private func savedRow(_ entry: APIDebugSavedRequest) -> some View {
        let selected = store.selectedSavedID == entry.id
        return Button {
            store.loadSaved(entry)
        } label: {
            HStack(spacing: 6) {
                methodBadge(entry.request.method, protocolKind: entry.request.protocolKind)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: entry.name)
                        .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? AnyShapeStyle(appAccent) : AnyShapeStyle(.primary))
                        .lineLimit(1)
                    Text(verbatim: entry.request.url.isEmpty ? "—" : entry.request.url)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(selected ? appAccent.opacity(0.12) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(String(localized: "Delete"), role: .destructive) {
                store.deleteSaved(entry.id)
            }
        }
        .accessibilityIdentifier("apiDebug.saved.\(entry.id.uuidString)")
    }

    private func historyRow(_ entry: APIDebugHistoryEntry) -> some View {
        Button {
            store.loadHistory(entry)
        } label: {
            HStack(spacing: 6) {
                methodBadge(entry.request.method, protocolKind: entry.request.protocolKind)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: entry.request.url.isEmpty ? "—" : entry.request.url)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if let status = entry.statusCode {
                            Text(verbatim: "\(status)")
                                .font(.system(size: 9, weight: .semibold).monospacedDigit())
                                .foregroundStyle(statusColor(status))
                        } else if entry.errorMessage != nil {
                            Text(String(localized: "Error"))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.red)
                        }
                        if let ms = entry.durationMs {
                            Text(verbatim: "\(Int(ms.rounded())) ms")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("apiDebug.history.\(entry.id.uuidString)")
    }

    private func methodBadge(_ method: APIDebugMethod, protocolKind: APIDebugProtocol) -> some View {
        Text(verbatim: protocolKind == .websocket ? "WS" : method.title)
            .font(.system(size: 8, weight: .bold, design: .monospaced))
            .foregroundStyle(methodColor(method, protocolKind: protocolKind))
            .frame(width: 34, alignment: .leading)
    }

    private func methodColor(_ method: APIDebugMethod, protocolKind: APIDebugProtocol) -> Color {
        if protocolKind == .sse { return .purple }
        if protocolKind == .websocket { return .teal }
        switch method {
        case .get: return .blue
        case .post: return .green
        case .put: return .orange
        case .patch: return .yellow
        case .delete: return .red
        case .head, .options: return .secondary
        }
    }

    private func statusColor(_ code: Int) -> Color {
        if (200..<300).contains(code) { return .green }
        if (300..<400).contains(code) { return .blue }
        if (400..<500).contains(code) { return .orange }
        return .red
    }
}
