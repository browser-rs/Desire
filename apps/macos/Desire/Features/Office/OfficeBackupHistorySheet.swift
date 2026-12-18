import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 办公文档多代备份历史/恢复 Sheet（v0.9.39 O-12）。
struct OfficeBackupHistorySheet: View {
    let targetURL: URL?
    private let injected: [String: Any]?
    let onRestored: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var payload: [String: Any]
    @State private var loading: Bool
    @State private var busyID: String?
    @State private var message: String?
    @State private var confirmKind: ConfirmKind?

    private enum ConfirmKind: Identifiable {
        case restore(String)
        case delete(String)
        case clearInvalid

        var id: String {
            switch self {
            case .restore(let id): return "restore-\(id)"
            case .delete(let id): return "delete-\(id)"
            case .clearInvalid: return "clear-invalid"
            }
        }
    }

    init(targetURL: URL?, injected: [String: Any]? = nil,
         onRestored: (() -> Void)? = nil) {
        self.targetURL = targetURL
        self.injected = injected
        self.onRestored = onRestored
        _payload = State(initialValue: injected ?? [:])
        _loading = State(initialValue: injected == nil)
    }

    private var fileName: String {
        if let raw = payload["path"] as? String, !raw.isEmpty {
            return (raw as NSString).lastPathComponent
        }
        return targetURL?.lastPathComponent ?? ""
    }

    private var historyRows: [[String: Any]] {
        (payload["history"] as? [[String: Any]]) ?? []
    }

