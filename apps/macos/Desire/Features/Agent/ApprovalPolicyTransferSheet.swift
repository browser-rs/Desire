import SwiftUI

/// 站点工具策略迁移/恢复预览（v0.9.30 ②-1）：逐条展示站点、工具、现有决定、
/// 文件决定与最终处理；默认只选中新增拒绝，冲突保留本机，allow（含放宽）必须
/// 逐条显式勾选。应用只改 host 规则，不动全局模式/访问档/forceConfirm/DPP deny。
struct ApprovalPolicyTransferPreviewSheet: View {
    let preview: ApprovalPolicyTransferCore.Preview
    let onApply: (Set<String>, Set<String>) async -> ApprovalPolicyTransferCore.ApplyOutcome
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String>
    @State private var busy = false
    @State private var errorText: String?
    @State private var outcome: ApprovalPolicyTransferCore.ApplyOutcome?

    init(preview: ApprovalPolicyTransferCore.Preview,
         onApply: @escaping (Set<String>, Set<String>) async -> ApprovalPolicyTransferCore.ApplyOutcome) {
        self.preview = preview
        self.onApply = onApply
        _selected = State(initialValue: Set(preview.entries.filter(\.defaultSelected).map(\.entryID)))
    }

    private var selectedAllowIDs: Set<String> {
        Set(preview.entries.filter {
            selected.contains($0.entryID) && $0.resultDecision == .allow
        }.map(\.entryID))
    }

