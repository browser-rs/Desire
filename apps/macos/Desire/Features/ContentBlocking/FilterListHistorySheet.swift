import SwiftUI

/// 过滤订阅历史与回滚 Sheet（v0.9.42 B-13）。
struct FilterListHistorySheet: View {
    let listID: String
    let listName: String
    @ObservedObject private var store = FilterListStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var rows: [FilterListHistoryService.StoredVersion] = []
    @State private var selectedID: String?
    @State private var restoreTarget: FilterListHistoryService.StoredVersion?
    @State private var confirmingClear = false
    @State private var busy = false
    @State private var message: String?
    @State private var errorText: String?

    private var list: FilterListStore.ListState? {
        store.lists.first { $0.id == listID }
    }

    private var selected: FilterListHistoryService.StoredVersion? {
        guard let selectedID else { return rows.first }
        return rows.first { $0.id == selectedID } ?? rows.first
    }

    private var diff: FilterListHistoryCore.DiffSummary? {
        guard let selected, selected.valid, let data = selected.data,
              let versionText = String(data: data, encoding: .utf8) else { return nil }
        let currentText = store.rawText(for: listID) ?? ""
        return FilterListHistoryCore.diff(current: currentText, version: versionText)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(localized: "Filter List History"),
            subtitle: listName,
            width: 680,
            height: 600,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("filter.history.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let list {
                        DesireSectionCard(padding: 10) {
                            HStack(spacing: 10) {
                                Text(String(format: String(localized: "Current: %lld rules"),
                                            Int64(list.ruleCount ?? 0)))
                                    .font(.system(size: 11, weight: .semibold))
                                if let updated = list.lastUpdated {
                                    Text(String(format: String(localized: "updated %@"),
                                                updated.formatted(.dateTime.month().day().hour().minute())))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(String(format: String(localized: "%lld saved version(s)"),
                                            Int64(rows.filter(\.valid).count)))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("filter.history.current")
                    }
                    if rows.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "clock",
                            title: String(localized: "No saved versions yet. The next list update keeps the previous rules here."))
                            .accessibilityIdentifier("filter.history.empty")
                    } else {
                        DesireSectionCard(padding: 4) {
                            VStack(spacing: 0) {
                                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                                    rowView(row)
                                        .padding(.horizontal, 8)
                                    if index < rows.count - 1 {
                                        Divider().opacity(0.4)
                                    }
                                }
                            }
                        }
                        .accessibilityIdentifier("filter.history.list")
                    }
                    if let selected {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 5) {
                                if selected.valid, let meta = selected.meta {
                                    Text(String(format: String(localized: "Selected: %@ · %@ · %lld bytes"),
                                                meta.capturedAt.formatted(.dateTime.month().day().hour().minute()),
                                                meta.reason, Int64(meta.bytes)))
                                        .font(.system(size: 11, weight: .medium))
                                    if let diff {
                                        Text(String(format: String(localized: "+%lld / −%lld rule lines · %lld unchanged"),
                                                    Int64(diff.addedRules), Int64(diff.removedRules),
                                                    Int64(diff.unchangedRules)))
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .accessibilityIdentifier("filter.history.diff.summary")
                                        if !diff.sampleAdded.isEmpty || !diff.sampleRemoved.isEmpty {
                                            VStack(alignment: .leading, spacing: 2) {
                                                ForEach(Array(diff.sampleAdded.prefix(12).enumerated()), id: \.offset) { _, line in
                                                    Text("+ \(line)")
                                                        .font(.system(size: 10, design: .monospaced))
                                                        .foregroundStyle(.green)
                                                        .lineLimit(1)
                                                }
                                                ForEach(Array(diff.sampleRemoved.prefix(12).enumerated()), id: \.offset) { _, line in
                                                    Text("− \(line)")
                                                        .font(.system(size: 10, design: .monospaced))
                                                        .foregroundStyle(.red)
                                                        .lineLimit(1)
                                                }
                                                if diff.truncated {
                                                    Text(String(localized: "Sample truncated; only the first rule lines are shown."))
                                                        .font(.caption).foregroundStyle(.tertiary)
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .accessibilityIdentifier("filter.history.diff.samples")
                                        }
                                    }
                                } else {
                                    Text(String(localized: "This saved version is invalid or corrupted and cannot be restored."))
                                        .font(.caption).foregroundStyle(.red)
                                        .accessibilityIdentifier("filter.history.invalid")
                                }
                            }
                        }
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("filter.history.error")
                    }
                    if let message {
                        DesireSheetNotice(kind: .info, message: message)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("filter.history.result")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Restore This Version…")) {
                        restoreTarget = selected
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy || selected?.valid != true)
                    .accessibilityIdentifier("filter.history.restore")
                    Button(String(localized: "Clear History…")) {
                        confirmingClear = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy || rows.isEmpty)
                    .accessibilityIdentifier("filter.history.clear")
                    if busy { ProgressView().controlSize(.small) }
                    Spacer()
                }
            }
        )
        .accessibilityIdentifier("filter.history.sheet")
        .onAppear { reload() }
        .onChange(of: listID) { _, _ in reload() }
        .confirmationDialog(
            String(localized: "Restore this filter list version?"),
            isPresented: Binding(get: { restoreTarget != nil }, set: { if !$0 { restoreTarget = nil } })
        ) {
            Button(String(localized: "Restore Version"), role: .destructive) {
                guard let target = restoreTarget else { return }
                restore(target)
            }
            Button(String(localized: "Cancel"), role: .cancel) { restoreTarget = nil }
        } message: {
            Text(String(localized: "The current rules are saved as a before-rollback history entry first. If compilation fails, the current list stays active."))
        }
        .confirmationDialog(
            String(localized: "Clear saved filter list history?"),
            isPresented: $confirmingClear
        ) {
            Button(String(localized: "Clear History"), role: .destructive) {
                clearHistory()
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This removes only saved history versions for this list. The active filter list and rules stay untouched."))
        }
    }

    @ViewBuilder
    private func rowView(_ row: FilterListHistoryService.StoredVersion) -> some View {
        HStack(spacing: 8) {
            Image(systemName: row.valid ? "clock" : "exclamationmark.triangle")
                .font(.system(size: 10))
                .foregroundStyle(row.valid ? Color.secondary : Color.orange)
            VStack(alignment: .leading, spacing: 1) {
                if let meta = row.meta {
                    Text(meta.capturedAt.formatted(.dateTime.month().day().hour().minute()))
                        .font(.system(size: 11, weight: .medium))
                    Text(String(format: String(localized: "%@ · %lld rules · %@"),
                                meta.reason, Int64(meta.ruleCount ?? meta.ruleLineCount),
                                ByteCountFormatter.string(fromByteCount: Int64(meta.bytes), countStyle: .file)))
                        .font(.system(size: 9.5)).foregroundStyle(.secondary)
                } else {
                    Text(row.id).font(.system(size: 10.5, design: .monospaced))
                    Text(String(localized: "Invalid history entry")).font(.system(size: 9.5)).foregroundStyle(.orange)
                }
            }
            Spacer()
            if !row.valid {
                Text(String(localized: "INVALID"))
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.orange)
            }
            if selectedID == row.id {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture {
            if row.valid { selectedID = row.id }
        }
        .accessibilityIdentifier("filter.history.row.\(row.id)")
    }

    private func reload() {
        rows = FilterListHistoryService.versions(for: listID)
        if selectedID == nil || !rows.contains(where: { $0.id == selectedID && $0.valid }) {
            selectedID = rows.first(where: \.valid)?.id
        }
    }

    private func restore(_ row: FilterListHistoryService.StoredVersion) {
        guard row.valid else { return }
        busy = true
        errorText = nil
        message = nil
        Task { @MainActor in
            defer { busy = false; restoreTarget = nil }
            switch await store.restoreHistory(id: listID, entryID: row.id, confirm: true) {
            case .failure(let error):
                errorText = "Error: \(error.rawValue)"
            case .success(let receipt):
                message = String(format: String(localized: "Restored version with %lld rules."),
                                 Int64(receipt.ruleCount))
            }
            reload()
        }
    }

    private func clearHistory() {
        busy = true
        errorText = nil
        message = nil
        let removed = rows.count
        if FilterListHistoryService.clear(listID: listID) {
            message = String(format: String(localized: "Removed %lld saved version(s)."),
                             Int64(removed))
        } else {
            errorText = "Error: write-failed"
        }
        reload()
        busy = false
    }
}

