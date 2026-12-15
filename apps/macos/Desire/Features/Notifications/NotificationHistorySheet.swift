import SwiftUI

/// 通知历史中心（v0.9.26 ④-2）：最新在前，搜索 + tier/outcome 过滤 + 清空。
/// `previewRecords` 供离屏快照注入样例数据（不写盘）。
struct NotificationHistorySheet: View {
    @Environment(\.appAccent) private var appAccent: Color
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = NotificationHistoryStore.shared
    let previewRecords: [NotificationHistoryCore.Record]?

    @State private var query = ""
    @State private var tierFilter = "all"
    @State private var outcomeFilter = "all"

    init(previewRecords: [NotificationHistoryCore.Record]? = nil) {
        self.previewRecords = previewRecords
    }

    private var source: [NotificationHistoryCore.Record] {
        previewRecords ?? store.records
    }

    private var rows: [NotificationHistoryCore.Record] {
        NotificationHistoryCore.filter(
            source, query: query,
            tier: tierFilter == "all" ? nil : tierFilter,
            outcome: outcomeFilter == "all" ? nil : outcomeFilter,
            limit: NotificationHistoryCore.cap)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "bell.badge")
                    .foregroundStyle(appAccent)
                Text(String(localized: "Notification History"))
                    .font(.system(size: 13, weight: .semibold))
                Text("\(source.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Clear All")) {
                    if previewRecords == nil {
                        store.clearAll()
                    }
                }
                .font(.caption)
                .disabled(source.isEmpty || previewRecords != nil)
                .accessibilityIdentifier("notif.history.clear")
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField(String(localized: "Search notifications"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .accessibilityIdentifier("notif.history.search")
                Picker("", selection: $tierFilter) {
                    Text(String(localized: "All")).tag("all")
                    Text(String(localized: "Routine")).tag("routine")
                    Text(String(localized: "Urgent")).tag("urgent")
                }
                .labelsHidden()
                .frame(width: 96)
                .accessibilityIdentifier("notif.history.tier")
                Picker("", selection: $outcomeFilter) {
                    Text(String(localized: "All")).tag("all")
                    Text(String(localized: "Delivered")).tag("delivered")
                    Text(String(localized: "Held")).tag("held")
                    Text(String(localized: "Digest")).tag("digest")
                }
                .labelsHidden()
                .frame(width: 108)
                .accessibilityIdentifier("notif.history.outcome")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.4))

            Divider()

            if rows.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bell.slash")
                        .font(.system(size: 24))
                        .foregroundStyle(.tertiary)
                    Text(String(localized: "No notifications yet"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(rows) { record in
                            row(record)
                            Divider().opacity(0.4)
                        }
                    }
                }
            }
        }
        .frame(width: 520, height: 460)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("notif.history.sheet")
    }

    private func row(_ record: NotificationHistoryCore.Record) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(record.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                chip(record.tier, color: record.tier == "urgent" ? .red : .secondary)
                chip(record.outcome, color: outcomeColor(record.outcome))
                Spacer()
                Text(timeText(record.createdAt))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            Text(record.body)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("notif.history.row.\(record.id.uuidString)")
    }

    private func chip(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 8.5, weight: .medium))
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.15)))
            .foregroundStyle(color)
    }

    private func outcomeColor(_ outcome: String) -> Color {
        switch outcome {
        case "delivered": return .green
        case "held": return .orange
        case "digest": return appAccent
        default: return .secondary
        }
    }

    private func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}
