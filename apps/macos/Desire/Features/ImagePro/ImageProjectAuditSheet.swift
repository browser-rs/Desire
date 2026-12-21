import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// ImagePro 工程健康 Sheet（v0.9.36 I-07）：只读审计 + 显式收集为新工程包。
struct ImageProjectAuditSheet: View {
    let initialPath: String
    var onClose: () -> Void = {}
    var onSourceRelink: (() -> Void)? = nil
    @State private var path: String
    @State private var report: [String: Any]?
    @State private var message: String?
    @State private var acceptChanged = false
    @State private var confirmRestore = false
    @State private var history: [[String: Any]] = []
    @State private var historyInvalidCount = 0
    @State private var pendingHistoryID: String?
    @State private var showHistoryRestore = false
    @State private var pendingDeleteHistoryID: String?
    @State private var showDeleteHistoryConfirm = false
    @State private var showClearInvalidConfirm = false
    @State private var exportingHistoryID: String?
    @State private var showCompact = false

    init(initialPath: String, onClose: @escaping () -> Void = {},
         onSourceRelink: (() -> Void)? = nil) {
        self.initialPath = initialPath
        self.onClose = onClose
        self.onSourceRelink = onSourceRelink
        _path = State(initialValue: initialPath)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "cross.case",
            title: String(localized: "Project Health"),
            subtitle: String(localized: "Audit missing layers, linked sources and package limits without modifying the project"),
            width: 680,
            height: 520,
            actions: {
                if let onSourceRelink {
                    Button(String(localized: "Relink Linked Sources…")) { onSourceRelink() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("image.sourceRelink.open")
                }
                Button(String(localized: "Compact Copy")) { showCompact = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(path.isEmpty)
                    .accessibilityIdentifier("image.compact.open")
                Button(String(localized: "Close")) { onClose() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        TextField(String(localized: "Project path"), text: $path)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 10.5, design: .monospaced))
                        Button(String(localized: "Audit")) { runAudit() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                    if let report {
                        let errors = report["errors"] as? Int ?? 0
                        let warnings = report["warnings"] as? Int ?? 0
                        let canCollect = report["canCollect"] as? Bool ?? false
                        let requiresAccept = report["requiresAcceptChanged"] as? Bool ?? false
                        Text(String(localized: "Errors: \(errors) · Warnings: \(warnings)"))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(errors > 0 ? .orange : .secondary)
                        if requiresAccept {
                            Toggle(String(localized: "I reviewed changed linked sources and accept embedding the current files"),
                                   isOn: $acceptChanged)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 10.5))
                        }
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(Array((report["diagnostics"] as? [[String: Any]] ?? []).enumerated()),
                                        id: \.offset) { _, item in
                                    HStack(alignment: .top, spacing: 6) {
                                        Text((item["severity"] as? String ?? "").uppercased())
                                            .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle((item["severity"] as? String) == "error" ? .red : .orange)
                                            .frame(width: 44, alignment: .leading)
                                        Text((item["code"] as? String) ?? "")
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 150, alignment: .leading)
                                        Text((item["message"] as? String) ?? "")
                                            .font(.system(size: 10.5))
                                        Spacer(minLength: 0)
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 220)
                        if canCollect {
                            let output = path + "-packed.desimage"
                            Button(String(localized: "Collect Linked Sources…")) {
                                collect(to: output)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(requiresAccept && !acceptChanged)
                            .accessibilityIdentifier("image.project.collect")
                        }
                        let backupAvailable = report["backupAvailable"] as? Bool ?? false
                        let backupValid = report["backupValid"] as? Bool ?? false
                        if backupAvailable {
                            HStack(spacing: 8) {
                                Text(backupValid
                                     ? String(localized: "Backup available and valid (.bak)")
                                     : String(localized: "Backup exists but is invalid"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(backupValid ? Color.secondary : Color.orange)
                                if backupValid {
                                    Button(String(localized: "Restore Backup…")) { confirmRestore = true }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .accessibilityIdentifier("image.project.restore")
                                }
                            }
                        }
                        if !history.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                let validCount = history.filter { ($0["valid"] as? Bool) == true }.count
                                let invalidCount = history.count - validCount
                                let totalBytes = history.reduce(Int64(0)) { partial, entry in
                                    partial + Int64((entry["bytes"] as? Int) ?? 0)
                                }
                                HStack(spacing: 8) {
                                    Text(String(format: String(localized: "Backup history (%lld)"), history.count))
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    Text(String(format: String(localized: "Valid %lld · Invalid %lld · %@"),
                                                validCount, invalidCount,
                                                ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)))
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if invalidCount > 0 {
                                        Button(String(localized: "Clear Invalid")) { showClearInvalidConfirm = true }
                                            .buttonStyle(.bordered)
                                            .controlSize(.mini)
                                            .accessibilityIdentifier("image.project.history.clearInvalid")
                                    }
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    ForEach(Array(history.enumerated()), id: \.offset) { _, entry in
                                        let id = entry["id"] as? String ?? ""
                                        let valid = entry["valid"] as? Bool ?? false
                                        HStack(spacing: 6) {
                                            Text(Self.historyDate(entry["savedAt"]))
                                                .font(.system(size: 10, design: .monospaced))
                                            if let bytes = entry["bytes"] as? Int, let files = entry["fileCount"] as? Int {
                                                Text("\(files) files · \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))")
                                                    .font(.system(size: 9.5))
                                                    .foregroundStyle(.secondary)
                                            }
                                            if valid {
                                                Button(String(localized: "Restore…")) {
                                                    pendingHistoryID = id
                                                    showHistoryRestore = true
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.mini)
                                                .accessibilityIdentifier("image.project.history.restore.\(id)")
                                                Button(String(localized: "Save Copy…")) { exportHistory(id) }
                                                    .buttonStyle(.bordered)
                                                    .controlSize(.mini)
                                                    .disabled(exportingHistoryID != nil)
                                                    .accessibilityIdentifier("image.project.history.export.\(id)")
                                            } else {
                                                Text(String(localized: "Invalid backup"))
                                                    .font(.system(size: 9.5))
                                                    .foregroundStyle(.orange)
                                            }
                                            Spacer(minLength: 0)
                                            Button {
                                                pendingDeleteHistoryID = id
                                                showDeleteHistoryConfirm = true
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.system(size: 9.5))
                                                    .foregroundStyle(.red.opacity(0.7))
                                            }
                                            .buttonStyle(.plain)
                                            .help(String(localized: "Delete history version"))
                                            .accessibilityIdentifier("image.project.history.delete.\(id)")
                                        }
                                    }
                                }
                                .accessibilityIdentifier("image.project.history.list")
                            }
                        }
                    }
                    if let message {
                        Text(message)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("image.project.message")
                    }
                }
            },
            footer: { EmptyView() }
        )
        .onAppear { if !path.isEmpty { runAudit() } }
        .alert(String(localized: "Restore project from backup?"), isPresented: $confirmRestore) {
            Button(String(localized: "Restore"), role: .destructive) { restoreBackup() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "The current project (if present) is kept as a .corrupt-* copy; the backup becomes the project."))
        }
        .alert(String(localized: "Restore history version?"), isPresented: $showHistoryRestore) {
            Button(String(localized: "Restore"), role: .destructive) {
                if let id = pendingHistoryID { restoreHistory(id) }
                pendingHistoryID = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingHistoryID = nil }
        } message: {
            Text(String(localized: "The current project is kept as the .bak backup; the selected history version becomes the project."))
        }
        .alert(String(localized: "Delete this history version?"), isPresented: $showDeleteHistoryConfirm) {
            Button(String(localized: "Delete"), role: .destructive) {
                if let id = pendingDeleteHistoryID { deleteHistory(id) }
                pendingDeleteHistoryID = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingDeleteHistoryID = nil }
        } message: {
            Text(String(localized: "The selected history version is removed; the current project and .bak are not touched."))
        }
        .alert(String(localized: "Clear invalid history?"), isPresented: $showClearInvalidConfirm) {
            Button(String(localized: "Clear Invalid"), role: .destructive) { clearInvalidHistory() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Only invalid history entries are removed; valid versions and the current project are kept."))
        }
        .sheet(isPresented: $showCompact) {
            ImageProjectCompactSheet(path: path)
        }
        .accessibilityIdentifier("image.projectAudit.sheet")
    }

    private func runAudit() {
        message = nil
        report = ImageProjectAuditService.audit(path: path)
        let historyPayload = ImageProjectPackageService.backupHistory(path: path)
        history = historyPayload["history"] as? [[String: Any]] ?? []
        historyInvalidCount = historyPayload["invalidHistoryCount"] as? Int ?? 0
    }

    private func deleteHistory(_ id: String) {
        let result = ImageProjectPackageService.deleteHistory(
            path: path, backupID: id, confirm: true)
        let text = result["ok"] as? Bool == true
            ? String(localized: "Deleted history version")
            : String(format: String(localized: "Delete history version failed: %@"),
                     (result["code"] as? String) ?? "failed")
        runAudit()
        message = text
    }

    private func clearInvalidHistory() {
        let result = ImageProjectPackageService.clearInvalidHistory(path: path, confirm: true)
        let text: String
        if result["ok"] as? Bool == true {
            let removed = result["removed"] as? Int ?? 0
            text = removed == 0 ? String(localized: "No invalid history entries to remove")
                : String(format: String(localized: "Cleared %lld invalid backup(s)"), removed)
        } else {
            text = String(format: String(localized: "Clear failed: %@"),
                          (result["code"] as? String) ?? "failed")
        }
        runAudit()
        message = text
    }

    private func exportHistory(_ id: String) {
        guard exportingHistoryID == nil else { return }
        let base = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        let panel = NSSavePanel()
        panel.title = String(localized: "Save History Version As")
        panel.nameFieldStringValue = "\(base)-\(id).desimage"
        if let type = UTType(filenameExtension: "desimage") { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exportingHistoryID = id
        Task { @MainActor in
            let result = await ImageProjectPackageService.exportHistory(
                path: path, backupID: id, output: url.path, overwrite: true)
            exportingHistoryID = nil
            let text: String
            if result["ok"] as? Bool == true {
                text = String(format: String(localized: "Exported history version to %@"),
                              (result["output"] as? String) ?? url.path)
            } else {
                text = String(format: String(localized: "Export history version failed: %@"),
                              (result["code"] as? String) ?? "failed")
            }
            runAudit()
            message = text
        }
    }

    private func restoreHistory(_ id: String) {
        let result = ImageProjectPackageService.recover(path: path, confirm: true, backupID: id)
        if result["ok"] as? Bool == true {
            message = String(localized: "Project restored from history")
        } else {
            message = String(localized: "Restore failed: \((result["code"] as? String) ?? "failed")")
        }
        runAudit()
    }

    private static func historyDate(_ raw: Any?) -> String {
        guard let seconds = raw as? Double else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: seconds))
    }

    private func restoreBackup() {
        let result = ImageProjectPackageService.recover(path: path, confirm: true)
        if result["ok"] as? Bool == true {
            if result["recovered"] as? Bool == true {
                message = String(localized: "Project restored from backup")
            } else {
                message = String(localized: "Project is already valid; no restore needed")
            }
        } else {
            message = (result["message"] as? String)
                ?? String(localized: "Restore failed: \((result["code"] as? String) ?? "failed")")
        }
        runAudit()
    }

    private func collect(to output: String) {
        let result = ImageProjectAuditService.collect(
            path: path, output: output, acceptChanged: acceptChanged)
        if (result["ok"] as? Bool) == true {
            message = String(localized: "Collected into \(output)")
        } else {
            message = String(localized: "Collect blocked: \((result["code"] as? String) ?? "failed")")
        }
        runAudit()
    }
}

