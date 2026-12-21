import AppKit
import SwiftUI

/// DPP 适配包版本历史/回滚 Sheet（v0.9.39 F-10）。
struct DPPAdapterHistorySheet: View {
    let adapterName: String
    private let injectedEntries: [[String: Any]]?
    private let injectedInvalidCount: Int?
    @ObservedObject private var adapters = DPPAdapterStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [[String: Any]] = []
    @State private var invalidCount = 0
    @State private var message: String?
    @State private var pendingRestoreID: String?
    @State private var showRestoreConfirm = false
    @State private var compareID: String?

    init(adapterName: String, entries: [[String: Any]]? = nil, invalidCount: Int? = nil) {
        self.adapterName = adapterName
        self.injectedEntries = entries
        self.injectedInvalidCount = invalidCount
    }

    private var displayEntries: [[String: Any]] { injectedEntries ?? entries }
    private var displayInvalid: Int { injectedInvalidCount ?? invalidCount }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(localized: "Adapter Version History"),
            subtitle: adapterName,
            width: 680,
            height: 520,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    let current = adapters.adapters.first { $0.name == adapterName }
                    DesireSectionCard(padding: 10) {
                        HStack(spacing: 8) {
                            Text(current == nil
                                 ? String(localized: "Adapter is not currently installed")
                                 : String(format: String(localized: "Current: %@"), current?.version.map { "v\($0)" } ?? String(localized: "unversioned")))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Text((current.map { adapters.isEnabled($0) } ?? false)
                                 ? String(localized: "enabled")
                                 : String(localized: "disabled"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if displayInvalid > 0 {
                                Text(String(format: String(localized: "%lld invalid backup(s)"), displayInvalid))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.orange)
                            }
                            Text(String(format: String(localized: "%lld backup(s)"), displayEntries.count))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    if displayEntries.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "clock.arrow.circlepath",
                            title: String(localized: "No saved adapter versions yet. Replacing an adapter stores a snapshot first."))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(displayEntries.enumerated()), id: \.offset) { _, row in
                                rowView(row)
                            }
                        }
                        .accessibilityIdentifier("dpp.adapter.history.list")
                    }
                    if let message {
                        DesireSheetNotice(kind: .info, message: message)
                            .accessibilityIdentifier("dpp.adapter.history.message")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Text(String(localized: "Restoring keeps the current version as a snapshot and leaves the adapter disabled until you enable it."))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if injectedEntries == nil {
                        Button(String(localized: "Refresh")) { refresh() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            }
        )
        .accessibilityIdentifier("dpp.adapter.history.sheet")
        .task { if injectedEntries == nil { refresh() } }
        .sheet(isPresented: Binding(
            get: { compareID != nil },
            set: { if !$0 { compareID = nil } }
        )) {
            if let id = compareID {
                DPPAdapterHistoryDiffSheet(adapterName: adapterName, targetID: id)
            }
        }
        .alert(String(localized: "Restore this adapter version?"), isPresented: $showRestoreConfirm) {
            Button(String(localized: "Restore"), role: .destructive) {
                if let id = pendingRestoreID {
                    restore(id)
                    pendingRestoreID = nil
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingRestoreID = nil }
        } message: {
            Text(String(localized: "The current adapter is saved as a pre-restore snapshot; the selected version becomes the installed file and is disabled by default."))
        }
    }

    @ViewBuilder
    private func rowView(_ row: [String: Any]) -> some View {
        let id = (row["id"] as? String) ?? ""
        let valid = (row["valid"] as? Bool) ?? false
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: valid ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(valid ? Color.green : Color.orange)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(Self.dateText(row["savedAt"]))
                        .font(.system(size: 10.5, design: .monospaced))
                    Text((row["version"] as? Int).map { "v\($0)" } ?? String(localized: "unversioned"))
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(Self.reasonLabel((row["reason"] as? String) ?? "unknown"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                Text(String(format: String(localized: "%@ · %lld bytes · %@"),
                            String(((row["packageHash"] as? String) ?? "").prefix(12)),
                            (row["bytes"] as? Int) ?? 0,
                            (row["id"] as? String) ?? ""))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !valid {
                    Text(String(localized: "Invalid backup") + ((row["invalidReason"] as? String).map { " · \($0)" } ?? ""))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                }
            }
            if valid {
                HStack(spacing: 4) {
                    Button(String(localized: "Compare")) {
                        compareID = id
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(injectedEntries != nil)
                    .accessibilityIdentifier("dpp.adapter.history.compare.\(id)")
                    Button(String(localized: "Restore…")) {
                        pendingRestoreID = id
                        showRestoreConfirm = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(injectedEntries != nil)
                    .accessibilityIdentifier("dpp.adapter.history.restore.\(id)")
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
        .accessibilityIdentifier("dpp.adapter.history.row.\(id)")
    }

    private func refresh() {
        let payload = DPPAdapterHistoryStore.history(adapterName: adapterName)
        entries = payload["entries"] as? [[String: Any]] ?? []
        invalidCount = payload["invalidCount"] as? Int ?? 0
    }

    private func restore(_ id: String) {
        let result = DPPAdapterHistoryStore.restore(
            adapterName: adapterName, entryID: id, confirm: true)
        if result["ok"] as? Bool == true {
            message = String(localized: "Restored the selected version. The adapter is disabled; enable it to apply.")
        } else {
            message = String(localized: "Restore failed: \((result["code"] as? String) ?? "failed")")
        }
        refresh()
    }

    private static func reasonLabel(_ raw: String) -> String {
        switch raw {
        case "update": return String(localized: "before update")
        case "draft-replace": return String(localized: "before draft replace")
        case "pre-restore": return String(localized: "before restore")
        default: return raw
        }
    }

    private static func dateText(_ raw: Any?) -> String {
        let seconds: Double?
        if let value = raw as? Double { seconds = value }
        else if let value = raw as? NSNumber { seconds = value.doubleValue }
        else { seconds = nil }
        guard let seconds else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: seconds))
    }
}

/// 离屏快照夹具（`dppadapterhistory`）：固定 3 条（update/draft-replace/无效）在 init 备好。
struct DPPAdapterHistoryFixtureView: View {
    private let entries: [[String: Any]]

    init() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        entries = [
            ["id": "backup-20261218-154000-1234abcd",
             "savedAt": base.timeIntervalSince1970, "reason": "update", "version": 2,
             "bytes": 18432, "packageHash": "9f3a1c2d" + String(repeating: "a", count: 56),
             "valid": true],
            ["id": "backup-20261218-140500-5678abcd",
             "savedAt": base.addingTimeInterval(-3600).timeIntervalSince1970,
             "reason": "draft-replace", "version": 1, "bytes": 17200,
             "packageHash": "7c2b9e10" + String(repeating: "b", count: 56),
             "valid": true],
            ["id": "backup-20261218-121000-9abcdef0",
             "savedAt": base.addingTimeInterval(-7200).timeIntervalSince1970,
             "reason": "update", "bytes": 0, "packageHash": "",
             "valid": false, "invalidReason": "hash-mismatch"],
        ]
    }

    var body: some View {
        DPPAdapterHistorySheet(adapterName: "Discourse", entries: entries, invalidCount: 1)
    }
}
