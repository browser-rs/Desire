import SwiftUI

/// 导入过滤订阅清单预览（v0.9.30 ①-1）：逐条展示新增/已有/文件内重复/无效，
/// 新增默认选中；已存在、重复与无效不可选；默认仅导入保持关闭，可选按清单
/// 启用新增项中源 enabled=true 的列表。应用失败保留选择与错误说明。
struct FilterManifestImportSheet: View {
    let preview: FilterListManifestCore.ManifestPreview
    let onApply: (Set<String>, Bool) async -> FilterListManifestCore.ManifestApplyOutcome
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String>
    @State private var enableImported = false
    @State private var busy = false
    @State private var errorText: String?
    @State private var outcome: FilterListManifestCore.ManifestApplyOutcome?

    init(preview: FilterListManifestCore.ManifestPreview,
         onApply: @escaping (Set<String>, Bool) async -> FilterListManifestCore.ManifestApplyOutcome) {
        self.preview = preview
        self.onApply = onApply
        _selected = State(initialValue: Set(preview.selectableIDs))
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.arrow.down",
            title: String(localized: "Import subscription manifest"),
            width: 680,
            height: 560,
            actions: {
                if busy { ProgressView().controlSize(.small) }
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    countSummary
                    if preview.omittedLocalCount > 0 {
                        DesireSheetNotice(
                            kind: .warning,
                            message: String(format: String(localized: "%lld local list(s) on the source device are not in this manifest — import their rule files separately."),
                                            preview.omittedLocalCount))
                            .accessibilityIdentifier("filter.manifest.import.omittedLocal")
                    }
                    if preview.entries.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "square.and.arrow.down",
                            title: String(localized: "This manifest has no subscriptions."))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(preview.entries, id: \.entryID) { entry in
                                row(entry)
                            }
                        }
                    }
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 5) {
                            Toggle(String(localized: "Enable newly imported subscriptions that are marked enabled in the manifest"),
                                   isOn: $enableImported)
                                .toggleStyle(.checkbox)
                                .controlSize(.small)
                                .disabled(busy || outcome != nil)
                                .accessibilityIdentifier("filter.manifest.import.enableImported")
                            Text(String(localized: "Imported entries stay disabled by default; existing subscriptions are never changed. Network fetching starts only for newly enabled entries after import."))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let outcome, outcome.ok {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(format: String(localized: "Imported %lld subscriptions."), outcome.applied))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.green)
                                if outcome.enabled > 0 {
                                    Text(String(format: String(localized: "Enabled %lld new subscriptions."), outcome.enabled))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("filter.manifest.import.result")
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                            .accessibilityIdentifier("filter.manifest.import.error")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Text(String(format: String(localized: "Selected: %lld"), selected.count))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(busy)
                    if outcome?.ok == true {
                        Button(String(localized: "Done")) { dismiss() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier("filter.manifest.import.done")
                    } else {
                        Button(actionTitle) { apply() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .keyboardShortcut(.defaultAction)
                            .disabled(busy || selected.isEmpty || preview.newCount == 0)
                            .accessibilityIdentifier("filter.manifest.import.apply")
                    }
                }
            }
        )
        .accessibilityIdentifier("filter.manifest.import.sheet")
    }

    private var countSummary: some View {
        HStack(spacing: 10) {
            summaryChip(FilterListManifestCore.ManifestPreview.newLabel,
                        count: preview.newCount, color: .green)
            summaryChip(FilterListManifestCore.ManifestPreview.duplicateExistingLabel,
                        count: preview.duplicateExistingCount, color: .secondary)
            summaryChip(FilterListManifestCore.ManifestPreview.duplicateInFileLabel,
                        count: preview.duplicateInFileCount, color: .orange)
            summaryChip(FilterListManifestCore.ManifestPreview.invalidLabel,
                        count: preview.invalidCount, color: .red)
            Spacer()
        }
        .accessibilityIdentifier("filter.manifest.import.counts")
    }

    private func summaryChip(_ title: String, count: Int, color: Color) -> some View {
        Text("\(title): \(count)")
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.10)))
    }

    private func row(_ entry: FilterListManifestCore.PlanEntry) -> some View {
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
            .accessibilityLabel(Text(entry.name.isEmpty ? String(localized: "Unnamed") : entry.name))
            .accessibilityIdentifier("filter.manifest.import.row.\(entry.entryID)")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.name.isEmpty ? String(localized: "Unnamed") : entry.name)
                        .font(.system(size: 12, weight: .medium))
                    Text(classificationLabel(entry))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(classificationColor(entry))
                }
                Text(entry.url.isEmpty ? String(localized: "No URL") : entry.url)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detailLine(entry))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.5))
    }

    private func classificationLabel(_ entry: FilterListManifestCore.PlanEntry) -> String {
        switch entry.classification {
        case .new: return String(localized: "New")
        case .duplicateExisting: return String(localized: "Already exists")
        case .duplicateInFile: return String(localized: "Duplicate in file")
        case .invalid:
            switch entry.code {
            case "invalid-name": return String(localized: "Invalid name")
            case "credentials-forbidden": return String(localized: "Credentials not allowed")
            case "url-too-long": return String(localized: "URL too long")
            default: return String(localized: "Invalid URL")
            }
        }
    }

    private func classificationColor(_ entry: FilterListManifestCore.PlanEntry) -> Color {
        switch entry.classification {
        case .new: return .green
        case .duplicateExisting: return .secondary
        case .duplicateInFile: return .orange
        case .invalid: return .red
        }
    }

    private func detailLine(_ entry: FilterListManifestCore.PlanEntry) -> String {
        switch entry.classification {
        case .new:
            return entry.sourceEnabled
                ? String(localized: "Manifest marks this subscription enabled.")
                : String(localized: "Manifest marks this subscription disabled.")
        case .duplicateExisting:
            if let existing = entry.existingName, !existing.isEmpty {
                return String(format: String(localized: "Kept existing subscription: %@"), existing)
            }
            return String(localized: "Kept existing subscription.")
        case .duplicateInFile:
            return String(localized: "Duplicate URL earlier in this file — skipped.")
        case .invalid:
            return String(localized: "This entry cannot be imported.")
        }
    }

    private var actionTitle: String {
        if selected.isEmpty { return String(localized: "No subscriptions selected") }
        return String(format: String(localized: "Import %lld subscriptions"), selected.count)
    }

    private func apply() {
        guard !busy else { return }
        busy = true
        errorText = nil
        let ids = selected
        let enable = enableImported
        Task { @MainActor in
            let result = await onApply(ids, enable)
            busy = false
            if result.ok {
                outcome = result
            } else {
                errorText = localizedError(result)
            }
        }
    }

    private func localizedError(_ result: FilterListManifestCore.ManifestApplyOutcome) -> String {
        switch result.code {
        case "stale-plan":
            return String(localized: "The configuration changed since preview. Import the file again.")
        case "plan-already-applied":
            return String(localized: "This import plan was already applied.")
        case "no-selection":
            return String(localized: "Select at least one new subscription.")
        case "invalid-selection":
            return String(localized: "The selection contains entries that cannot be imported. Review the list and try again.")
        default:
            return result.error ?? String(localized: "Could not import subscriptions.")
        }
    }
}

private extension FilterListManifestCore.ManifestPreview {
    static var newLabel: String { String(localized: "New") }
    static var duplicateExistingLabel: String { String(localized: "Already exists") }
    static var duplicateInFileLabel: String { String(localized: "Duplicates in file") }
    static var invalidLabel: String { String(localized: "Invalid") }
}