/// 离屏快照夹具（`filterlisthistory`）。
struct FilterListHistoryFixtureView: View {
    private var rows: [FilterListHistoryService.StoredVersion] {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let meta1 = FilterListHistoryCore.VersionMeta(
            id: "backup-20261219-100000-a1b2c3d4", capturedAt: now,
            reason: "update", sourceHost: "example.com", bytes: 2_100_000,
            lineCount: 52_100, ruleLineCount: 52_000, sha256: "abc", ruleCount: 52_000)
        let meta2 = FilterListHistoryCore.VersionMeta(
            id: "backup-20261212-090000-deadbeef", capturedAt: now.addingTimeInterval(-7 * 86400),
            reason: "update", sourceHost: "example.com", bytes: 1_980_000,
            lineCount: 50_900, ruleLineCount: 50_800, sha256: "def", ruleCount: 50_800)
        return [
            .init(id: meta1.id, meta: meta1, data: Data(), valid: true, errorCode: nil),
            .init(id: meta2.id, meta: meta2, data: Data(), valid: false, errorCode: "invalid-history"),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Filter List History")).font(.headline)
                    Text("EasyList China").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered).controlSize(.small)
            }
            HStack(spacing: 10) {
                Text(String(format: String(localized: "Current: %lld rules"), Int64(52_140)))
                    .font(.system(size: 11, weight: .semibold))
                Text(String(format: String(localized: "updated %@"),
                            Date(timeIntervalSince1970: 1_800_000_000)
                                .formatted(.dateTime.month().day().hour().minute())))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: String(localized: "%lld saved version(s)"), Int64(2)))
                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 8) {
                        Image(systemName: row.valid ? "clock" : "exclamationmark.triangle")
                            .foregroundStyle(row.valid ? Color.secondary : Color.orange)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.meta?.capturedAt.formatted(.dateTime.month().day().hour().minute()) ?? row.id)
                                .font(.system(size: 11, weight: .medium))
                            if let meta = row.meta {
                                Text(String(format: String(localized: "%@ · %lld rules · %@"),
                                            meta.reason, Int64(meta.ruleCount ?? meta.ruleLineCount),
                                            ByteCountFormatter.string(fromByteCount: Int64(meta.bytes), countStyle: .file)))
                                    .font(.system(size: 9.5)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if !row.valid {
                            Text(String(localized: "INVALID"))
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.orange)
                        }
                    }
                    .padding(.vertical, 6)
                    Divider()
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(String(format: String(localized: "Selected: %@ · %@ · %lld bytes"),
                            Date(timeIntervalSince1970: 1_800_000_000)
                                .formatted(.dateTime.month().day().hour().minute()),
                            "update", Int64(2_100_000)))
                    .font(.system(size: 11, weight: .medium))
                Text(String(format: String(localized: "+%lld / −%lld rule lines · %lld unchanged"),
                            Int64(412), Int64(268), Int64(51_720)))
                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                Text("+ /ads/banner/*").font(.system(size: 10, design: .monospaced)).foregroundStyle(.green)
                Text("− ##.sponsored-box").font(.system(size: 10, design: .monospaced)).foregroundStyle(.red)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            HStack(spacing: 8) {
                Button(String(localized: "Restore This Version…")) {}
                    .buttonStyle(.bordered).controlSize(.small)
                Button(String(localized: "Clear History…")) {}
                    .buttonStyle(.bordered).controlSize(.small)
                Spacer()
            }
            Text(String(format: String(localized: "Restored version with %lld rules."), Int64(50_800)))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 640, height: 520)
        .accessibilityIdentifier("filter.history.sheet")
    }
}
