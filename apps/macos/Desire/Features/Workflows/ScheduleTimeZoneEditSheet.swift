import SwiftUI

/// 单个定时任务时区编辑 Sheet（v0.9.50 W-22）。
struct ScheduleTimeZoneEditSheet: View {
    let task: AgentScheduler.ScheduledTask
    @ObservedObject private var scheduler = AgentScheduler.shared
    @Environment(\.dismiss) private var dismiss
    @State private var timeZone: String
    @State private var errorText: String?

    init(task: AgentScheduler.ScheduledTask) {
        self.task = task
        _timeZone = State(initialValue: task.timeZone ?? "")
    }

    private var resolvedText: String {
        let resolved = TaskCalendar.resolvedTimeZone(timeZone)
        if timeZone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return String(localized: "This Mac") + " (\(TimeZone.current.identifier))"
        }
        return resolved.valid ? resolved.identifier
            : String(localized: "Unknown zone — save is blocked until fixed")
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "globe",
            title: String(localized: "Task Time Zone"),
            subtitle: String(format: String(localized: "Daily, weekly and monthly times for “%@” use this zone."), task.name),
            width: 500,
            height: 340,
            actions: {
                Button(String(localized: "Cancel")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(String(localized: "IANA time zone (empty = this Mac)"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                TextField(String(localized: "IANA time zone (empty = this Mac)"), text: $timeZone)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12, design: .monospaced))
                                    .accessibilityIdentifier("task.timezone.field")
                                Menu(String(localized: "Common…")) {
                                    Button(String(localized: "This Mac")) { timeZone = "" }
                                    ForEach(ScheduleTimeZoneCore.commonZones, id: \.self) { zone in
                                        Button(zone) { timeZone = zone }
                                    }
                                }
                                .menuStyle(.borderlessButton)
                                .controlSize(.small)
                                .frame(width: 92)
                            }
                            Text(String(format: String(localized: "Resolved: %@"), resolvedText))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("task.timezone.resolved")
                        }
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
                        .accessibilityIdentifier("task.timezone.save")
                }
            }
        )
        .accessibilityIdentifier("task.timezone.sheet")
    }

    private func save() {
        switch ScheduleTimeZoneCore.validatedTimeZone(timeZone) {
        case .failure(let failure):
            errorText = failure.message
        case .success(let zone):
            scheduler.setTimeZone(zone, for: task.id)
            dismiss()
        }
    }
}
