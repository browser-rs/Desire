import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 运行历史导出 Sheet（v0.9.40 W-12）。
struct TaskRunExportSheet: View {
    let taskName: String?
    @Environment(\.dismiss) private var dismiss
    @State private var includeContent = false
    @State private var message: String?

    init(taskName: String?) {
        self.taskName = taskName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(.tint)
                Text(String(localized: "Export Run History"))
                    .font(.headline)
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }
            if let taskName {
                Text(String(format: String(localized: "Only runs of task: %@"), taskName))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(String(localized: "All task runs in the retained history."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Toggle(String(localized: "Include prompts, outputs and trigger context"), isOn: $includeContent)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
            if includeContent {
                Text(String(localized: "Content fields are redacted for common secrets and truncated to 4,000 characters. Export files may still contain sensitive data; store them carefully."))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("task.runs.export.message")
            }
            Spacer()
            HStack {
                Text(String(localized: "JSON schema: desire-task-runs/1"))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button(String(localized: "Export…")) { export() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("task.runs.export.save")
            }
        }
        .padding(16)
        .frame(width: 500, height: 300)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("task.runs.export.sheet")
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "desire-task-runs.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let filter = TaskRunArchiveCore.ExportFilter(
            taskName: taskName, includeContent: includeContent)
        let overwrite = FileManager.default.fileExists(atPath: url.path)
        let result = TaskRunArchiveService.export(
            path: url.path, filter: filter, overwrite: overwrite)
        if result["ok"] as? Bool == true {
            let count = (result["count"] as? Int) ?? 0
            message = String(format: String(localized: "Exported %lld run(s)."), Int64(count))
        } else {
            message = (result["message"] as? String)
                ?? TaskRunArchiveService.message(for: (result["code"] as? String) ?? "invalid-input")
        }
    }
}

/// 运行历史清理 Sheet（v0.9.40 W-12）：预览后确认移除旧终态记录。
struct TaskRunCleanupSheet: View {
    let defaultTaskName: String?
    private let injected: [String: Any]?
    @Environment(\.dismiss) private var dismiss
    @State private var allTasks: Bool
    @State private var olderThanDays = 90
    @State private var keepLatest = 1
    @State private var statusFilter = ""
    @State private var previewPayload: [String: Any] = [:]
    @State private var message: String?
    @State private var busy = false
    @State private var showConfirm = false

    init(defaultTaskName: String?, injected: [String: Any]? = nil) {
        self.defaultTaskName = defaultTaskName
        self.injected = injected
        _allTasks = State(initialValue: defaultTaskName == nil)
        _previewPayload = State(initialValue: injected ?? [:])
    }

    private var candidates: [[String: Any]] {
        (previewPayload["candidates"] as? [[String: Any]]) ?? []
    }

    private var removedCount: Int {
        (previewPayload["removedCount"] as? Int) ?? candidates.count
    }