/// 离屏快照夹具（`imageprojecthealth`）：固定 audit 报告。
struct ImageProjectAuditFixtureView: View {
    let report: ImageProjectAuditCore.Report

    init() {
        let id1 = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        let id2 = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
        let input = ImageProjectAuditCore.Input(
            manifestVersion: 1, canvasWidth: 1920, canvasHeight: 1080,
            activeLayerID: id1,
            layers: [
                .init(id: id1, name: "Hero", hasBitmap: true, hasMask: true,
                      sourceKind: "embedded", sourceStatus: "embedded",
                      sourceFileName: "hero.png", sourceBytes: 120_000, hasLinkedPath: false),
                .init(id: id2, name: "Linked texture", hasBitmap: true, hasMask: false,
                      sourceKind: "linked", sourceStatus: "changed",
                      sourceFileName: "texture.png", sourceBytes: 64_000, hasLinkedPath: true),
            ],
            files: ["layers/\(id1.uuidString).png", "layers/\(id2.uuidString).png"],
            masks: ["masks/\(id1.uuidString).png"])
        report = ImageProjectAuditCore.audit(input)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "cross.case")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Project Health"))
                        .font(.headline)
                    Text("demo.desimage")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(report.summary)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Text("Layers \(report.layerCount) · linked \(report.linkedSourceCount) · embedded \(report.embeddedSourceCount) · missing \(report.missingLinkedCount) · changed \(report.changedLinkedCount)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
            ForEach(Array(report.diagnostics.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 6) {
                    Text(item.severity.uppercased())
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(item.severity == "error" ? .red : .orange)
                        .frame(width: 44, alignment: .leading)
                    Text(item.code)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 160, alignment: .leading)
                    Text(item.message)
                        .font(.system(size: 10.5))
                    Spacer(minLength: 0)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            }
            Text(report.requiresAcceptChanged
                 ? String(localized: "Collect requires accepting changed linked sources")
                 : String(localized: "Ready to collect"))
                .font(.system(size: 10))
                .foregroundStyle(report.requiresAcceptChanged ? .orange : .secondary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("image.projectAudit.fixture")
    }
}
