import Foundation
import SwiftUI

/// 扩展更新历史与确认回滚 Sheet（v0.9.43 B-14）。
struct PluginHistorySheet: View {
    let pluginID: UUID
    let fallbackName: String
    @ObservedObject var store: PluginStore
    @Environment(\.appAccent) private var appAccent: Color
    @Environment(\.dismiss) private var dismiss

    @State private var rows: [PluginHistoryService.Entry] = []
    @State private var selectedID: String?
    @State private var diffSummary: PluginHistoryCore.DiffSummary?
    @State private var diffError: String?
    @State private var errorText: String?
    @State private var message: String?
    @State private var restoreTarget: PluginHistoryService.Entry?
    @State private var confirmingClear = false
    @State private var currentFiles = 0
    @State private var currentBytes = 0

    init(plugin: Plugin, store: PluginStore) {
        pluginID = plugin.id
        fallbackName = plugin.name
        _store = ObservedObject(wrappedValue: store)
    }

    private var currentPlugin: Plugin? {
        store.plugins.first { $0.id == pluginID }
    }

    private var pluginName: String {
        currentPlugin?.name ?? fallbackName
    }

    private var selected: PluginHistoryService.Entry? {
        if let selectedID, let match = rows.first(where: { $0.id == selectedID }) {
            return match
        }
        return rows.first(where: { $0.valid }) ?? rows.first
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(localized: "Extension History"),
            subtitle: pluginName,
            width: 720,
            height: 620,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("plugin.history.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    if let current = currentPlugin {
                        currentSummary(current)
                    }
                    if rows.isEmpty {
                        emptyState
                    } else {
                        historyList
                    }
                    if let selected {
                        detailView(selected)
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                            .accessibilityIdentifier("plugin.history.error")
                    }
                    if let message {
                        DesireSheetNotice(kind: .info, message: message)
                            .accessibilityIdentifier("plugin.history.result")
                    }
                }
            },
            footer: { actionRow })
        .accessibilityIdentifier("plugin.history.sheet")
        .onAppear { reload() }
        .onChange(of: pluginID) { _, _ in reload() }
        .confirmationDialog(
            String(localized: "Restore extension version?"),
            isPresented: Binding(
                get: { restoreTarget != nil },
                set: { if !$0 { restoreTarget = nil } })
        ) {
            Button(String(localized: "Restore Version"), role: .destructive) {
                guard let target = restoreTarget else { return }
                restore(target)
            }
            Button(String(localized: "Cancel"), role: .cancel) {
                restoreTarget = nil
            }
        } message: {
            Text(String(localized: "The current extension state is saved as a before-restore snapshot first. Restoring keeps the extension ID and its current enabled state."))
        }
        .confirmationDialog(
            String(localized: "Clear extension history?"),
            isPresented: $confirmingClear
        ) {
            Button(String(localized: "Clear History"), role: .destructive) {
                clearHistory()
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This removes only saved history snapshots for this extension. The extension and its resources stay untouched."))
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Extension History"))
                    .font(.headline)
                Text(pluginName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(String(localized: "Close")) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("plugin.history.close")
        }
    }

    private func currentSummary(_ current: Plugin) -> some View {
        HStack(spacing: 10) {
            Text(String(format: String(localized: "Current: v%@ · %@ · %lld files"),
                        current.version,
                        ByteCountFormatter.string(fromByteCount: Int64(currentBytes),
                                                 countStyle: .file),
                        Int64(currentFiles)))
                .font(.system(size: 11, weight: .semibold))
            Spacer()
            Text(String(format: String(localized: "%lld saved version(s)"),
                        Int64(rows.filter(\.valid).count)))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("plugin.history.current")
    }

    private var emptyState: some View {
        DesireSheetEmptyState(
            symbol: "clock",
            title: String(localized: "No saved versions yet"),
            message: String(localized: "Versions are saved automatically before edits and updates."))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .accessibilityIdentifier("plugin.history.empty")
    }

    private var historyList: some View {
        VStack(spacing: 6) {
            ForEach(rows) { row in
                rowView(row)
            }
        }
        .accessibilityIdentifier("plugin.history.list")
    }

    private func rowView(_ row: PluginHistoryService.Entry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: row.valid ? "clock" : "exclamationmark.triangle")
                .font(.system(size: 10))
                .foregroundStyle(row.valid ? Color.secondary : Color.orange)
            VStack(alignment: .leading, spacing: 1) {
                if let meta = row.meta {
                    Text(meta.capturedAt.formatted(.dateTime.month().day().hour().minute()))
                        .font(.system(size: 11, weight: .medium))
                    Text(String(format: String(localized: "%@ · %@"),
                                "v\(meta.version) · \(meta.reason.rawValue)",
                                ByteCountFormatter.string(
                                    fromByteCount: Int64(meta.resourcesBytes),
                                    countStyle: .file)))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                } else {
                    Text(row.id)
                        .font(.system(size: 10.5, design: .monospaced))
                    Text(String(localized: "Invalid history entry"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
            if !row.valid {
                Text(String(localized: "Invalid"))
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.orange)
            }
            if selectedID == row.id {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selectedID == row.id
                      ? appAccent.opacity(0.11)
                      : Color(nsColor: .controlBackgroundColor).opacity(0.42))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(selectedID == row.id
                              ? appAccent.opacity(0.25)
                              : Color.primary.opacity(0.055), lineWidth: 0.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onTapGesture {
            selectedID = row.id
            refreshSelection()
        }
        .accessibilityIdentifier("plugin.history.row.\(row.id)")
    }

    private func detailView(_ row: PluginHistoryService.Entry) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if row.valid, let meta = row.meta {
                Text(String(format: String(localized: "Selected: %@ · %@ · %lld bytes"),
                            meta.capturedAt.formatted(.dateTime.month().day().hour().minute()),
                            meta.reason.rawValue, Int64(meta.resourcesBytes)))
                    .font(.system(size: 11, weight: .medium))
                if let diffSummary {
                    diffView(diffSummary, meta: meta)
                } else if let diffError {
                    Text(diffError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } else {
                Text(String(localized: "This saved version is invalid or corrupted and cannot be restored."))
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("plugin.history.invalid")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
        .accessibilityIdentifier("plugin.history.diff")
    }

    @ViewBuilder
    private func diffView(_ diff: PluginHistoryCore.DiffSummary,
                          meta: PluginHistoryCore.EntryMeta) -> some View {
        Text(String(localized: "Diff vs Current"))
            .font(.system(size: 11, weight: .semibold))
        if let current = currentPlugin {
            HStack(spacing: 4) {
                Text(String(localized: "Version"))
                    .font(.system(size: 10.5))
                Text(verbatim: "\(meta.version) → \(current.version)")
                    .font(.system(size: 10.5, design: .monospaced))
            }
        }
        if diff.changedFields.isEmpty {
            Text(String(localized: "No changes"))
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            HStack(alignment: .top, spacing: 4) {
                Text(String(localized: "Changed"))
                    .font(.system(size: 10.5, weight: .medium))
                Text(diff.changedFields.joined(separator: ", "))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        diffRow(label: String(localized: "Permissions"),
                added: diff.addedPermissions, removed: diff.removedPermissions)
        diffRow(label: String(localized: "Optional permissions"),
                added: diff.addedOptionalPermissions,
                removed: diff.removedOptionalPermissions)
        diffRow(label: String(localized: "Hosts"),
                added: diff.addedHostPermissions, removed: diff.removedHostPermissions)
        if diff.codeChanged || diff.popupChanged || diff.backgroundChanged {
            HStack(spacing: 10) {
                if diff.codeChanged {
                    changedFlag(String(localized: "Code"))
                }
                if diff.popupChanged {
                    changedFlag(String(localized: "Popup"))
                }
                if diff.backgroundChanged {
                    changedFlag(String(localized: "Background"))
                }
            }
        }
        HStack(spacing: 6) {
            Text(String(localized: "Resources"))
                .font(.system(size: 10.5, weight: .medium))
            Text(verbatim: "+\(diff.resourceFilesAdded) / −\(diff.resourceFilesRemoved) / ~\(diff.resourceFilesChanged)")
                .font(.system(size: 10, design: .monospaced))
            if diff.resourceBytesDelta != 0 {
                Text(verbatim: "Δ \(diff.resourceBytesDelta) B")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func changedFlag(_ label: String) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
            Text(String(localized: "Changed"))
                .font(.system(size: 9.5))
                .foregroundStyle(.orange)
        }
    }

    @ViewBuilder
    private func diffRow(label: String, added: [String], removed: [String]) -> some View {
        if !added.isEmpty || !removed.isEmpty {
            HStack(alignment: .top, spacing: 6) {
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                VStack(alignment: .leading, spacing: 1) {
                    if !added.isEmpty {
                        Text(verbatim: "+ " + added.joined(separator: ", "))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.green)
                    }
                    if !removed.isEmpty {
                        Text(verbatim: "− " + removed.joined(separator: ", "))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.red)
                    }
                }
            }
        }
    }

    private var actionRow: some View {
        HStack(spacing: 8) {
            Spacer()
            Button(String(localized: "Restore This Version…")) {
                restoreTarget = selected
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(selected?.valid != true || currentPlugin == nil)
            .accessibilityIdentifier("plugin.history.restore")

            Button(String(localized: "Clear History…")) {
                confirmingClear = true
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(rows.isEmpty)
            .accessibilityIdentifier("plugin.history.clear")
        }
    }

    private func reload() {
        rows = PluginHistoryService.shared.entries(for: pluginID)
        if let current = currentPlugin {
            let summary = PluginHistoryService.shared.resourceSummary(for: current)
            currentFiles = summary.resourceFileCount
            currentBytes = summary.resourcesBytes
        } else {
            currentFiles = 0
            currentBytes = 0
        }
        if selectedID == nil || !rows.contains(where: { $0.id == selectedID }) {
            selectedID = rows.first(where: { $0.valid })?.id ?? rows.first?.id
        }
        refreshSelection()
    }

    private func refreshSelection() {
        diffSummary = nil
        diffError = nil
        guard let selected, selected.valid, let current = currentPlugin else { return }
        switch PluginHistoryService.shared.diff(
            pluginID: pluginID, entryID: selected.id, current: current) {
        case .failure(let error):
            diffError = "Error: \(error.rawValue)"
        case .success(let summary):
            diffSummary = summary
        }
    }

    private func restore(_ row: PluginHistoryService.Entry) {
        restoreTarget = nil
        switch PluginHistoryService.shared.restore(
            pluginID: pluginID, entryID: row.id, confirm: true) {
        case .failure(let error):
            errorText = "Error: \(error.rawValue)"
            message = nil
        case .success(let receipt):
            errorText = nil
            message = String(format: String(localized: "Restored version v%@."),
                             receipt.restoredVersion)
        }
        reload()
    }

    private func clearHistory() {
        switch PluginHistoryService.shared.clear(pluginID: pluginID) {
        case .failure(let error):
            errorText = "Error: \(error.rawValue)"
            message = nil
        case .success(let removed):
            errorText = nil
            message = String(format: String(localized: "Removed %lld saved version(s)."),
                             Int64(removed))
        }
        selectedID = nil
        reload()
    }
}
