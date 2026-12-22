import SwiftUI

/// 书签健康巡检计划配置 Sheet（v0.9.49 B-22）。
struct BookmarkHealthScheduleSheet: View {
    @ObservedObject private var monitor = BookmarkHealthMonitor.shared
    @Environment(\.dismiss) private var dismiss
    @State private var enabled = false
    @State private var frequency: BookmarkHealthScheduleCore.Frequency = .daily
    @State private var weekday = 2
    @State private var hour = 9
    @State private var minute = 0
    @State private var limit = 100
    @State private var errorText: String?

    private var weekdays: [(Int, String)] {
        [(1, String(localized: "Sunday")), (2, String(localized: "Monday")),
         (3, String(localized: "Tuesday")), (4, String(localized: "Wednesday")),
         (5, String(localized: "Thursday")), (6, String(localized: "Friday")),
         (7, String(localized: "Saturday"))]
    }

    private var draft: BookmarkHealthScheduleCore.Schedule {
        .init(enabled: enabled, frequency: frequency, weekday: weekday,
              hour: hour, minute: minute, limit: limit)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "calendar.badge.clock",
            title: String(localized: "Bookmark Health Schedule"),
            subtitle: String(localized: "Runs once per day or week while Desire is open; a missed run is caught up once on next launch. Never edits bookmarks."),
            width: 540,
            height: 460,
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
                            Toggle(String(localized: "Enabled"), isOn: $enabled)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .accessibilityIdentifier("bookmark.health.schedule.enabled")
                            Picker(String(localized: "Repeat"), selection: $frequency) {
                                Text(String(localized: "Daily")).tag(BookmarkHealthScheduleCore.Frequency.daily)
                                Text(String(localized: "Weekly")).tag(BookmarkHealthScheduleCore.Frequency.weekly)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .accessibilityIdentifier("bookmark.health.schedule.frequency")
                            if frequency == .weekly {
                                HStack {
                                    Text(String(localized: "Weekday"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                    Picker("", selection: $weekday) {
                                        ForEach(weekdays, id: \.0) { day, name in
                                            Text(name).tag(day)
                                        }
                                    }
                                    .labelsHidden()
                                    .frame(width: 160)
                                    .accessibilityIdentifier("bookmark.health.schedule.weekday")
                                    Spacer()
                                }
                            }
                            HStack(spacing: 8) {
                                Text(String(localized: "Time"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Picker("", selection: $hour) {
                                    ForEach(0..<24, id: \.self) { h in
                                        Text(String(format: "%02d", h)).tag(h)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 70)
                                .accessibilityIdentifier("bookmark.health.schedule.hour")
                                Text(":")
                                Picker("", selection: $minute) {
                                    ForEach(0..<60, id: \.self) { m in
                                        Text(String(format: "%02d", m)).tag(m)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 70)
                                .accessibilityIdentifier("bookmark.health.schedule.minute")
                                Spacer()
                            }
                            HStack {
                                Text(String(localized: "Limit"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Picker("", selection: $limit) {
                                    ForEach(BookmarkHealthScheduleCore.allowedLimits, id: \.self) { n in
                                        Text("\(n)").tag(n)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 90)
                                .accessibilityIdentifier("bookmark.health.schedule.limit")
                                Spacer()
                            }
                        }
                    }
                    if let next = BookmarkHealthScheduleCore.nextRun(after: Date(), schedule: draft) {
                        Text(String(format: String(localized: "Next check: %@"),
                                    Self.dateText(next)))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("bookmark.health.schedule.next")
                    } else {
                        Text(String(localized: "Scheduled checks are off."))
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    if let last = monitor.lastScheduledAt {
                        Text(String(format: String(localized: "Last scheduled run: %@"),
                                    Self.dateText(last) + " · " + (monitor.lastRunOutcome ?? "")))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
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
                        .accessibilityIdentifier("bookmark.health.schedule.save")
                }
            }
        )
        .accessibilityIdentifier("bookmark.health.schedule.sheet")
        .onAppear {
            let s = monitor.schedule
            enabled = s.enabled
            frequency = s.frequency
            weekday = s.weekday
            hour = s.hour
            minute = s.minute
            limit = s.limit
        }
    }

    private func save() {
        switch monitor.updateSchedule(draft) {
        case .failure(let failure):
            errorText = failure.code
        case .success:
            dismiss()
        }
    }

    private static func dateText(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }
}
