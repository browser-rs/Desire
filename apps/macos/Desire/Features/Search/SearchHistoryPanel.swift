import SwiftUI

struct SearchHistoryPanel: View {
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var store: SearchHistoryStore
    var onSelect: (String) -> Void
    var onClose: () -> Void

    @State private var searchText = ""
    @State private var hoveredID: UUID?

    private var filteredEntries: [SearchHistory] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return store.entries
        }
        return store.entries.filter { $0.query.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "magnifyingglass",
            title: String(localized: "Search History"),
            subtitle: store.entries.isEmpty
                ? String(localized: "Searches you run in Desire appear here")
                : String(format: String(localized: "%lld recent searches"),
                         Int64(store.entries.count)),
            width: 500,
            height: 580,
            showsFooter: false,
            scrollsContent: false,
            actions: {
                HStack(spacing: 6) {
                    Button(String(localized: "Clear All"), role: .destructive) {
                        store.clearAll()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.entries.isEmpty)
                    .accessibilityIdentifier("searchHistory.clear")
                    Button(String(localized: "Close")) { onClose() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                }
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if !store.entries.isEmpty {
                        DesireSearchField(placeholder: String(localized: "Search history..."),
                                          text: $searchText)
                            .accessibilityIdentifier("searchHistory.search")
                    }
                    if filteredEntries.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "magnifyingglass",
                            title: store.entries.isEmpty
                                ? String(localized: "No Search History")
                                : String(localized: "No matches"),
                            message: store.entries.isEmpty
                                ? String(localized: "Queries you search for in the address bar are remembered here.")
                                : String(localized: "Try a different search term."))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(filteredEntries) { entry in
                                    row(entry)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            },
            footer: {})
    }

    private func row(_ entry: SearchHistory) -> some View {
        let hovered = hoveredID == entry.id
        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.query)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                Text(formatTimestamp(entry.timestamp))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(entry.engine)
                .font(.system(size: 9.5, weight: .medium))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.055)))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hovered
                      ? Color.primary.opacity(0.06)
                      : Color(nsColor: .controlBackgroundColor).opacity(0.42))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(hovered ? 0.10 : 0.055), lineWidth: 0.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hovering in
            if hovering {
                hoveredID = entry.id
            } else if hoveredID == entry.id {
                hoveredID = nil
            }
        }
        .onTapGesture {
            onSelect(entry.query)
        }
        .contextMenu {
            Button(String(localized: "Copy Query")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.query, forType: .string)
            }
            Button(String(localized: "Search Again")) {
                onSelect(entry.query)
            }
            Divider()
            Button(String(localized: "Remove"), role: .destructive) {
                store.remove(id: entry.id)
            }
        }
    }

    private func formatTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
