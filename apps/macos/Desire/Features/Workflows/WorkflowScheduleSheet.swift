import SwiftUI

/// 定时工作流配置 Sheet（v0.9.48 W-20）：周期 + 非敏感输入 + 预检/needs-review。
struct WorkflowScheduleSheet: View {
    let workflow: Workflow
    let onChanged: () -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var scheduler = AgentScheduler.shared
    @State private var interval = "hourly"
    @State private var overrides: [String: String] = [:]
    @State private var errorText: String?

    private var existingTask: AgentScheduler.ScheduledTask? {
        scheduler.workflowSchedule(for: workflow.id)
    }

    private var inputDefinitions: [Workflow.Input] {
        (workflow.inputs ?? []).filter { !$0.sensitive }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.badge.checkmark",
            title: String(format: String(localized: "Schedule “%@”"), workflow.name),
            subtitle: String(localized: "Runs off-screen without the model; only non-sensitive declared inputs can be set."),
            width: 560,
            height: 560,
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
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(localized: "Repeat"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Picker("", selection: $interval) {
                                Text(String(localized: "Every hour")).tag("hourly")
                                Text(String(localized: "Daily at 09:00")).tag("daily09")
                                Text(String(localized: "Daily at 18:00")).tag("daily18")
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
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
                interval = recurrenceKey(task.recurrence)
                if let saved = task.workflowInputs { overrides = saved }
            }
        }
    }

    private func recurrenceKey(_ recurrence: AgentScheduler.ScheduledTask.Recurrence) -> String {
        switch recurrence {
        case .everyMinutes: return "hourly"
        case .daily(let h, _): return h >= 12 ? "daily18" : "daily09"
        default: return "hourly"
        }
    }

    private var recurrence: AgentScheduler.ScheduledTask.Recurrence {
        switch interval {
        case "daily09": return .daily(hour: 9, minute: 0)
        case "daily18": return .daily(hour: 18, minute: 0)
        default: return .everyMinutes(60)
        }
    }

    private func save() {
        let explicit = overrides.filter { !$0.value.isEmpty }
        switch WorkflowScheduleInputCore.normalizedOverrides(workflow, overrides: explicit) {
        case .failure(let failure):
            errorText = failure.message
        case .success:
            guard scheduler.scheduleWorkflow(workflow, recurrence: recurrence, inputs: explicit) != nil else {
                errorText = String(localized: "Could not schedule this workflow with those inputs.")
                return
            }
            onChanged()
            dismiss()
        }
    }
}
