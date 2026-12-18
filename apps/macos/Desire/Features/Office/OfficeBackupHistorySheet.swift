import SwiftUI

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
    @State private var pendingRestoreID: String?
    @State private var showRestoreConfirm = false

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
                Text(String(localized: "Restoring keeps the current file as .bak and preserves the selected history version."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if injected == nil {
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
        .alert(String(localized: "Restore this backup?"), isPresented: $showRestoreConfirm) {
            Button(String(localized: "Restore"), role: .destructive) {
                if let id = pendingRestoreID {
                    pendingRestoreID = nil
                    Task { await restore(id) }
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingRestoreID = nil }
        } message: {
            Text(String(localized: "The current file is saved as .bak first; the selected history version becomes the current file."))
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
            if valid {
                Button(String(localized: "Restore…")) {
                    pendingRestoreID = id
                    showRestoreConfirm = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(injected != nil || busyID != nil)
                .accessibilityIdentifier("office.backupHistory.restore.\(id)")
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
