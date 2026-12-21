import SwiftUI

/// 活动中心面板（v0.7.29）：「现在在跑什么」——下载/批量媒体/导出/定时任务/
/// 运行中的 Agent 与 crew。每 3 秒刷新一次；纯构建与桥同源。
struct ActivityPanel: View {
    @Environment(\.appAccent) private var appAccent: Color
    var onClose: () -> Void

    @State private var items: [ActivityCenter.Item] = []
    @State private var filter: ActivityCenter.Kind?

    private var visible: [ActivityCenter.Item] {
        guard let filter else { return items }
        return items.filter { $0.kind == filter }
    }
    private var activeItems: [ActivityCenter.Item] { visible.filter(\.active) }
    private var recentItems: [ActivityCenter.Item] { visible.filter { !$0.active } }
    private var presentKinds: [ActivityCenter.Kind] {
        ActivityCenter.Kind.allCases.filter { kind in items.contains { $0.kind == kind } }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "bolt.horizontal.circle",
            title: String(localized: "Activity"),
            subtitle: items.isEmpty
                ? String(localized: "See what is running right now")
                : String(format: String(localized: "%lld running · %lld total"),
                         Int64(items.filter(\.active).count), Int64(items.count)),
            width: 600,
            height: 620,
            showsFooter: false,
            scrollsContent: false,
            actions: {
                HStack(spacing: 4) {
                    HoverIcon(systemName: "arrow.clockwise",
                              action: { refresh() },
                              help: String(localized: "Refresh"))
                        .foregroundStyle(.secondary)
                    Button(String(localized: "Close"), action: onClose)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                }
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if !presentKinds.isEmpty {
                        filterBar
                    }
                    if items.isEmpty {
                        empty
                    } else if visible.isEmpty {
                        emptyFilter
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                if !activeItems.isEmpty {
                                    section(String(localized: "Running"), rows: activeItems)
                                }
                                if !recentItems.isEmpty {
                                    section(String(localized: "Recent"), rows: recentItems)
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
        .task { await refreshLoop() }
    }

    private func refresh() {
        items = ActivityCenter.build(ActivityCenterCollector.liveInputs())
    }

    private func section(_ title: String, rows: [ActivityCenter.Item]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("\(rows.count)")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                Spacer()
            }
            .padding(.horizontal, 2)
            VStack(spacing: 6) {
                ForEach(rows) { item in
                    row(item)
                }
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                filterChip(nil, label: String(localized: "All"), count: items.count)
                ForEach(presentKinds, id: \.self) { kind in
                    filterChip(kind, label: kind.title,
                               count: items.filter { $0.kind == kind }.count)
                }
            }
        }
    }

    private func filterChip(_ kind: ActivityCenter.Kind?, label: String, count: Int) -> some View {
        let active = filter == kind
        return Button {
            filter = kind
        } label: {
            HStack(spacing: 4) {
                Text(label).font(.system(size: 10.5, weight: .medium))
                Text("\(count)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(active ? AnyShapeStyle(appAccent.opacity(0.8)) : AnyShapeStyle(.tertiary))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(active
                ? appAccent.opacity(0.15)
                : Color.primary.opacity(0.055)))
            .overlay(Capsule().strokeBorder(active
                ? appAccent.opacity(0.28)
                : Color.primary.opacity(0.06), lineWidth: 0.5))
            .foregroundStyle(active ? appAccent : Color.secondary)
        }
        .buttonStyle(.plain)
    }

    private func row(_ item: ActivityCenter.Item) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(item.active ? appAccent.opacity(0.13) : Color.primary.opacity(0.055))
                Image(systemName: item.kind.icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(item.active ? appAccent : .secondary)
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                if !item.detail.isEmpty {
                    Text(item.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let progress = item.progress {
                    ProgressView(value: min(1, max(0, progress)))
                        .progressViewStyle(.linear)
                        .frame(maxWidth: 240)
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Text(item.status)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(item.active ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
                Text(relative(item.timestamp))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.42))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.5)
        )
    }

    private var empty: some View {
        DesireSheetEmptyState(
            symbol: "bolt.horizontal.circle",
            title: String(localized: "Nothing running"),
            message: String(localized: "Downloads, batch media, exports and agent work show up here."))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyFilter: some View {
        DesireSheetEmptyState(
            symbol: "line.3.horizontal.decrease.circle",
            title: String(localized: "No activity in this category"),
            actionTitle: String(localized: "Show all"),
            action: { filter = nil })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private func refreshLoop() async {
        while !Task.isCancelled {
            refresh()
            try? await Task.sleep(for: .seconds(3))
        }
    }
}
