import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 任务/工作流配置迁移包 Sheet（v0.9.47 W-19）：导出/导入预览/确认应用。
struct AutomationPackSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0
    @State private var includeTasks = true
    @State private var includeWorkflows = true
    @State private var policy = "skip"
    @State private var confirmImport = false
    @State private var path = ""
    @State private var preview: [String: Any]?
    @State private var message: String?
    @State private var errorText: String?
    @State private var busy = false

    var body: some View {
        DesireSheetScaffold(
            icon: "shippingbox.and.arrow.backward",
            title: String(localized: "Automation Pack"),
            subtitle: String(localized: "Export or import scheduled tasks and web workflows with secrets stripped."),
            width: 620,
            height: 540,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("", selection: $mode) {
                        Text(String(localized: "Export")).tag(0)
                        Text(String(localized: "Import")).tag(1)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if mode == 0 {
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 8) {
                                Toggle(String(localized: "Scheduled tasks"), isOn: $includeTasks)
                                Toggle(String(localized: "Web workflows"), isOn: $includeWorkflows)
                                Text(String(localized: "Secrets, webhook tokens, local folder paths, private feed URLs, and profile/container bindings are stripped. The pack is plain JSON and is not encrypted."))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    } else {
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Text(path.isEmpty ? String(localized: "No pack selected") : path)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Button(String(localized: "Choose File…")) { choosePack() }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                }
                                Picker(String(localized: "Conflict policy"), selection: $policy) {
                                    Text(String(localized: "Skip existing")).tag("skip")
                                    Text(String(localized: "Rename conflicts")).tag("rename")
                                }
                                .pickerStyle(.segmented)
                                Toggle(String(localized: "I understand imported tasks stay disabled and webhooks are off"), isOn: $confirmImport)
                                    .font(.system(size: 11))
                                    .accessibilityIdentifier("automationpack.confirm")
                            }
                        }
                        if let preview, preview["ok"] as? Bool == true {
                            previewView(preview)
                        }
                    }
                    if let message {
                        DesireSheetNotice(kind: .info, message: message)
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Close")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    if mode == 0 {
                        Button(String(localized: "Export Pack…")) { exportPack() }
                            .buttonStyle(.borderedProminent)
                            .disabled(busy || (!includeTasks && !includeWorkflows))
                            .accessibilityIdentifier("automationpack.export")
                    } else {
                        Button(String(localized: "Import")) { applyPack() }
                            .buttonStyle(.borderedProminent)
                            .disabled(busy || preview == nil || !confirmImport)
                            .accessibilityIdentifier("automationpack.apply")
                    }
                }
            })
        .accessibilityIdentifier("automationpack.sheet")
    }

    @ViewBuilder
    private func previewView(_ preview: [String: Any]) -> some View {
        let tasks = preview["tasks"] as? [[String: Any]] ?? []
        let workflows = preview["workflows"] as? [[String: Any]] ?? []
        let warnings = preview["warnings"] as? [String] ?? []
        DesireSectionCard {
            VStack(alignment: .leading, spacing: 5) {
                Text("\(String(localized: "Tasks")) (\(tasks.count)) · \(String(localized: "Workflows")) (\(workflows.count))")
                    .font(.system(size: 11.5, weight: .semibold))
                ForEach(Array(tasks.prefix(12).enumerated()), id: \.offset) { _, item in
                    Text(previewLine("task", item))
                        .font(.system(size: 10.5, design: .monospaced))
                        .lineLimit(1)
                }
                ForEach(Array(workflows.prefix(12).enumerated()), id: \.offset) { _, item in
                    Text(previewLine("workflow", item))
                        .font(.system(size: 10.5, design: .monospaced))
                        .lineLimit(1)
                }
                if !warnings.isEmpty {
                    Text(warnings.prefix(6).joined(separator: " · "))
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .lineLimit(3)
                }
            }
        }
    }

    private func previewLine(_ kind: String, _ item: [String: Any]) -> String {
        let name = item["name"] as? String ?? ""
        let action = item["action"] as? String ?? ""
        let final = item["finalName"] as? String ?? name
        let redacted = item["redacted"] as? [String] ?? []
        var line = "\(kind) · \(name) → \(final) [\(action)]"
        if !redacted.isEmpty { line += " · stripped: \(redacted.joined(separator: ","))" }
        if kind == "workflow" { line += " · webhook off" }
        return line
    }

    private func choosePack() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        path = url.path
        refreshPreview()
    }

    private func refreshPreview() {
        errorText = nil
        message = nil
        preview = nil
        confirmImport = false
        guard !path.isEmpty else { return }
        let result = AutomationPackService.preview(path: path, policy: policy)
        if result["ok"] as? Bool == true {
            preview = result
        } else {
            errorText = result["error"] as? String ?? String(localized: "Invalid automation pack.")
        }
    }

    private func exportPack() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "desire-automation-pack.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = true
        let result = AutomationPackService.exportPack(
            path: url.path, includeTasks: includeTasks, includeWorkflows: includeWorkflows)
        busy = false
        if result["ok"] as? Bool == true {
            message = String(format: String(localized: "Exported to %@"), result["path"] as? String ?? url.path)
            errorText = nil
        } else {
            errorText = result["code"] as? String == "output-exists"
                ? String(localized: "That file already exists; choose a new path.")
                : (result["error"] as? String ?? String(localized: "Could not export the automation pack."))
        }
    }

    private func applyPack() {
        guard let preview, let packHash = preview["packHash"] as? String else { return }
        busy = true
        let result = AutomationPackService.apply(
            path: path, policy: policy, expectedPackHash: packHash, confirm: confirmImport)
        busy = false
        if result["ok"] as? Bool == true {
            let tasks = (result["tasks"] as? [String] ?? []).count
            let workflows = (result["workflows"] as? [String] ?? []).count
            message = String(format: String(localized: "Imported %lld task(s) and %lld workflow(s). Tasks are disabled."), Int64(tasks), Int64(workflows))
            errorText = nil
            self.preview = nil
            confirmImport = false
        } else {
            errorText = result["error"] as? String ?? String(localized: "Could not import the automation pack.")
        }
    }
}