    private var policy: TaskRunArchiveCore.CleanupPolicy {
        TaskRunArchiveCore.CleanupPolicy(
            taskName: allTasks ? nil : defaultTaskName,
            olderThanDays: olderThanDays,
            status: statusFilter.isEmpty ? nil : statusFilter,
            keepLatestPerTask: keepLatest)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "trash")
                    .foregroundStyle(.orange)
                Text(String(localized: "Clean Up Run History"))
                    .font(.headline)
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }
            controls
            summaryRow
            if candidates.isEmpty {
                Text(String(localized: "No eligible run records for this policy."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(candidates.enumerated()), id: \.offset) { _, row in
                            candidateRow(row)
                        }
                    }
                    .padding(2)
                }
                .accessibilityIdentifier("task.runs.cleanup.list")
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("task.runs.cleanup.message")
            }
            HStack(spacing: 8) {
                Text(String(localized: "Removes run history only. Task definitions, schedules, budgets and chains stay unchanged."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(String(localized: "Preview")) { preview() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy || injected != nil)
                Button(String(format: String(localized: "Remove %lld Runs…"),
                              Int64(removedCount))) {
                    showConfirm = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(.red)
                .disabled(busy || injected != nil || removedCount == 0)
                .accessibilityIdentifier("task.runs.cleanup.remove")
            }
        }
        .padding(16)
        .frame(width: 640, height: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("task.runs.cleanup.sheet")
        .task {
            if injected == nil { preview() }
        }
        .alert(String(localized: "Remove selected run records?"), isPresented: $showConfirm) {
            Button(String(localized: "Remove Runs"), role: .destructive) {
                cleanup()
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Removing run history only. Task definitions, schedules, budgets and chains stay unchanged. Export first if you need an archive."))
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 7) {
            Toggle(String(localized: "All tasks"), isOn: $allTasks)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
                .disabled(defaultTaskName == nil || injected != nil)
            HStack(spacing: 12) {
                Picker(String(localized: "Older than"), selection: $olderThanDays) {
                    ForEach([30, 90, 180], id: \.self) { days in
                        Text(String(format: String(localized: "%lld days"), Int64(days))).tag(days)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 170)
                .disabled(injected != nil)
                Picker(String(localized: "Keep latest per task"), selection: $keepLatest) {
                    ForEach([1, 3, 5], id: \.self) { count in
                        Text(String(format: String(localized: "%lld run(s)"), Int64(count))).tag(count)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 170)
                .disabled(injected != nil)
                Picker(String(localized: "Status"), selection: $statusFilter) {
                    Text(String(localized: "Any status")).tag("")
                    ForEach(["delivered", "success", "failed", "missed"], id: \.self) { status in
                        Text(verbatim: status).tag(status)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 140)
                .disabled(injected != nil)
                Spacer()
            }
        }
    }

    private var summaryRow: some View {
        let remaining = (previewPayload["remainingCount"] as? Int) ?? 0
        let kept = (previewPayload["keptLatestCount"] as? Int) ?? 0
        let protected = (previewPayload["protectedCount"] as? Int) ?? 0
        return Text(String(format: String(localized: "Will remove %lld run(s) · keep latest %lld · protected %lld · remaining %lld"),
                           Int64(removedCount), Int64(kept), Int64(protected), Int64(remaining)))
            .font(.system(size: 10.5, design: .monospaced))
            .foregroundStyle(removedCount > 0 ? Color.orange : Color.secondary)
            .accessibilityIdentifier("task.runs.cleanup.summary")
    }

    private func candidateRow(_ row: [String: Any]) -> some View {
        let taskName = (row["taskName"] as? String) ?? ""
        let status = (row["status"] as? String) ?? ""
        let fired = (row["firedAt"] as? Double) ?? 0
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let time = formatter.string(from: Date(timeIntervalSince1970: fired))
        return HStack(spacing: 8) {
            Image(systemName: "clock")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            Text(time)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(taskName)
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(1)
            Text(status)
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    private func preview() {
        busy = true
        message = nil
        let result = TaskRunArchiveService.previewPayload(policy: policy)
        busy = false
        if result["ok"] as? Bool == true {
            previewPayload = result
        } else {
            previewPayload = [:]
            message = (result["message"] as? String)
                ?? TaskRunArchiveService.message(for: (result["code"] as? String) ?? "invalid-input")
        }
    }

    private func cleanup() {
        busy = true
        message = nil
        let result = TaskRunArchiveService.cleanupPayload(policy: policy, confirm: true)
        busy = false
        if result["ok"] as? Bool == true {
            let removed = (result["removed"] as? Int) ?? 0
            let remaining = (result["remaining"] as? Int) ?? 0
            preview()
            message = String(format: String(localized: "Removed %lld run(s); %lld remaining."),
                             Int64(removed), Int64(remaining))
        } else {
            message = (result["message"] as? String)
                ?? TaskRunArchiveService.message(for: (result["code"] as? String) ?? "invalid-input")
        }
    }
}

/// 离屏快照夹具（`taskrunarchive`）：固定清理预览在 init 备好。
struct TaskRunArchiveFixtureView: View {
    private let fixture: [String: Any] = [
        "ok": true, "removedCount": 2, "remainingCount": 3,
        "protectedCount": 1, "keptLatestCount": 1,
        "candidates": [
            ["id": "11111111-1111-4111-8111-111111111111",
             "taskName": "nightly", "status": "success", "firedAt": 1_780_000_000.0],
            ["id": "22222222-2222-4222-8222-222222222222",
             "taskName": "nightly", "status": "failed", "firedAt": 1_779_000_000.0],
        ],
    ]

    var body: some View {
        TaskRunCleanupSheet(defaultTaskName: "nightly", injected: fixture)
    }
}
