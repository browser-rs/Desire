import AppKit
import SwiftUI

/// 工作流配置版本历史 Sheet（v0.9.44 W-16）：版本时间线、字段差异与确认恢复。
struct WorkflowConfigHistorySheet: View {
    private enum PendingAction: Equatable {
        case restore(UUID)
        case clear
    }

    let workflowID: UUID
    private let injectedWorkflow: Workflow?
    private let injectedEntries: [WorkflowConfigHistoryCore.Snapshot]?

    @ObservedObject private var store = WorkflowStore.shared
    @ObservedObject private var history = WorkflowConfigHistoryStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selectedEntryID: UUID?
    @State private var pendingAction: PendingAction?
    @State private var resultText: String?
    @State private var resultIsError = false

    init(workflowID: UUID,
         injectedWorkflow: Workflow? = nil,
         injectedEntries: [WorkflowConfigHistoryCore.Snapshot]? = nil) {
        self.workflowID = workflowID
        self.injectedWorkflow = injectedWorkflow
        self.injectedEntries = injectedEntries
    }

    private var isInjected: Bool {
        injectedWorkflow != nil || injectedEntries != nil
    }

    private var workflow: Workflow? {
        injectedWorkflow ?? store.workflows.first(where: { $0.id == workflowID })
    }

    private var entries: [WorkflowConfigHistoryCore.Snapshot] {
        injectedEntries ?? history.entries(for: workflowID)
    }

    private var selectedEntry: WorkflowConfigHistoryCore.Snapshot? {
        if let selectedEntryID,
           let hit = entries.first(where: { $0.id == selectedEntryID }) {
            return hit
        }
        return entries.first(where: { !isCurrent($0) }) ?? entries.first
    }

    private var currentConfig: WorkflowConfigHistoryCore.Config? {
        workflow.map { WorkflowConfigHistoryCore.config(from: $0) }
    }

