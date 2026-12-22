import SwiftUI

/// 定时工作流配置 Sheet（v0.9.49 W-21）：五模式周期 + 非敏感输入 + 预检/needs-review。
struct WorkflowScheduleSheet: View {
    let workflow: Workflow
    let onChanged: () -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var scheduler = AgentScheduler.shared
    @State private var mode = "everyMinutes"
    @State private var everyMinutes = 60
    @State private var hour = 9
    @State private var minute = 0
    @State private var weekday = 2
    @State private var monthDay = 1
    @State private var onceAt = Date().addingTimeInterval(3600)
    @State private var overrides: [String: String] = [:]
    @State private var timeZone = ""
    @State private var errorText: String?

    private var existingTask: AgentScheduler.ScheduledTask? {
        scheduler.workflowSchedule(for: workflow.id)
    }

    private var inputDefinitions: [Workflow.Input] {
        (workflow.inputs ?? []).filter { !$0.sensitive }
    }

    private var spec: WorkflowScheduleRecurrenceCore.Spec {
        switch mode {
        case "daily": return .daily(hour: hour, minute: minute)
        case "weekly": return .weekly(weekday: weekday, hour: hour, minute: minute)
        case "monthly": return .monthly(day: monthDay, hour: hour, minute: minute)
        case "once": return .once(at: onceAt)
        default: return .everyMinutes(everyMinutes)
        }
    }

