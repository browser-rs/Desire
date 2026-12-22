import AppKit
import SwiftUI

/// Quick-open overlay for API debugger actions, tabs, saved collections,
/// history entries and environments. Opened with the topbar button or ⇧⌘K.
struct APIDebugPaletteView: View {
    @ObservedObject var store: APIDebugStore
    let onClose: () -> Void
    let onSaveRequest: () -> Void
    let onImportCurl: () -> Void
    let onOpenCode: () -> Void
    let onManageEnvironments: () -> Void
    let onToggleAI: () -> Void

    @Environment(\.appAccent) private var appAccent: Color
    @State private var query = ""
    @State private var selectedIndex = 0
    @State private var keyMonitor: Any?
    @FocusState private var searchFocused: Bool

    private var allItems: [APIDebugPaletteItem] {
        APIDebugPaletteCore.buildItems(
            tabs: store.tabs, activeTabID: store.activeTabID,
            saved: store.savedRequests, history: store.history,
            environments: store.environments)
    }

    private var results: [APIDebugPaletteItem] {
        APIDebugPaletteCore.search(query, items: allItems)
    }

    private var sections: [APIDebugPaletteSection] {
        APIDebugPaletteCore.grouped(results)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                TextField("Search commands, requests, collections…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .focused($searchFocused)
                    .accessibilityIdentifier("apiDebug.palette.search")
                Text(verbatim: "esc")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(APIDebugDesign.subtleFill))
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            Divider().opacity(0.5)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        if results.isEmpty {
                            VStack(spacing: 5) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 18, weight: .light))
                                    .foregroundStyle(.tertiary)
                                Text("No matching commands or requests.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 34)
                        } else {
                            ForEach(sections) { section in
                                sectionHeader(section)
                                ForEach(section.items) { item in
                                    paletteRow(item)
                                        .id(item.id)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 6)
                }
                .onChange(of: selectedIndex) { _, index in
                    let items = results
                    guard items.indices.contains(index) else { return }
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(items[index].id, anchor: .center)
                    }
                }
            }
            .frame(maxHeight: .infinity)

            Divider().opacity(0.5)
            HStack(spacing: 12) {
                Text("↑↓ to choose · Return to run · Esc to close")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("Quick Open")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 13)
            .frame(height: 28)
        }
        .frame(width: 560, height: 436)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.75), lineWidth: 0.6)
        )
        .shadow(color: .black.opacity(0.30), radius: 28, y: 12)
        .onAppear {
            selectedIndex = 0
            DispatchQueue.main.async { searchFocused = true }
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                switch event.keyCode {
                case 125 where flags.isEmpty:
                    let count = results.count
                    if count > 0 { selectedIndex = min(selectedIndex + 1, count - 1) }
                    return nil
                case 126 where flags.isEmpty:
                    selectedIndex = max(selectedIndex - 1, 0)
                    return nil
                case 36 where flags.isEmpty:
                    let items = results
                    if items.indices.contains(selectedIndex) {
                        perform(items[selectedIndex].action)
                    }
                    return nil
                case 53:
                    onClose()
                    return nil
                default:
                    return event
                }
            }
        }
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
        .onChange(of: results.count) { _, count in
            if count == 0 {
                selectedIndex = 0
            } else if selectedIndex >= count {
                selectedIndex = count - 1
            }
        }
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
        .accessibilityIdentifier("apiDebug.palette")
    }

    private func sectionHeader(_ section: APIDebugPaletteSection) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: sectionTitle(section.group))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(verbatim: "\(section.items.count)")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(APIDebugDesign.subtleFill))
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    private func sectionTitle(_ group: APIDebugPaletteItem.Group) -> String {
        switch group {
        case .command: return String(localized: "Commands")
        case .openTabs: return String(localized: "Open Tabs")
        case .collections: return String(localized: "Collections")
        case .history: return String(localized: "History")
        case .environments: return String(localized: "Environments")
        }
    }

    private func paletteRow(_ item: APIDebugPaletteItem) -> some View {
        let index = results.firstIndex(of: item) ?? 0
        let selected = index == selectedIndex
        return Button {
            perform(item.action)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.icon)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(selected ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
                    .frame(width: 19)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: item.title)
                        .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !item.subtitle.isEmpty {
                        Text(verbatim: item.subtitle)
                            .font(.system(size: 9.8, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 4)
                if selected {
                    Text(verbatim: "↵")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 36)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? appAccent.opacity(0.13) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering { selectedIndex = index }
        }
    }

    private func perform(_ action: APIDebugPaletteAction) {
        switch action {
        case .newRequest:
            store.newRequest()
            onClose()
        case .saveRequest:
            onSaveRequest()
        case .importCurl:
            onImportCurl()
        case .copyCurl:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(APIDebugCore.buildCurl(store.request), forType: .string)
            onClose()
        case .openCodeSheet:
            onOpenCode()
        case .manageEnvironments:
            onManageEnvironments()
        case .toggleAI:
            onToggleAI()
        case .clearHistory:
            store.clearHistory()
            onClose()
        case .selectTab(let id):
            store.selectTab(id)
            onClose()
        case .duplicateTab(let id):
            store.duplicateTab(id)
            onClose()
        case .closeTab(let id):
            store.closeTab(id)
            onClose()
        case .openSaved(let id):
            if let entry = store.savedRequests.first(where: { $0.id == id }) {
                store.loadSaved(entry)
            }
            onClose()
        case .loadHistory(let id):
            if let entry = store.history.first(where: { $0.id == id }) {
                store.loadHistory(entry)
            }
            onClose()
        case .selectEnvironment(let id):
            store.setActiveEnvironment(id)
            onClose()
        }
    }
}
