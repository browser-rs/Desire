import AppKit
import SwiftUI

/// 定时任务配置版本历史 Sheet（v0.9.43 W-15）：时间线、字段差异与确认恢复。
struct TaskConfigHistorySheet: View {
    private enum PendingAction: Equatable {
        case restore(UUID)
        case clear
    }

    let taskID: UUID
    private let injectedTask: AgentScheduler.ScheduledTask?
    private let injectedEntries: [TaskConfigHistoryCore.Snapshot]?

    @ObservedObject private var scheduler = AgentScheduler.shared
    @ObservedObject private var store = TaskConfigHistoryStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selectedEntryID: UUID?
    @State private var pendingAction: PendingAction?
    @State private var resultText: String?
    @State private var resultIsError = false

    init(taskID: UUID,
         injectedTask: AgentScheduler.ScheduledTask? = nil,
         injectedEntries: [TaskConfigHistoryCore.Snapshot]? = nil) {
        self.taskID = taskID
        self.injectedTask = injectedTask
        self.injectedEntries = injectedEntries
    }

    private var isInjected: Bool {
        injectedTask != nil || injectedEntries != nil
    }

    private var task: AgentScheduler.ScheduledTask? {
        injectedTask ?? scheduler.tasks.first(where: { $0.id == taskID })
    }

    private var entries: [TaskConfigHistoryCore.Snapshot] {
        injectedEntries ?? store.entries(for: taskID)
    }

    private var selectedEntry: TaskConfigHistoryCore.Snapshot? {
        if let selectedEntryID,
           let hit = entries.first(where: { $0.id == selectedEntryID }) {
            return hit
        }
        return entries.first(where: { !isCurrent($0) }) ?? entries.first
    }

