import SwiftUI

/// 运营日历提醒配置 Sheet（v0.9.49 P-21，v0.9.50 P-22 多时段/星期）。
struct PromotionReminderSheet: View {
    @ObservedObject private var store = PromotionReminderStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var enabled = false
    @State private var slots: [PromotionReminderCore.Slot] = []
    @State private var weekdays: Set<Int> = Set(PromotionReminderCore.allWeekdays)
    @State private var errorText: String?

    private let displayWeekdays: [(Int, String)] = [
        (2, "Monday"), (3, "Tuesday"), (4, "Wednesday"), (5, "Thursday"),
        (6, "Friday"), (7, "Saturday"), (1, "Sunday"),
    ]

    private var queue: [PromotionCalendar.Entry] {
        let entries = PromotionCalendar.entries(posts: PromotionStore.shared.posts,
                                                campaigns: PromotionStore.shared.campaigns,
                                                now: Date())
        return PromotionCalendar.todayQueue(entries, now: Date())
    }

    private var previewConfig: PromotionReminderCore.Config {
        PromotionReminderCore.Config(enabled: true, slots: slots,
                                     weekdays: Array(weekdays).sorted())
    }

    private var nextReminder: Date? {
        PromotionReminderCore.nextOccurrence(after: Date(), config: previewConfig)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "bell.badge",
            title: String(localized: "Calendar Reminders"),
            subtitle: String(localized: "Reminds you up to 4 times a day on selected weekdays while Desire is running. Respects quiet hours and notification budget. Never changes posts or publishes."),
            width: 620,
            height: 650,
            actions: {
                Button(String(localized: "Cancel")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Toggle(String(localized: "Reminder enabled"), isOn: $enabled)
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .accessibilityIdentifier("promotion.reminder.enabled")
                                Text(String(localized: "Remind on"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 48), spacing: 4), count: 7),
                                          spacing: 4) {
                                    ForEach(displayWeekdays, id: \.0) { day, name in
                                        weekdayButton(day: day, name: name)
                                    }
                                }
                                if weekdays.isEmpty {
                                    Text(String(localized: "Choose at least one weekday."))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.red)
                                }
                            }
                            .disabled(!enabled)
                        }
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(String(localized: "Reminder times"))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(slots.count)/\(PromotionReminderCore.maxSlots)")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                                    HStack(spacing: 8) {
                                        Text(String(format: "%02d", index + 1))
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                            .frame(width: 18, alignment: .leading)
                                        Picker("", selection: hourBinding(for: slot.id)) {
                                            ForEach(0..<24, id: \.self) { h in
                                                Text(String(format: "%02d", h)).tag(h)
                                            }
                                        }
                                        .labelsHidden().frame(width: 68)
                                        .accessibilityIdentifier(index == 0 ? "promotion.reminder.hour"
                                            : "promotion.reminder.slot.hour.\(index)")
                                        Text(":")
                                        Picker("", selection: minuteBinding(for: slot.id)) {
                                            ForEach(0..<60, id: \.self) { m in
                                                Text(String(format: "%02d", m)).tag(m)
                                            }
                                        }
                                        .labelsHidden().frame(width: 68)
                                        .accessibilityIdentifier(index == 0 ? "promotion.reminder.minute"
                                            : "promotion.reminder.slot.minute.\(index)")
                                        Spacer()
                                        Button(role: .destructive) {
                                            removeSlot(slot.id)
                                        } label: {
                                            Image(systemName: "trash")
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .disabled(slots.count <= 1)
                                        .accessibilityIdentifier("promotion.reminder.slot.remove.\(index)")
                                    }
                                }
                                Button {
                                    addSlot()
                                } label: {
                                    Label(String(localized: "Add time"), systemImage: "plus")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(slots.count >= PromotionReminderCore.maxSlots)
                                .accessibilityIdentifier("promotion.reminder.addSlot")
                                if let next = nextReminder {
                                    Text(String(format: String(localized: "Next reminder: %@ (local time)"),
                                                next.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated)
                                                    .day().hour().minute())))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .accessibilityIdentifier("promotion.reminder.next")
                                } else if enabled {
                                    Text(String(localized: "No upcoming reminder for the selected weekdays."))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .disabled(!enabled)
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
            slots = store.config.slots
            weekdays = Set(store.config.weekdays)
        }
    }

    @ViewBuilder
    private func weekdayButton(day: Int, name: String) -> some View {
        let on = weekdays.contains(day)
        let label = Text(String(localized: String.LocalizationValue(name)))
            .font(.system(size: 10.5, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .frame(maxWidth: .infinity)
        let action = {
            if on { weekdays.remove(day) } else { weekdays.insert(day) }
            errorText = nil
        }
        if on {
            Button(action: action) { label }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityIdentifier("promotion.reminder.weekday.\(day)")
                .accessibilityAddTraits(.isSelected)
        } else {
            Button(action: action) { label }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("promotion.reminder.weekday.\(day)")
        }
    }

    private func hourBinding(for id: String) -> Binding<Int> {
        Binding(
            get: { slots.first(where: { $0.id == id })?.hour ?? 9 },
            set: { value in
                guard let index = slots.firstIndex(where: { $0.id == id }) else { return }
                slots[index].hour = value
                errorText = nil
            })
    }

    private func minuteBinding(for id: String) -> Binding<Int> {
        Binding(
            get: { slots.first(where: { $0.id == id })?.minute ?? 0 },
            set: { value in
                guard let index = slots.firstIndex(where: { $0.id == id }) else { return }
                slots[index].minute = value
                errorText = nil
            })
    }

    private func addSlot() {
        let used = Set(slots.map { $0.hour * 60 + $0.minute })
        var chosen: (Int, Int)?
        for minute in stride(from: 0, to: 60, by: 30) {
            for hour in 0..<24 where !used.contains(hour * 60 + minute) {
                chosen = (hour, minute)
                break
            }
            if chosen != nil { break }
        }
        guard let (hour, minute) = chosen else { return }
        slots.append(PromotionReminderCore.Slot(hour: hour, minute: minute))
        slots.sort { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
        errorText = nil
    }

    private func removeSlot(_ id: String) {
        guard slots.count > 1 else { return }
        slots.removeAll { $0.id == id }
        errorText = nil
    }

    private func save() {
        guard !weekdays.isEmpty else {
            errorText = PromotionReminderCore.Failure.noWeekdays.message
            return
        }
        switch store.updateConfig(enabled: enabled, slots: slots,
                                  weekdays: Array(weekdays).sorted()) {
        case .success:
            dismiss()
        case .failure(let failure):
            errorText = failure.message
        }
    }
}