    private var recurrence: AgentScheduler.ScheduledTask.Recurrence {
        switch spec {
        case .everyMinutes(let n): return .everyMinutes(n)
        case .daily(let h, let m): return .daily(hour: h, minute: m)
        case .weekly(let w, let h, let m): return .weekly(weekday: w, hour: h, minute: m)
        case .monthly(let d, let h, let m): return .monthly(day: d, hour: h, minute: m)
        case .once(let at): return .once(at: at)
        }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.badge.checkmark",
            title: String(format: String(localized: "Schedule “%@”"), workflow.name),
            subtitle: String(localized: "Runs off-screen without the model; only non-sensitive declared inputs can be set."),
            width: 600,
            height: 680,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if workflow.steps.contains(where: { $0.sensitive }) {
                        DesireSheetNotice(kind: .warning, message: String(localized: "This workflow has sensitive steps — scheduled runs can't fill values."))
                    } else if existingTask?.workflowInputSignature != nil,
                              existingTask?.workflowInputSignature != WorkflowScheduleInputCore.signature(for: workflow) {
                        DesireSheetNotice(kind: .warning, message: String(localized: "Workflow inputs changed since this schedule was saved — review and save again."))
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(String(localized: "Repeat"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Picker("", selection: $mode) {
                                Text(String(localized: "Minutes")).tag("everyMinutes")
                                Text(String(localized: "Daily")).tag("daily")
                                Text(String(localized: "Weekly")).tag("weekly")
                                Text(String(localized: "Monthly")).tag("monthly")
                                Text(String(localized: "Once")).tag("once")
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .accessibilityIdentifier("workflow.schedule.mode")
                            if mode == "everyMinutes" {
                                HStack(spacing: 6) {
                                    Text(String(localized: "Every"))
                                        .font(.system(size: 11)).foregroundStyle(.secondary)
                                    TextField("", value: $everyMinutes, format: .number)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 70)
                                        .accessibilityIdentifier("workflow.schedule.interval")
                                    Text(String(localized: "minutes (5–10080)"))
                                        .font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                            } else {
                                if mode == "weekly" {
                                    HStack {
                                        Text(String(localized: "Weekday"))
                                            .font(.system(size: 11)).foregroundStyle(.secondary)
                                        Picker("", selection: $weekday) {
                                            ForEach([(1, "Sunday"), (2, "Monday"), (3, "Tuesday"),
                                                     (4, "Wednesday"), (5, "Thursday"), (6, "Friday"),
                                                     (7, "Saturday")], id: \.0) { day, name in
                                                Text(String(localized: String.LocalizationValue(name))).tag(day)
                                            }
                                        }
                                        .labelsHidden()
                                        .frame(width: 150)
                                        Spacer()
                                    }
                                }
                                if mode == "monthly" {
                                    HStack {
                                        Text(String(localized: "Day"))
                                            .font(.system(size: 11)).foregroundStyle(.secondary)
                                        TextField("", value: $monthDay, format: .number)
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 56)
                                            .accessibilityIdentifier("workflow.schedule.day")
                                        Text(String(localized: "of month (1–28)"))
                                            .font(.system(size: 11)).foregroundStyle(.secondary)
                                        Spacer()
                                    }
                                }
                                if mode == "once" {
                                    DatePicker(String(localized: "Run at"), selection: $onceAt,
                                               displayedComponents: [.date, .hourAndMinute])
                                        .datePickerStyle(.compact)
                                        .accessibilityIdentifier("workflow.schedule.once")
                                } else {
                                    HStack(spacing: 8) {
                                        Text(String(localized: "Time"))
                                            .font(.system(size: 11)).foregroundStyle(.secondary)
                                        Picker("", selection: $hour) {
                                            ForEach(0..<24, id: \.self) { h in
                                                Text(String(format: "%02d", h)).tag(h)
                                            }
                                        }
                                        .labelsHidden().frame(width: 68)
                                        Text(":")
                                        Picker("", selection: $minute) {
                                            ForEach(0..<60, id: \.self) { m in
                                                Text(String(format: "%02d", m)).tag(m)
                                            }
                                        }
                                        .labelsHidden().frame(width: 68)
                                        Spacer()
                                    }
                                }
                            }
                            if let failure = WorkflowScheduleRecurrenceCore.validate(spec) {
                                Text(failure.message)
                                    .font(.system(size: 10.5)).foregroundStyle(.red)
                            } else if let next = WorkflowScheduleRecurrenceCore.nextRun(
                                after: Date(), spec: spec,
                                calendar: TaskCalendar.calendar(forTimeZone: timeZone.isEmpty ? nil : timeZone)) {
                                Text(String(format: String(localized: "Next run: %@ (%@)"),
                                            Self.dateText(next), Self.zoneLabel(timeZone)))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .accessibilityIdentifier("workflow.schedule.next")
                            }
                            if existingTask?.trigger != nil {
                                Text(String(localized: "Existing event trigger will be kept when saving this schedule."))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(localized: "Time zone"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                TextField(String(localized: "IANA time zone (empty = this Mac)"), text: $timeZone)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12, design: .monospaced))
                                    .accessibilityIdentifier("workflow.schedule.timezone")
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
                            Text(String(format: String(localized: "Daily/weekly times use this zone. Currently: %@"),
                                        Self.zoneLabel(timeZone)))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("workflow.schedule.timezone.resolved")
                        }
                    }
                    if !inputDefinitions.isEmpty {
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(String(localized: "Non-sensitive inputs"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                ForEach(inputDefinitions, id: \.name) { input in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(input.name + (input.required ? " *" : ""))
                                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                        if let type = input.type, !type.isEmpty {
                                            Text(type).font(.system(size: 9)).foregroundStyle(.tertiary)
                                        }
                                        TextField(input.defaultValue ?? "", text: Binding(
                                            get: { overrides[input.name] ?? input.defaultValue ?? "" },
                                            set: { overrides[input.name] = $0 }))
                                        .textFieldStyle(.roundedBorder)
                                        .controlSize(.small)
                                        .accessibilityIdentifier("workflow.schedule.input.\(input.name)")
                                    }
                                }
                            }
                        }
                    }
                    if !(workflow.inputs ?? []).filter({ $0.sensitive }).isEmpty {
                        Text(String(localized: "Sensitive inputs are omitted and cannot be used in scheduled runs."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                }
            },
            footer: {
                HStack {
                    if existingTask != nil {
                        Button(String(localized: "Remove Schedule"), role: .destructive) {
                            scheduler.removeWorkflowSchedule(workflow.id)
                            onChanged()
                            dismiss()
                        }
                    }
                    Spacer()
                    Button(String(localized: "Save Schedule")) { save() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(workflow.steps.contains(where: { $0.sensitive }))
                        .accessibilityIdentifier("workflow.schedule.save")
                }
            }
        )
        .accessibilityIdentifier("workflow.schedule.sheet")
        .onAppear {
            if let task = existingTask {
                load(task.recurrence)
                timeZone = task.timeZone ?? ""
                if let saved = task.workflowInputs { overrides = saved }
            }
        }
    }

    private func load(_ recurrence: AgentScheduler.ScheduledTask.Recurrence) {
        switch recurrence {
        case .everyMinutes(let n):
            mode = "everyMinutes"; everyMinutes = n
        case .daily(let h, let m):
            mode = "daily"; hour = h; minute = m
        case .weekly(let w, let h, let m):
            mode = "weekly"; weekday = w; hour = h; minute = m
        case .monthly(let d, let h, let m):
            mode = "monthly"; monthDay = d; hour = h; minute = m
        case .once(let at):
            mode = "once"; onceAt = at
        }
    }

    private func save() {
        if let failure = WorkflowScheduleRecurrenceCore.validate(spec) {
            errorText = failure.message
            return
        }
        let explicit = overrides.filter { !$0.value.isEmpty }
        let normalizedZone: String?
        switch ScheduleTimeZoneCore.validatedTimeZone(timeZone) {
        case .failure(let failure):
            errorText = failure.message
            return
        case .success(let zone):
            normalizedZone = zone
        }
        switch WorkflowScheduleInputCore.normalizedOverrides(workflow, overrides: explicit) {
        case .failure(let failure):
            errorText = failure.message
        case .success:
            guard scheduler.scheduleWorkflow(
                workflow, recurrence: recurrence, inputs: explicit,
                timeZoneUpdate: ScheduleTimeZoneUpdate(set: true, value: normalizedZone)) != nil else {
                errorText = String(localized: "Could not schedule this workflow with those inputs.")
                return
            }
            onChanged()
            dismiss()
        }
    }

    private static func dateText(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }

    private static func zoneLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return String(localized: "This Mac") }
        let resolved = TaskCalendar.resolvedTimeZone(trimmed)
        return resolved.valid ? resolved.identifier : String(localized: "Unknown zone (falls back to this Mac)")
    }
}