    private var invalidCount: Int {
        (payload["invalidCount"] as? Int) ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Backup History"))
                        .font(.headline)
                    Text(verbatim: fileName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busyID != nil)
                    .accessibilityIdentifier("office.backupHistory.close")
            }
            backupStateRow
            if loading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(String(localized: "Checking backups…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else if historyRows.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "No saved backup versions yet."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(String(localized: "Saving over this file rotates older .bak backups into history (up to 3)."))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(historyRows.enumerated()), id: \.offset) { _, row in
                            rowView(row)
                        }
                    }
                    .padding(2)
                }
                .accessibilityIdentifier("office.backupHistory.list")
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("office.backupHistory.message")
            }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Restoring keeps the current file as .bak and preserves the selected history version."))
                    Text(String(localized: "Export creates a new file; deleting affects only history entries."))
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if injected == nil {
                    if invalidCount > 0 {
                        Button(String(format: String(localized: "Clear Invalid (%lld)…"),
                                      Int64(invalidCount))) {
                            confirmKind = .clearInvalid
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(loading || busyID != nil)
                        .accessibilityIdentifier("office.backupHistory.clearInvalid")
                    }
                    Button(String(localized: "Refresh")) {
                        Task { await refresh() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(loading || busyID != nil)
                }
            }
        }
        .padding(16)
        .frame(width: 640, height: 480)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("office.backupHistory.sheet")
        .task {
            if injected == nil { await refresh() }
        }
        .alert(item: $confirmKind) { kind in
            switch kind {
            case .restore(let id):
                return Alert(
                    title: Text(String(localized: "Restore this backup?")),
                    message: Text(String(localized: "The current file is saved as .bak first; the selected history version becomes the current file.")),
                    primaryButton: .destructive(Text(String(localized: "Restore"))) {
                        Task { await restore(id) }
                    },
                    secondaryButton: .cancel())
            case .delete(let id):
                return Alert(
                    title: Text(String(localized: "Delete this backup version?")),
                    message: Text(String(localized: "The selected history version is removed from history only. The current document and .bak are untouched.")),
                    primaryButton: .destructive(Text(String(localized: "Delete Backup"))) {
                        Task { await deleteBackup(id) }
                    },
                    secondaryButton: .cancel())
            case .clearInvalid:
                return Alert(
                    title: Text(String(localized: "Clear invalid backups?")),
                    message: Text(String(localized: "Only invalid history entries are removed. Valid history versions, the current document and .bak are untouched.")),
                    primaryButton: .destructive(Text(String(localized: "Clear Invalid"))) {
                        Task { await clearInvalidBackups() }
                    },
                    secondaryButton: .cancel())
            }
        }
    }

    private var backupStateRow: some View {
        HStack(spacing: 8) {
            let supported = (payload["supported"] as? Bool) ?? true
            let available = (payload["backupAvailable"] as? Bool) ?? false
            let valid = (payload["backupValid"] as? Bool) ?? false
            Image(systemName: !supported ? "minus.circle" : (available ? (valid ? "checkmark.circle.fill" : "exclamationmark.triangle.fill") : "doc"))
                .font(.system(size: 11))
                .foregroundStyle(!supported || !available ? Color.secondary
                                 : (valid ? Color.green : Color.orange))
            if !supported {
                Text(String(localized: "Backups are not tracked for this file type."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if !available {
                Text(String(localized: "No previous backup yet"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(valid
                     ? String(format: String(localized: "Current .bak: valid · %@"), Self.bytesText(payload["backupBytes"]))
                     : String(localized: "Current .bak: invalid"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(valid ? Color.secondary : Color.orange)
            }
            Spacer()
            if let count = payload["invalidCount"] as? Int, count > 0 {
                Text(String(format: String(localized: "%lld invalid backup(s)"), count))
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }
            Text(String(format: String(localized: "%lld backup(s)"), historyRows.count))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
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
                Text(Self.dateText(row["savedAt"]))
                    .font(.system(size: 10.5, design: .monospaced))
                if valid {
                    Text(String(format: String(localized: "%@ · %lld bytes"),
                                Self.bytesText(row["bytes"]), Self.intText(row["bytes"])))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                } else {
                    Text(String(localized: "Invalid backup"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if valid {
                    Button(String(localized: "Restore…")) {
                        confirmKind = .restore(id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(injected != nil || busyID != nil || loading)
                    .accessibilityIdentifier("office.backupHistory.restore.\(id)")
                    Button(String(localized: "Export…")) {
                        exportBackup(id: id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(injected != nil || busyID != nil || loading)
                    .accessibilityIdentifier("office.backupHistory.export.\(id)")
                } else {
                    Button(String(localized: "Restore…")) {}
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(true)
                        .accessibilityIdentifier("office.backupHistory.restore.\(id)")
                    Button(String(localized: "Export…")) {}
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(true)
                        .accessibilityIdentifier("office.backupHistory.export.\(id)")
                }
                Button(String(localized: "Delete")) {
                    confirmKind = .delete(id)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(injected != nil || busyID != nil || loading)
                .accessibilityIdentifier("office.backupHistory.delete.\(id)")
                if busyID == id {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
        .accessibilityIdentifier("office.backupHistory.row.\(id)")
    }

    private func refresh() async {
        guard let targetURL else { return }
        loading = true
        let result = await OfficeBackupHistoryService.listHistory(path: targetURL.path)
        if Task.isCancelled { return }
        loading = false
        payload = result
        if result["ok"] as? Bool != true {
            let code = (result["code"] as? String) ?? "list-failed"
            message = String(format: String(localized: "Could not read backups: %@"), code)
        }
    }

    private func restore(_ id: String) async {
        guard let targetURL else { return }
        busyID = id
        message = nil
        let result = await OfficeBackupHistoryService.restore(
            path: targetURL.path, backupID: id, confirm: true)
        busyID = nil
        if result["ok"] as? Bool == true {
            message = String(localized: "Backup restored. The previous current file is kept as .bak.")
            onRestored?()
            await refresh()
        } else {
            let code = (result["code"] as? String) ?? "restore-failed"
            message = String(format: String(localized: "Restore failed: %@"), code)
        }
    }

    private func exportBackup(id: String) {
        guard let targetURL else { return }
        let ext = targetURL.pathExtension
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: ext) {
            panel.allowedContentTypes = [type]
        }
        let stem = targetURL.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = "\(stem)-\(id).\(ext)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let existed = FileManager.default.fileExists(atPath: url.path)
        busyID = id
        message = nil
        Task { @MainActor in
            let result = await OfficeBackupHistoryService.exportHistory(
                path: targetURL.path, backupID: id,
                output: url.path, overwrite: existed)
            busyID = nil
            if result["ok"] as? Bool == true {
                let name = url.lastPathComponent
                message = String(format: String(localized: "Exported backup to %@ (%@)."),
                                 name, Self.bytesText(result["bytes"]))
            } else {
                message = errorText(for: (result["code"] as? String) ?? "write-failed")
            }
        }
    }

    private func deleteBackup(_ id: String) async {
        guard let targetURL else { return }
        busyID = id
        message = nil
        let result = await OfficeBackupHistoryService.deleteHistory(
            path: targetURL.path, backupID: id, confirm: true)
        busyID = nil
        if result["ok"] as? Bool == true {
            message = String(localized: "Backup version deleted from history.")
            await refresh()
        } else {
            message = errorText(for: (result["code"] as? String) ?? "write-failed")
        }
    }

    private func clearInvalidBackups() async {
        guard let targetURL else { return }
        busyID = "__clear__"
        message = nil
        let result = await OfficeBackupHistoryService.clearInvalidHistory(
            path: targetURL.path, confirm: true)
        busyID = nil
        if result["ok"] as? Bool == true {
            let removed = (result["removed"] as? Int) ?? 0
            message = String(format: String(localized: "Removed %lld invalid backup(s)."),
                             Int64(removed))
            await refresh()
        } else {
            message = errorText(for: (result["code"] as? String) ?? "write-failed")
        }
    }

    private func errorText(for code: String) -> String {
        switch code {
        case "invalid-output":
            return String(localized: "The output path must be a new Office file outside the current file and backup history.")
        case "output-exists":
            return String(localized: "The output file already exists.")
        case "write-failed":
            return String(localized: "Could not write the exported backup.")
        case "invalid-backup":
            return String(localized: "The backup version is invalid and cannot be exported.")
        case "history-not-found":
            return String(localized: "The backup version no longer exists.")
        case "confirm-required":
            return String(localized: "Confirmation is required.")
        default:
            return String(format: String(localized: "Operation failed: %@"), code)
        }
    }

    private static func bytesText(_ raw: Any?) -> String {
        let value = intText(raw)
        return ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file)
    }

    private static func intText(_ raw: Any?) -> Int {
        if let value = raw as? Int { return value }
        if let value = raw as? Int64 { return Int(value) }
        if let number = raw as? NSNumber { return number.intValue }
        return 0
    }

    private static func dateText(_ raw: Any?) -> String {
        let seconds: Double?
        if let value = raw as? Double { seconds = value }
        else if let number = raw as? NSNumber { seconds = number.doubleValue }
        else { seconds = nil }
        guard let seconds else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: seconds))
    }
}

/// 离屏快照夹具（`officebackuphistory`）：固定 2 有效 + 1 无效历史在 init 备好。
struct OfficeBackupHistoryFixtureView: View {
    private let injected: [String: Any]

    init() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        injected = [
            "ok": true,
            "path": "/Users/demo/Documents/report.docx",
            "supported": true,
            "backupAvailable": true,
            "backupValid": true,
            "backupBytes": 219_000,
            "invalidCount": 1,
            "totalBytes": 424_000,
            "maxHistory": 3,
            "history": [
                ["id": "backup-20261218-154000-1234abcd",
                 "savedAt": base.timeIntervalSince1970, "valid": true, "bytes": 214_000],
                ["id": "backup-20261218-140500-5678abcd",
                 "savedAt": base.addingTimeInterval(-3600).timeIntervalSince1970,
                 "valid": true, "bytes": 210_000],
                ["id": "backup-20261218-121000-9abcdef0",
                 "savedAt": base.addingTimeInterval(-7200).timeIntervalSince1970,
                 "valid": false, "bytes": 0],
            ],
        ]
    }

    var body: some View {
        OfficeBackupHistorySheet(targetURL: nil, injected: injected)
    }
}
