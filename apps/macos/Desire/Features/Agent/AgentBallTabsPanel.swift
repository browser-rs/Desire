import SwiftUI

/// 悬浮球「快捷标签页」打开形式：当前窗口标签列表，可过滤、切换或新建标签。
struct AgentBallTabsPanel: View {
    @ObservedObject var state: AgentBallPanel
    @Environment(\.appAccent) private var appAccent: Color
    @State private var query = ""
    @State private var hoveredID: UUID?

    private var allTabs: [BallOpenModeCore.TabItem] {
        state.tabsProvider?() ?? []
    }

    private var filteredTabs: [BallOpenModeCore.TabItem] {
        BallOpenModeCore.filterTabs(allTabs, query: query)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if allTabs.count > 1 {
                filterField
            }
            if allTabs.isEmpty {
                Text(String(localized: "No open tabs"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else if filteredTabs.isEmpty {
                Text(String(localized: "No matching tabs"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 1) {
                    ForEach(filteredTabs) { tab in
                        tabRow(tab)
                    }
                }
            }
            newTabButton
        }
        .padding(14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ball.mode.tabs")
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "rectangle.stack")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(appAccent)
            Text(String(localized: "Tabs"))
                .font(.system(size: 12.5, weight: .semibold))
            Text(query.isEmpty
                 ? "\(allTabs.count)"
                 : "\(filteredTabs.count)/\(allTabs.count)")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
            Spacer(minLength: 0)
        }
    }

    private var filterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            TextField(String(localized: "Filter Tabs"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .accessibilityIdentifier("ball.tabs.filter")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ball.tabs.filter.clear")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.055)))
    }

    private func tabRow(_ tab: BallOpenModeCore.TabItem) -> some View {
        let highlighted = tab.isActive || hoveredID == tab.id
        return Button {
            state.selectBallTab(tab.id)
        } label: {
            HStack(spacing: 8) {
                tabIcon(tab)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tab.title)
                        .font(.system(size: 12, weight: tab.isActive ? .semibold : .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !tab.host.isEmpty {
                        Text(tab.host)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if tab.isIncognito {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text(String(localized: "Private")))
                }
                if tab.isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(appAccent)
                        .accessibilityLabel(Text(String(localized: "Active tab")))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(tab.isActive
                          ? appAccent.opacity(0.14)
                          : hoveredID == tab.id ? appAccent.opacity(0.09) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredID = tab.id
            } else if hoveredID == tab.id {
                hoveredID = nil
            }
        }
        .accessibilityIdentifier("ball.tab.\(tab.id.uuidString)")
    }

    @ViewBuilder
    private func tabIcon(_ tab: BallOpenModeCore.TabItem) -> some View {
        if tab.isNewTab || tab.urlString.isEmpty {
            Image(systemName: tab.isIncognito ? "eye.slash" : "plus.square")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
        } else {
            FaviconView(urlString: tab.urlString, size: 16)
                .frame(width: 18, height: 18)
        }
    }

    private var newTabButton: some View {
        Button {
            state.openNewTabFromBall()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(String(localized: "New Tab"))
                    .font(.system(size: 11.5, weight: .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.055)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ball.tabs.new")
    }
}
