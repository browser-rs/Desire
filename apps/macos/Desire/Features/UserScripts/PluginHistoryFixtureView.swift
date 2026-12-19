import Foundation
import SwiftUI

/// 离屏快照夹具（`pluginhistory`）：固定数据，不读用户插件/历史。
struct PluginHistoryFixtureView: View {
    private struct Row: Identifiable {
        let id: String
        let meta: PluginHistoryCore.EntryMeta?
        let valid: Bool
    }

    private let rows: [Row]
    private let diff: PluginHistoryCore.DiffSummary

    init() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let meta1 = PluginHistoryCore.EntryMeta(
            id: "history-20261219-142000-a1b2c3d4", pluginID: UUID(),
            capturedAt: now, reason: .update, name: "Page Word Count",
            version: "2.1.0", packageHash: "abc", signatureVerified: false,
            resourcesBytes: 131_072, resourceFileCount: 14,
            contentHash: "hash1")
        let meta2 = PluginHistoryCore.EntryMeta(
            id: "history-20261219-100200-b2c3d4e5", pluginID: meta1.pluginID,
            capturedAt: now.addingTimeInterval(-3_600), reason: .edit,
            name: "Page Word Count", version: "2.0.1", packageHash: "def",
            signatureVerified: false, resourcesBytes: 128_000,
            resourceFileCount: 13, contentHash: "hash2")
        let meta3 = PluginHistoryCore.EntryMeta(
            id: "history-20261218-223000-c3d4e5f6", pluginID: meta1.pluginID,
            capturedAt: now.addingTimeInterval(-16_200), reason: .update,
            name: "Page Word Count", version: "2.0.0", packageHash: "ghi",
            signatureVerified: false, resourcesBytes: 124_000,
            resourceFileCount: 12, contentHash: "hash3")
        rows = [
            Row(id: meta1.id, meta: meta1, valid: true),
            Row(id: meta2.id, meta: meta2, valid: true),
            Row(id: meta3.id, meta: nil, valid: false),
        ]
        diff = PluginHistoryCore.DiffSummary(
            changedFields: ["version", "permissions", "hostPermissions", "code", "resources"],
            addedPermissions: ["storage"], removedPermissions: ["tabs"],
            addedHostPermissions: ["*.example.com"],
            removedHostPermissions: ["*.old.example"],
            addedOptionalPermissions: ["notifications"],
            removedOptionalPermissions: [],
            codeChanged: true, popupChanged: false, backgroundChanged: false,
            resourcesChanged: true, resourceFilesAdded: 2,
            resourceFilesRemoved: 1, resourceFilesChanged: 1,
            resourceBytesDelta: 4_096)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Extension History"))
                        .font(.headline)
                    Text(verbatim: "Page Word Count")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            HStack(spacing: 10) {
                Text(String(format: String(localized: "Current: v%@ · %@ · %lld files"),
                            "2.1.0", "128 KB", Int64(14)))
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text(String(format: String(localized: "%lld saved version(s)"),
                            Int64(2)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("plugin.history.current")
            VStack(spacing: 0) {
                ForEach(rows) { row in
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
                    }
                    .padding(.vertical, 6)
                    .accessibilityIdentifier("plugin.history.row.\(row.id)")
                    Divider()
                }
            }
            .accessibilityIdentifier("plugin.history.list")
            VStack(alignment: .leading, spacing: 5) {
                Text(String(format: String(localized: "Selected: %@ · %@ · %lld bytes"),
                            Date(timeIntervalSince1970: 1_800_000_000)
                                .formatted(.dateTime.month().day().hour().minute()),
                            "update", Int64(131_072)))
                    .font(.system(size: 11, weight: .medium))
                Text(String(localized: "Diff vs Current"))
                    .font(.system(size: 11, weight: .semibold))
                HStack(spacing: 4) {
                    Text(String(localized: "Version"))
                        .font(.system(size: 10.5))
                    Text(verbatim: "2.1.0 → 2.1.0")
                        .font(.system(size: 10.5, design: .monospaced))
                }
                HStack(alignment: .top, spacing: 4) {
                    Text(String(localized: "Changed"))
                        .font(.system(size: 10.5, weight: .medium))
                    Text(diff.changedFields.joined(separator: ", "))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 6) {
                    Text(String(localized: "Permissions"))
                        .font(.system(size: 10.5, weight: .medium))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: "+ " + diff.addedPermissions.joined(separator: ", "))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.green)
                        Text(verbatim: "− " + diff.removedPermissions.joined(separator: ", "))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.red)
                    }
                }
                HStack(alignment: .top, spacing: 6) {
                    Text(String(localized: "Hosts"))
                        .font(.system(size: 10.5, weight: .medium))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: "+ " + diff.addedHostPermissions.joined(separator: ", "))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.green)
                        Text(verbatim: "− " + diff.removedHostPermissions.joined(separator: ", "))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.red)
                    }
                }
                HStack(spacing: 10) {
                    HStack(spacing: 3) {
                        Text(String(localized: "Code"))
                            .font(.system(size: 10.5, weight: .medium))
                        Text(String(localized: "Changed"))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.orange)
                    }
                }
                HStack(spacing: 6) {
                    Text(String(localized: "Resources"))
                        .font(.system(size: 10.5, weight: .medium))
                    Text(verbatim: "+\(diff.resourceFilesAdded) / −\(diff.resourceFilesRemoved) / ~\(diff.resourceFilesChanged)")
                        .font(.system(size: 10, design: .monospaced))
                    Text(verbatim: "Δ \(diff.resourceBytesDelta) B")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            .accessibilityIdentifier("plugin.history.diff")
            HStack(spacing: 8) {
                Button(String(localized: "Restore This Version…")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("plugin.history.restore")
                Button(String(localized: "Clear History…")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("plugin.history.clear")
                Spacer()
            }
            Text(String(format: String(localized: "Restored version v%@."), "2.0.0"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("plugin.history.result")
        }
        .padding(18)
        .frame(width: 680, height: 560)
        .accessibilityIdentifier("plugin.history.sheet")
    }
}