    private var canRestoreSelected: Bool {
        guard !isInjected, let entry = selectedEntry, let currentConfig else { return false }
        return entry.configHash != WorkflowConfigHistoryCore.contentHash(currentConfig)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.2.circlepath",
            title: String(format: String(localized: "Workflow Config History · %@"),
                          workflow?.name ?? workflowID.uuidString),
            subtitle: workflowID.uuidString,
            width: 700,
            height: 560,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("workflow.config.history.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
            currentLine
            if !isInjected, history.loadWarning != nil {
                Text(String(localized: "Configuration history file was unreadable; starting with an empty history."))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("workflow.config.history.warning")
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
                    .accessibilityIdentifier("workflow.config.history.result")
            }
            if let pendingAction {
                confirmationBox(pendingAction)
            }
                }
            },
            footer: { footer })
        .accessibilityIdentifier("workflow.config.history.sheet")
        .onAppear {
            if selectedEntryID == nil {
                selectedEntryID = entries.first(where: { !isCurrent($0) })?.id
                    ?? entries.first?.id
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.2.circlepath")
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(format: String(localized: "Workflow Config History · %@"),
                            workflow?.name ?? workflowID.uuidString))
                    .font(.headline)
                    .lineLimit(1)
                Text(workflowID.uuidString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(String(localized: "Close")) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("workflow.config.history.close")
        }
    }

    @ViewBuilder
    private var currentLine: some View {
        if let currentConfig {
            HStack(spacing: 10) {
                Text(WorkflowConfigHistoryService.summaryText(for: currentConfig))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer()
                Text(String(format: String(localized: "%lld version(s)"),
                            Int64(entries.count)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("workflow.config.history.current")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "clock")
                .font(.system(size: 22))
                .foregroundStyle(.tertiary)
            Text(workflow == nil
                 ? String(localized: "Workflow not found.")
                 : String(localized: "No configuration versions recorded for this workflow yet."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("workflow.config.history.empty")
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Timeline"))
                .font(.system(size: 11, weight: .semibold))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(entries) { entry in
                        versionRow(entry)
                    }
                }
                .padding(2)
            }
            .accessibilityIdentifier("workflow.config.history.list")
        }
        .frame(width: 248)
    }

    private func versionRow(_ entry: WorkflowConfigHistoryCore.Snapshot) -> some View {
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
                    Text(entry.config.host)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(reasonText(entry.reason) + " · "
                         + String(format: String(localized: "%lld step(s)"),
                                  Int64(entry.stepCount)))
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
        .accessibilityIdentifier("workflow.config.history.row.\(entry.id.uuidString)")
    }

    @ViewBuilder
    private var detailPane: some View {
        if let entry = selectedEntry, let workflow, let currentConfig {
            let diff = WorkflowConfigHistoryCore.diff(
                current: currentConfig, snapshot: entry.config)
            let preview = WorkflowConfigHistoryCore.applyOutcome(
                config: entry.config, to: workflow, now: Date())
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
                if diff.changedFields.contains("name") {
                    Text(String(format: String(localized: "Name: %@ → %@"),
                                currentConfig.name, entry.config.name))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if diff.changedFields.contains("host") {
                    Text(String(format: String(localized: "Host: %@ → %@"),
                                currentConfig.host, entry.config.host))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                if diff.changedFields.contains("steps") {
                    Text(String(format: String(localized: "Steps: %lld → %lld"),
                                Int64(diff.stepCountBefore),
                                Int64(diff.stepCountAfter)))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                if !diff.firstChangedSteps.isEmpty {
                    let text = stepChangesText(diff)
                    Text(String(format: String(localized: "Changed steps: %@"), text))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if diff.changedFields.contains("inputs") {
                    Text(String(format: String(localized: "Inputs: +%lld / -%lld / edited %lld"),
                                Int64(diff.inputsAdded.count),
                                Int64(diff.inputsRemoved.count),
                                Int64(diff.inputsEdited.count)))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if !diff.inputsAdded.isEmpty {
                        inputNamesLine(String(localized: "Added inputs: %@"),
                                       names: diff.inputsAdded)
                    }
                    if !diff.inputsRemoved.isEmpty {
                        inputNamesLine(String(localized: "Removed inputs: %@"),
                                       names: diff.inputsRemoved)
                    }
                    if !diff.inputsEdited.isEmpty {
                        inputNamesLine(String(localized: "Edited inputs: %@"),
                                       names: diff.inputsEdited)
                    }
                }
                if diff.webhookChanged {
                    Text(String(format: String(localized: "Webhook flags: %@"),
                                webhookFlagsText(diff.webhookFlagChanges)))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if entry.config.webhookEnabled || entry.config.signingEnabled != nil
                    || entry.config.requireTimestamp != nil {
                    Text(preview.webhookSecretPreserved
                         ? String(localized: "Webhook secrets: current kept")
                         : String(localized: "Webhook secrets: no current secret (restore will warn)"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(preview.webhookSecretPreserved ? Color.secondary : Color.orange)
                }
                ForEach(preview.warnings, id: \.self) { warning in
                    Text(WorkflowConfigHistoryService.warningText(warning))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            .accessibilityIdentifier("workflow.config.history.diff")
        } else {
            Text(String(localized: "Workflow not found."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("workflow.config.history.diff")
        }
    }

    private func inputNamesLine(_ format: String, names: [String]) -> some View {
        Text(String(format: format, names.joined(separator: ", ")))
            .font(.system(size: 10.5, design: .monospaced))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func confirmationBox(_ action: PendingAction) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(action == .clear
                 ? String(localized: "Clear configuration history?")
                 : String(localized: "Restore this configuration version?"))
                .font(.system(size: 11, weight: .semibold))
            Text(action == .clear
                 ? String(localized: "This removes only this workflow's local configuration versions. The workflow and run records stay unchanged.")
                 : String(localized: "Only the workflow configuration is restored. Run records and recordings stay untouched; current webhook secrets are kept when available."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(String(localized: "Confirm")) { confirmAction(action) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("workflow.config.history.confirm")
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
            Text(String(localized: "Restoring changes configuration only; run records, recordings and webhook secrets stay untouched."))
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
            .accessibilityIdentifier("workflow.config.history.restore")
            Button(String(localized: "Clear History…")) {
                resultText = nil
                pendingAction = .clear
            }
            .disabled(isInjected || entries.isEmpty)
            .accessibilityIdentifier("workflow.config.history.clear")
        }
    }

    private func isCurrent(_ entry: WorkflowConfigHistoryCore.Snapshot) -> Bool {
        guard let workflow else { return false }
        return entry.configHash == WorkflowConfigHistoryCore.contentHash(
            WorkflowConfigHistoryCore.config(from: workflow))
    }

    private func reasonText(_ reason: WorkflowConfigHistoryCore.Reason) -> String {
        switch reason {
        case .create: return String(localized: "Create")
        case .change: return String(localized: "Changed")
        case .beforeRestore: return String(localized: "before restore")
        case .restore: return String(localized: "Restore")
        }
    }

    private func stepChangesText(_ diff: WorkflowConfigHistoryCore.Diff) -> String {
        diff.firstChangedSteps.map { change in
            let before = change.beforeKind ?? String(localized: "none")
            let after = change.afterKind ?? String(localized: "none")
            return "#\(change.index + 1): \(before) → \(after)"
        }.joined(separator: ", ")
    }

    private func webhookFlagsText(
        _ changes: [WorkflowConfigHistoryCore.WebhookFlagChange]) -> String {
        changes.map { change in
            "\(change.field): \(flagText(change.before)) → \(flagText(change.after))"
        }.joined(separator: ", ")
    }

    private func flagText(_ value: Bool?) -> String {
        guard let value else { return String(localized: "none") }
        return value ? String(localized: "on") : String(localized: "off")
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
        let payload = WorkflowConfigHistoryService.restore(
            workflowID: workflowID, entryID: entryID, confirm: true)
        if (payload["ok"] as? Bool) == true {
            var parts = [String(localized: "Configuration restored.")]
            if (payload["webhookSecretPreserved"] as? Bool) == true {
                parts.append(String(localized: "Current webhook secrets were kept."))
            }
            if let warnings = payload["warnings"] as? [String] {
                for warning in warnings {
                    parts.append(WorkflowConfigHistoryService.warningText(warning))
                }
            }
            resultText = parts.joined(separator: " ")
            resultIsError = false
            selectedEntryID = nil
        } else {
            let code = payload["code"] as? String ?? "restore-failed"
            resultText = String(format: String(localized: "Restore failed: %@"),
                                WorkflowConfigHistoryService.message(for: code))
            resultIsError = true
        }
    }

    private func performClear() {
        resultText = nil
        let payload = WorkflowConfigHistoryService.clear(
            workflowID: workflowID, confirm: true)
        if (payload["ok"] as? Bool) == true {
            let removed = payload["removed"] as? Int ?? 0
            resultText = String(format: String(localized: "Cleared %lld version(s)."),
                                Int64(removed))
            resultIsError = false
            selectedEntryID = nil
        } else {
            let code = payload["code"] as? String ?? "history-write-failed"
            resultText = String(format: String(localized: "Clear failed: %@"),
                                WorkflowConfigHistoryService.message(for: code))
            resultIsError = true
        }
    }
}
