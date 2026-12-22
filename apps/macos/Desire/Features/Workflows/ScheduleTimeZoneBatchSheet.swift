import SwiftUI

/// 批量时区/分钟偏移 Sheet（v0.9.50 W-22）：预览 → 原子应用 → 一步撤销。
struct ScheduleTimeZoneBatchSheet: View {
    @ObservedObject private var scheduler = AgentScheduler.shared
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<UUID> = []
    @State private var setTimeZone = false
    @State private var timeZone = ""
    @State private var shiftMinutes = 0
    @State private var plan: ScheduleTimeZoneCore.Plan?
    @State private var undoToken: UUID?
    @State private var message: String?
    @State private var errorText: String?

    private let shiftChoices = [-120, -60, -30, -15, 0, 15, 30, 60, 120]

    var body: some View {
        DesireSheetScaffold(
            icon: "globe.badge.chevron.backward",
            title: String(localized: "Time Zones & Offsets"),
            subtitle: String(localized: "Preview changes for selected tasks, apply atomically, then undo in one step."),
            width: 700,
            height: 640,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 8) {
                                Toggle(String(localized: "Change time zone"), isOn: $setTimeZone)
                                    .toggleStyle(.checkbox)
                                    .controlSize(.small)
                                    .accessibilityIdentifier("schedule.batch.setTimeZone")
                                HStack(spacing: 8) {
                                    TextField(String(localized: "IANA time zone (empty = this Mac)"), text: $timeZone)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 12, design: .monospaced))
                                        .disabled(!setTimeZone)
                                        .accessibilityIdentifier("schedule.batch.timeZone")
                                    Menu(String(localized: "Common…")) {
                                        Button(String(localized: "This Mac")) { timeZone = ""; resetPreview() }
                                        ForEach(ScheduleTimeZoneCore.commonZones, id: \.self) { zone in
                                            Button(zone) { timeZone = zone; resetPreview() }
                                        }
                                    }
                                    .menuStyle(.borderlessButton)
                                    .controlSize(.small)
                                    .frame(width: 92)
                                    .disabled(!setTimeZone)
                                }
                                HStack(spacing: 8) {
                                    Text(String(localized: "Shift local time"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                    Picker("", selection: $shiftMinutes) {
                                        ForEach(shiftChoices, id: \.self) { value in
                                            Text(value == 0 ? String(localized: "No shift")
                                                : String(format: String(localized: "%+d min"), value)).tag(value)
                                        }
                                    }
                                    .labelsHidden()
                                    .frame(width: 120)
                                    .accessibilityIdentifier("schedule.batch.shift")
                                    Spacer()
                                }
                            }
                        }
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(String(localized: "Tasks"))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button(String(localized: "Select All")) {
                                        selected = Set(scheduler.tasks.map(\.id))
                                        resetPreview()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(scheduler.tasks.isEmpty)
                                    Button(String(localized: "Clear")) {
                                        selected.removeAll()
                                        resetPreview()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                                if scheduler.tasks.isEmpty {
                                    Text(String(localized: "No scheduled tasks yet."))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.tertiary)
                                } else {
                                    ForEach(scheduler.tasks) { task in
                                        Toggle(isOn: Binding(
                                            get: { selected.contains(task.id) },
                                            set: { on in
                                                if on { selected.insert(task.id) } else { selected.remove(task.id) }
                                                resetPreview()
                                            })) {
                                            HStack(spacing: 6) {
                                                Text(task.name).font(.system(size: 11.5, weight: .medium))
                                                Text(task.recurrenceText)
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(.secondary)
                                                Spacer()
                                                Text(Self.zoneText(task.timeZone))
                                                    .font(.system(size: 10, design: .monospaced))
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                        .toggleStyle(.checkbox)
                                        .controlSize(.small)
                                        .accessibilityIdentifier("schedule.batch.task.\(task.id.uuidString)")
                                    }
                                }
                            }
                        }
                        if let plan {
                            DesireSectionCard {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(String(format: String(localized: "Preview: %lld update · %lld skipped"),
                                                Int64(plan.updateCount), Int64(plan.skipCount)))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        ForEach(Array(plan.items.enumerated()), id: \.offset) { _, item in
                                            HStack(alignment: .top, spacing: 8) {
                                                Text(item.action == "update"
                                                     ? String(localized: "UPDATE") : String(localized: "SKIP"))
                                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(item.action == "update" ? .green : .orange)
                                                    .frame(width: 54, alignment: .leading)
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(item.name).font(.system(size: 11.5, weight: .medium))
                                                    if item.action == "update" {
                                                        Text(String(format: String(localized: "Time zone: %@ → %@"),
                                                                    Self.zoneText(item.oldTimeZone),
                                                                    Self.zoneText(item.newTimeZone)))
                                                            .font(.system(size: 10.5)).foregroundStyle(.secondary)
                                                        Text(String(format: String(localized: "Schedule: %@ → %@"),
                                                                    ScheduleTimeZoneCore.recurrenceText(item.oldRecurrence),
                                                                    ScheduleTimeZoneCore.recurrenceText(item.newRecurrence)))
                                                            .font(.system(size: 10.5)).foregroundStyle(.secondary)
                                                        Text(String(format: String(localized: "Next: %@ → %@"),
                                                                    Self.dateText(item.oldNextRun), Self.dateText(item.newNextRun)))
                                                            .font(.system(size: 10)).foregroundStyle(.tertiary)
                                                    } else {
                                                        Text(item.reason ?? String(localized: "Skipped"))
                                                            .font(.system(size: 10.5)).foregroundStyle(.secondary)
                                                    }
                                                }
                                            }
                                            .padding(.vertical, 2)
                                        }
                                    }
                                }
                            }
                        if let message {
                            DesireSheetNotice(kind: .success, message: message)
                        }
                        if let errorText {
                            DesireSheetNotice(kind: .error, message: errorText)
                        }
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    if let undoToken {
                        Button(String(localized: "Undo")) { undo(undoToken) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("schedule.batch.undo")
                    }
                    Spacer()
                    Button(String(localized: "Preview")) { preview() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("schedule.batch.preview")
                    Button(String(localized: "Apply")) { apply() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(plan == nil || (plan?.updateCount ?? 0) == 0)
                        .accessibilityIdentifier("schedule.batch.apply")
                }
            }
        )
        .accessibilityIdentifier("schedule.batch.sheet")
        .onAppear { selected = Set(scheduler.tasks.map(\.id)) }
        .onChange(of: setTimeZone) { _, _ in resetPreview() }
        .onChange(of: timeZone) { _, _ in resetPreview() }
        .onChange(of: shiftMinutes) { _, _ in resetPreview() }
    }

    private func currentRequest() -> ScheduleTimeZoneCore.Request {
        let zone: String?
        if setTimeZone {
            let trimmed = timeZone.trimmingCharacters(in: .whitespacesAndNewlines)
            zone = trimmed.isEmpty ? nil : trimmed
        } else {
            zone = nil
        }
        let shift = shiftMinutes == 0 ? nil : shiftMinutes
        return ScheduleTimeZoneCore.Request(
            taskIDs: selected.isEmpty ? nil : Array(selected),
            names: nil, setTimeZone: setTimeZone, timeZone: zone, shiftMinutes: shift)
    }

    private func preview() {
        errorText = nil
        message = nil
        guard !selected.isEmpty else {
            plan = nil
            errorText = ScheduleTimeZoneCore.Failure.noTargets.message
            return
        }
        switch scheduler.buildScheduleBatchPlan(request: currentRequest()) {
        case .success(let value):
            plan = value
        case .failure(let failure):
            plan = nil
            errorText = failure.message
        }
    }

    private func apply() {
        guard let plan else { return }
        switch scheduler.applyScheduleBatchPlan(planID: plan.planID, planHash: plan.planHash) {
        case .success(let result):
            self.plan = nil
            undoToken = scheduler.lastScheduleBatchUndoToken
            errorText = nil
            message = String(format: String(localized: "Updated %lld task(s); %lld skipped."),
                             Int64(result.updated), Int64(result.skipped))
        case .failure(let failure):
            errorText = failure.message
        }
    }

    private func undo(_ token: UUID) {
        switch scheduler.undoLastScheduleBatch(token: token) {
        case .success(let restored):
            undoToken = nil
            errorText = nil
            message = String(format: String(localized: "Undid schedule changes for %lld task(s)."),
                             Int64(restored))
        case .failure(let failure):
            errorText = failure.message
        }
    }

    private func resetPreview() {
        plan = nil
        errorText = nil
    }

    private static func zoneText(_ raw: String?) -> String {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return String(localized: "This Mac") }
        let resolved = TaskCalendar.resolvedTimeZone(trimmed)
        return resolved.valid ? resolved.identifier : trimmed
    }

    private static func dateText(_ date: Date?) -> String {
        guard let date else { return "—" }
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f.string(from: date)
    }
}
