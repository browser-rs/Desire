import SwiftUI

/// 运营日历提醒配置 Sheet（v0.9.49 P-21）。
struct PromotionReminderSheet: View {
    @ObservedObject private var store = PromotionReminderStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var enabled = false
    @State private var hour = 9
    @State private var minute = 0
    @State private var errorText: String?

    private var queue: [PromotionCalendar.Entry] {
        let entries = PromotionCalendar.entries(posts: PromotionStore.shared.posts,
                                                campaigns: PromotionStore.shared.campaigns,
                                                now: Date())
        return PromotionCalendar.todayQueue(entries, now: Date())
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "bell.badge",
            title: String(localized: "Calendar Reminders"),
            subtitle: String(localized: "Reminds you once a day while Desire is running. Respects quiet hours and notification budget. Never changes posts or publishes."),
            width: 500,
            height: 470,
            actions: {
                Button(String(localized: "Cancel")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle(String(localized: "Daily reminder"), isOn: $enabled)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .accessibilityIdentifier("promotion.reminder.enabled")
                            HStack(spacing: 8) {
                                Text(String(localized: "Time"))
                                    .font(.system(size: 11)).foregroundStyle(.secondary)
                                Picker("", selection: $hour) {
                                    ForEach(0..<24, id: \.self) { h in
                                        Text(String(format: "%02d", h)).tag(h)
                                    }
                                }
                                .labelsHidden().frame(width: 68)
                                .accessibilityIdentifier("promotion.reminder.hour")
                                Text(":")
                                Picker("", selection: $minute) {
                                    ForEach(0..<60, id: \.self) { m in
                                        Text(String(format: "%02d", m)).tag(m)
                                    }
                                }
                                .labelsHidden().frame(width: 68)
                                .accessibilityIdentifier("promotion.reminder.minute")
                                Text(String(localized: "(local time)"))
                                    .font(.system(size: 10.5)).foregroundStyle(.tertiary)
                                Spacer()
                            }
                            .disabled(!enabled)
                        }
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(String(format: String(localized: "Today: %lld due · %lld overdue"),
                                        Int64(queue.count), Int64(queue.filter(\.overdue).count)))
                                .font(.system(size: 11.5, weight: .medium))
                            Text(String(localized: "Includes today's and overdue drafts plus unfinished runbook steps. Empty days stay silent."))
                                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let summary = store.lastSummary {
                        Text(String(format: String(localized: "Last reminder: %@ · %lld item(s)"),
                                    store.lastOutcome ?? "",
                                    Int64(summary.total)))
                            .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    } else if let outcome = store.lastOutcome {
                        Text(String(format: String(localized: "Last evaluation: %@"), outcome))
                            .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Save")) { save() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .accessibilityIdentifier("promotion.reminder.save")
                }
            }
        )
        .accessibilityIdentifier("promotion.reminder.sheet")
        .onAppear {
            enabled = store.config.enabled
            hour = store.config.hour
            minute = store.config.minute
        }
    }

    private func save() {
        switch store.updateConfig(enabled: enabled, hour: hour, minute: minute) {
        case .success:
            dismiss()
        case .failure(let failure):
            errorText = failure.message
        }
    }
}