    private var canRestoreSelected: Bool {
        guard !isInjected, let entry = selectedEntry, let task else { return false }
        return entry.configHash != TaskConfigHistoryCore.contentHash(
            TaskConfigHistoryCore.config(from: task))
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(format: String(localized: "Task Config History · %@"),
                          task?.name ?? taskID.uuidString),
            subtitle: taskID.uuidString,
            width: 760,
            height: 580,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("task.config.history.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
            currentLine
            if !isInjected, store.loadWarning != nil {
                Text(String(localized: "Configuration history file was unreadable; starting with an empty history."))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("task.config.history.warning")
            }
            if entries.isEmpty {
                emptyState
            } else {
                HStack(alignment: .top, spacing: 12) {
                    timeline
                    Divider()
                    detailPane
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if let resultText {
                Text(resultText)
                    .font(.caption)
                    .foregroundStyle(resultIsError ? Color.red : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("task.config.history.result")
            }
            if let pendingAction {
                confirmationBox(pendingAction)
            }
                }
            },
            footer: { footer })
        .accessibilityIdentifier("task.config.history.sheet")
        .onAppear {
            if selectedEntryID == nil {
                selectedEntryID = entries.first(where: { !isCurrent($0) })?.id
                    ?? entries.first?.id
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(format: String(localized: "Task Config History · %@"),
                            task?.name ?? taskID.uuidString))
                    .font(.headline)
                    .lineLimit(1)
                Text(taskID.uuidString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(String(localized: "Close")) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("task.config.history.close")
        }
    }

    @ViewBuilder
    private var currentLine: some View {
        if let task {
            HStack(spacing: 10) {
                Text(TaskConfigHistoryService.summaryText(
                    for: TaskConfigHistoryCore.config(from: task)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer()
                Text(String(format: String(localized: "%lld version(s)"),
                            Int64(entries.count)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("task.config.history.current")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "clock")
                .font(.system(size: 22))
                .foregroundStyle(.tertiary)
            Text(task == nil
                 ? String(localized: "Task not found.")
                 : String(localized: "No configuration versions recorded for this task yet."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("task.config.history.empty")
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Timeline"))
                .font(.system(size: 11, weight: .semibold))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(entries) { entry in
                        revisionRow(entry)
                    }
                }
                .padding(2)
            }
            .accessibilityIdentifier("task.config.history.list")
        }
        .frame(width: 248)
    }

    private func revisionRow(_ entry: TaskConfigHistoryCore.Snapshot) -> some View {
        let selected = selectedEntry?.id == entry.id
        let current = isCurrent(entry)
        return Button {
            selectedEntryID = entry.id
            pendingAction = nil
        } label: {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.capturedAt.formatted(
                        .dateTime.month().day().hour().minute()))
                        .font(.system(size: 11, weight: .medium))
                    Text(entry.config.name)
                        .font(.system(size: 10.5))
                        .lineLimit(1)
                    Text(TaskConfigHistoryService.summaryText(for: entry.config))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Text(reasonText(entry.reason) + " · "
                         + String(format: String(localized: "%lld bytes"),
                                  Int64(entry.promptBytes)))
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                if current {
                    Text(String(localized: "Current version"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tint)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(selected ? Color.primary.opacity(0.10) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("task.config.history.row.\(entry.id.uuidString)")
    }

    @ViewBuilder
    private var detailPane: some View {
        if let entry = selectedEntry, let task {
            let current = TaskConfigHistoryCore.config(from: task)
            let diff = TaskConfigHistoryCore.diff(current: current, snapshot: entry.config)
            let merged = TaskConfigHistoryCore.mergedSecretState(
                current: task, snapshot: entry.config)
            VStack(alignment: .leading, spacing: 7) {
                Text(String(localized: "Selected version"))
                    .font(.system(size: 11, weight: .semibold))
                Text(String(format: String(localized: "%@ · %@ · %@"),
                            entry.capturedAt.formatted(
                                .dateTime.month().day().hour().minute()),
                            reasonText(entry.reason), entry.config.name))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                if diff.changedFields.isEmpty {
                    Text(String(localized: "No configuration changes vs current."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(String(format: String(localized: "Changed: %@"),
                                diff.changedFields.joined(separator: ", ")))
                        .font(.system(size: 10.5, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(String(format: String(localized: "Prompt: %@ chars"),
                            signedDelta(diff.promptCharDelta)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                if let before = diff.promptPreviewBefore {
                    Text(String(localized: "Before"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(before)
                        .font(.system(size: 10.5, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let after = diff.promptPreviewAfter {
                    Text(String(localized: "After"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(after)
                        .font(.system(size: 10.5, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if diff.recurrenceChanged {
                    Text(String(format: String(localized: "Schedule: %@ → %@"),
                                TaskConfigHistoryService.recurrenceText(current.recurrence),
                                TaskConfigHistoryService.recurrenceText(entry.config.recurrence)))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                if current.isEnabled != entry.config.isEnabled {
                    Text(String(format: String(localized: "Enabled: %@ → %@"),
                                current.isEnabled ? String(localized: "Enabled")
                                                  : String(localized: "disabled"),
                                entry.config.isEnabled ? String(localized: "Enabled")
                                                       : String(localized: "disabled")))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                if diff.chainChanged {
                    Text(String(format: String(localized: "Chain: %@ → %@"),
                                current.chainTo ?? String(localized: "none"),
                                entry.config.chainTo ?? String(localized: "none")))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                if diff.dependenciesChanged {
                    Text(String(format: String(localized: "Dependencies: %@ → %@"),
                                dependenciesText(current.dependsOn),
                                dependenciesText(entry.config.dependsOn)))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                if diff.triggerChanged {
                    Text(String(format: String(localized: "Trigger: %@ → %@"),
                                triggerText(current.trigger),
                                triggerText(entry.config.trigger)))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                if entry.config.trigger?.kind == "webhook" {
                    Text(merged.secretPreserved
                         ? String(localized: "Webhook secrets: current kept")
                         : String(localized: "Webhook secrets: no current secret (restore will warn)"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(merged.secretPreserved ? Color.secondary : Color.orange)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            .accessibilityIdentifier("task.config.history.diff")
        } else {
            Text(String(localized: "Task not found."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("task.config.history.diff")
        }
    }

    private func confirmationBox(_ action: PendingAction) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(action == .clear
                 ? String(localized: "Clear configuration history?")
                 : String(localized: "Restore this configuration version?"))
                .font(.system(size: 11, weight: .semibold))
            Text(action == .clear
                 ? String(localized: "This removes only this task's local configuration versions. The task, run records and queue stay unchanged.")
                 : String(localized: "Only the task configuration is restored. Run records, queue and active sessions stay untouched. Current webhook secrets are kept when the restored trigger is webhook; a missing secret is reported as a warning."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(String(localized: "Confirm")) { confirmAction(action) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("task.config.history.confirm")
                Button(String(localized: "Cancel")) { pendingAction = nil }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Spacer()
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(String(localized: "Restoring changes configuration only; runtime state, run records and queue stay untouched."))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(String(localized: "Restore This Version…")) {
                guard let entry = selectedEntry else { return }
                resultText = nil
                pendingAction = .restore(entry.id)
            }
            .disabled(!canRestoreSelected)
            .accessibilityIdentifier("task.config.history.restore")
            Button(String(localized: "Clear History…")) {
                resultText = nil
                pendingAction = .clear
            }
            .disabled(isInjected || entries.isEmpty)
            .accessibilityIdentifier("task.config.history.clear")
        }
    }

    private func isCurrent(_ entry: TaskConfigHistoryCore.Snapshot) -> Bool {
        guard let task else { return false }
        return entry.configHash == TaskConfigHistoryCore.contentHash(
            TaskConfigHistoryCore.config(from: task))
    }

    private func reasonText(_ reason: TaskConfigHistoryCore.Reason) -> String {
        switch reason {
        case .create: return String(localized: "Create")
        case .change: return String(localized: "Changed")
        case .beforeRestore: return String(localized: "before restore")
        case .restore: return String(localized: "Restore")
        }
    }

    private func signedDelta(_ delta: Int) -> String {
        delta > 0 ? "+\(delta)" : "\(delta)"
    }

    private func dependenciesText(_ deps: [String]?) -> String {
        guard let deps, !deps.isEmpty else { return String(localized: "none") }
        return deps.joined(separator: ", ")
    }

    private func triggerText(_ trigger: TaskConfigHistoryCore.TriggerConfig?) -> String {
        guard let trigger else { return String(localized: "none") }
        let count = trigger.conditions?.count ?? 0
        if count > 0 {
            return "\(trigger.kind) · \(String(format: String(localized: "%lld condition(s)"), Int64(count)))"
        }
        return trigger.kind
    }

    private func confirmAction(_ action: PendingAction) {
        pendingAction = nil
        switch action {
        case .restore(let entryID):
            performRestore(entryID)
        case .clear:
            performClear()
        }
    }

    private func performRestore(_ entryID: UUID) {
        resultText = nil
        let payload = TaskConfigHistoryService.restore(
            taskID: taskID, entryID: entryID, confirm: true)
        if (payload["ok"] as? Bool) == true {
            var parts = [String(localized: "Configuration restored.")]
            if (payload["webhookSecretPreserved"] as? Bool) == true {
                parts.append(String(localized: "Current webhook secrets were kept."))
            }
            if let warnings = payload["warnings"] as? [String] {
                for warning in warnings {
                    parts.append(TaskConfigHistoryService.warningText(warning))
                }
            }
            resultText = parts.joined(separator: " ")
            resultIsError = false
            selectedEntryID = nil
        } else {
            let code = payload["code"] as? String ?? "restore-failed"
            resultText = String(format: String(localized: "Restore failed: %@"),
                                TaskConfigHistoryService.message(for: code))
            resultIsError = true
        }
    }

    private func performClear() {
        resultText = nil
        let payload = TaskConfigHistoryService.clear(taskID: taskID, confirm: true)
        if (payload["ok"] as? Bool) == true {
            let removed = payload["removed"] as? Int ?? 0
            resultText = String(format: String(localized: "Cleared %lld version(s)."),
                                Int64(removed))
            resultIsError = false
            selectedEntryID = nil
        } else {
            let code = payload["code"] as? String ?? "history-write-failed"
            resultText = String(format: String(localized: "Clear failed: %@"),
                                TaskConfigHistoryService.message(for: code))
            resultIsError = true
        }
    }
}