    var body: some View {
        let title = preview.kind == .restore
            ? String(localized: "Restore site rule backup")
            : String(localized: "Import site rules")
        DesireSheetScaffold(
            icon: preview.kind == .restore
                ? "arrow.uturn.backward.circle" : "square.and.arrow.down",
            title: title,
            width: 700,
            height: 560,
            scrollsContent: false,
            actions: {
                if busy { ProgressView().controlSize(.small) }
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    summary
                    if preview.entries.isEmpty {
                        Text(String(localized: "No host site rules to review."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(preview.entries, id: \.entryID) { entry in
                                    row(entry)
                                }
                            }
                        }
                    }
                    Text(preview.kind == .restore
                         ? String(localized: "Rules that still match the migration result are selected by default. Rules changed since then are conflicts and need an explicit choice; rules created later are never removed.")
                         : String(localized: "Only new deny rules are selected by default. Conflicts keep your local rule unless you choose to override; allow rules (including relaxations) must be selected individually. Existing global modes, access levels, force-confirm and DPP guards are never changed."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let outcome, outcome.ok {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(format: String(localized: "Applied %lld rules."), outcome.applied))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.green)
                            if !outcome.changes.isEmpty {
                                Text(outcome.changes.map { change in
                                    "\(change.toolName) · \(change.host) → "
                                        + (change.resultDecision.map(decisionLabel) ?? String(localized: "Ask (no rule)"))
                                }.joined(separator: "  ·  "))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                            }
                        }
                        .accessibilityIdentifier("agent.policyTransfer.result")
                    }
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("agent.policyTransfer.error")
                    }
                }
            },
            footer: {
                HStack {
                    Text(String(format: String(localized: "Selected: %lld"), selected.count))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if outcome?.ok == true {
                        Button(String(localized: "Done")) { dismiss() }
                            .keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier("agent.policyTransfer.done")
                    } else {
                        Button(actionTitle) { apply() }
                            .keyboardShortcut(.defaultAction)
                            .disabled(busy || selected.isEmpty || preview.selectableCount == 0)
                            .accessibilityIdentifier("agent.policyTransfer.apply")
                    }
                    Button(String(localized: "Cancel")) { dismiss() }
                        .disabled(busy)
                }
            }
        )
        .accessibilityIdentifier("agent.policyTransfer.sheet")
    }

    private var summary: some View {
        HStack(spacing: 8) {
            chip(String(localized: "New"), preview.newCount, .green)
            chip(String(localized: "Conflicts"), preview.conflictCount, .orange)
            chip(String(localized: "Unknown tools"), preview.unknownToolCount, .red)
            chip(String(localized: "Invalid hosts"), preview.invalidHostCount, .red)
            if preview.restoreCount > 0 || preview.restoreConflictCount > 0 {
                chip(String(localized: "Restore"), preview.restoreCount, .blue)
                chip(String(localized: "Restore conflicts"), preview.restoreConflictCount, .orange)
            }
            Spacer()
        }
        .accessibilityIdentifier("agent.policyTransfer.counts")
    }

    private func chip(_ title: String, _ count: Int, _ color: Color) -> some View {
        Text("\(title): \(count)")
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.10)))
    }

    private func row(_ entry: ApprovalPolicyTransferCore.PlanEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Toggle("", isOn: Binding(
                get: { selected.contains(entry.entryID) },
                set: { on in
                    if on, entry.selectable { selected.insert(entry.entryID) }
                    else { selected.remove(entry.entryID) }
                }))
            .labelsHidden()
            .controlSize(.small)
            .disabled(!entry.selectable || busy || outcome != nil)
            .accessibilityLabel(Text("\(entry.toolName) \(entry.host)"))
            .accessibilityIdentifier("agent.policyTransfer.row.\(entry.entryID)")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.toolName.isEmpty ? String(localized: "Unknown tool") : entry.toolName)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    Text(entry.host.isEmpty ? String(localized: "No host") : entry.host)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(classificationLabel(entry))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(classificationColor(entry))
                }
                Text(decisionLine(entry))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                if let risk = riskLine(entry) {
                    HStack(alignment: .top, spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(entry.relaxesAllow ? Color.red : Color.orange)
                        Text(risk)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(entry.relaxesAllow ? Color.red : Color.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("agent.policyTransfer.risk.\(entry.entryID)")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
    }

    private func classificationLabel(_ entry: ApprovalPolicyTransferCore.PlanEntry) -> String {
        switch entry.classification {
        case .new: return String(localized: "New")
        case .conflict: return String(localized: "Conflict")
        case .unchanged: return String(localized: "Unchanged")
        case .unknownTool: return String(localized: "Unknown tool")
        case .invalidHost: return String(localized: "Invalid host")
        case .invalidDecision: return String(localized: "Invalid decision")
        case .duplicateRule: return String(localized: "Duplicate in file")
        case .restore: return String(localized: "Restore")
        case .restoreConflict: return String(localized: "Restore conflict")
        }
    }

    private func classificationColor(_ entry: ApprovalPolicyTransferCore.PlanEntry) -> Color {
        switch entry.classification {
        case .new: return entry.resultDecision == .allow ? .orange : .green
        case .conflict: return .orange
        case .unchanged: return .secondary
        case .unknownTool, .invalidHost, .invalidDecision, .duplicateRule: return .red
        case .restore: return .blue
        case .restoreConflict: return .orange
        }
    }

    private func decisionLabel(_ decision: ApprovalPolicyTransferCore.RuleDecision) -> String {
        decision == .allow ? String(localized: "Allow") : String(localized: "Deny")
    }

    private func decisionLine(_ entry: ApprovalPolicyTransferCore.PlanEntry) -> String {
        let current = entry.currentDecision.map(decisionLabel) ?? String(localized: "Ask (no rule)")
        let target = entry.resultDecision.map(decisionLabel) ?? String(localized: "Ask (no rule)")
        if preview.kind == .restore {
            return String(format: String(localized: "Current: %@ → Restore to: %@"), current, target)
        }
        let incoming = entry.incomingDecision.map(decisionLabel) ?? String(localized: "Invalid")
        return String(format: String(localized: "Existing: %@ · File: %@ · Final: %@"), current, incoming, target)
    }

    private func riskLine(_ entry: ApprovalPolicyTransferCore.PlanEntry) -> String? {
        switch entry.classification {
        case .new:
            if entry.resultDecision == .allow {
                return String(localized: "Selecting this adds a site allow rule — the agent will skip approval on this host.")
            }
            return nil
        case .conflict:
            if entry.relaxesAllow {
                return String(localized: "Conflict: this would relax your local deny rule to allow on this host.")
            }
            return String(localized: "Conflict: this would override your local allow rule to deny on this host.")
        case .unknownTool:
            return String(localized: "Unknown tool — this entry is blocked and cannot be imported.")
        case .invalidHost:
            return String(localized: "Invalid host — hosts must be bare domains or IPs without scheme, port or path.")
        case .invalidDecision, .duplicateRule:
            return String(localized: "Invalid entry — skipped.")
        case .unchanged:
            return nil
        case .restore:
            return entry.relaxesAllow
                ? String(localized: "Restoring this adds an allow rule on this host.")
                : nil
        case .restoreConflict:
            return entry.relaxesAllow
                ? String(localized: "Changed since migration; restoring would relax this host to allow.")
                : String(localized: "Changed since migration; choose explicitly if you want to restore your earlier rule.")
        }
    }

    private var actionTitle: String {
        if selected.isEmpty { return String(localized: "No rules selected") }
        return String(format: String(localized: "Apply %lld rules"), selected.count)
    }

    private func apply() {
        guard !busy else { return }
        busy = true
        errorText = nil
        let ids = selected
        let allows = selectedAllowIDs
        Task { @MainActor in
            let result = await onApply(ids, allows)
            busy = false
            if result.ok {
                outcome = result
            } else {
                errorText = localizedError(result)
            }
        }
    }

    private func localizedError(_ result: ApprovalPolicyTransferCore.ApplyOutcome) -> String {
        switch result.code {
        case "stale-plan":
            return String(localized: "The policy changed since preview. Open the file or backup again.")
        case "plan-already-applied":
            return String(localized: "This migration plan was already applied.")
        case "allow-not-confirmed":
            return String(localized: "Select each allow rule individually before applying.")
        case "invalid-selection", "no-selection":
            return String(localized: "The selection contains entries that cannot be applied. Review the list and try again.")
        case "backup-write-failed":
            return String(localized: "Could not write the local backup; no rules were changed.")
        case "backup-delete-failed":
            return String(localized: "Could not delete the backup file; the restore was reverted.")
        default:
            return result.error ?? String(localized: "Could not apply rules.")
        }
    }
}
