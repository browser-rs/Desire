import SwiftUI

/// 悬浮球「快捷命令」打开形式：复用 ⌘K 命令面板的 BrowserCommand 目录与最近使用，
/// 可过滤并执行命令；命令经宿主窗口的 CommandDispatcher 走既有路径。
struct AgentBallCommandsPanel: View {
    @ObservedObject var state: AgentBallPanel
    @Environment(\.appAccent) private var appAccent: Color
    @State private var query = ""
    @State private var hoveredID: String?

    private var orderedItems: [BallOpenModeCore.CommandItem] {
        let items = CommandPalette.catalog.map { entry in
            BallOpenModeCore.CommandItem(
                id: entry.row.id, title: entry.row.title,
                category: entry.row.subtitle ?? "", icon: entry.icon)
        }
        return BallOpenModeCore.orderedCommands(items, recents: CommandPalette.recentCommandIDs())
    }

    private var filteredItems: [BallOpenModeCore.CommandItem] {
        BallOpenModeCore.filterCommands(orderedItems, query: query)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            filterField
            if filteredItems.isEmpty {
                Text(String(localized: "No matching commands"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 1) {
                    ForEach(filteredItems) { item in
                        commandRow(item)
                    }
                }
            }
        }
        .padding(14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ball.mode.commands")
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "command")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(appAccent)
            Text(String(localized: "Quick Commands"))
                .font(.system(size: 12.5, weight: .semibold))
            Text("\(filteredItems.count)")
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
            TextField(String(localized: "Filter Commands"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .accessibilityIdentifier("ball.commands.filter")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ball.commands.filter.clear")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.055)))
    }

    private func commandRow(_ item: BallOpenModeCore.CommandItem) -> some View {
        Button {
            guard let entry = CommandPalette.catalog.first(where: { $0.row.id == item.id }) else { return }
            CommandPalette.recordUse(item.id)
            state.runCommandFromBall(entry.command)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.icon)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                Text(item.title)
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if !item.category.isEmpty {
                    Text(item.category)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(hoveredID == item.id ? appAccent.opacity(0.14) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredID = item.id
            } else if hoveredID == item.id {
                hoveredID = nil
            }
        }
        .accessibilityIdentifier("ball.command.\(item.id)")
    }
}
