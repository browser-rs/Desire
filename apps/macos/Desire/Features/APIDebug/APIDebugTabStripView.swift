import SwiftUI

/// Horizontal strip of open request tabs with unsaved-state dots and close actions.
struct APIDebugTabStripView: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.appAccent) private var appAccent: Color

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(store.tabs) { tab in
                            tabItem(tab)
                                .id(tab.id)
                        }
                        Button {
                            store.newRequest()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: "New Request"))
                        .accessibilityIdentifier("apiDebug.tabs.add")
                        .padding(.leading, 2)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                }
                .onChange(of: store.activeTabID) { _, newID in
                    withAnimation(.easeInOut(duration: 0.15)) {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
            Divider()
                .frame(height: 18)
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 5, height: 5)
                Text(String(format: String(localized: "%lld open tabs"), store.tabs.count))
                    .font(APIDebugDesign.tinyFont)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .fixedSize()
        }
        .frame(height: 38)
        .background(APIDebugDesign.surfaceBackground)
        .accessibilityIdentifier("apiDebug.tabStrip")
    }

    private func tabItem(_ tab: APIDebugWorkspaceTab) -> some View {
        let active = tab.id == store.activeTabID
        let dirty = store.isDirty(tab.id)
        let title = title(for: tab)
        return HStack(spacing: 2) {
            Button {
                store.selectTab(tab.id)
            } label: {
                HStack(spacing: 6) {
                    APIDebugMethodBadge(method: tab.request.method,
                                        protocolKind: tab.request.protocolKind,
                                        width: 30)
                    Text(verbatim: title)
                        .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if dirty {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 5, height: 5)
                            .accessibilityLabel(String(localized: "Unsaved changes"))
                    }
                }
                .padding(.leading, 9)
                .padding(.trailing, 3)
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("apiDebug.tab.\(tab.id.uuidString)")

            if store.tabs.count > 1 {
                Button {
                    store.closeTab(tab.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(active ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(String(localized: "Close Tab"))
                .accessibilityIdentifier("apiDebug.tab.close.\(tab.id.uuidString)")
                .padding(.trailing, 4)
            } else {
                Spacer(minLength: 6)
            }
        }
        .frame(minWidth: 122, maxWidth: 214, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(active ? APIDebugDesign.panelBackground : Color.clear)
        )
        .overlay(alignment: .top) {
            if active {
                Capsule()
                    .fill(appAccent)
                    .frame(width: 18, height: 2)
                    .padding(.top, 1)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(active ? APIDebugDesign.border : Color.clear, lineWidth: 0.5)
        )
        .contextMenu {
            Button {
                store.duplicateTab(tab.id)
            } label: {
                Label(String(localized: "Duplicate Tab"), systemImage: "plus.square.on.square")
            }
            Divider()
            Button(role: .destructive) {
                store.closeTab(tab.id)
            } label: {
                Label(String(localized: "Close Tab"), systemImage: "xmark")
            }
            .disabled(store.tabs.count <= 1)
            Button(role: .destructive) {
                store.closeOtherTabs(keeping: tab.id)
            } label: {
                Label(String(localized: "Close Other Tabs"), systemImage: "xmark.circle")
            }
            .disabled(store.tabs.count <= 1)
        }
    }

    private func title(for tab: APIDebugWorkspaceTab) -> String {
        let trimmed = tab.request.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Untitled Request") : trimmed
    }
}
