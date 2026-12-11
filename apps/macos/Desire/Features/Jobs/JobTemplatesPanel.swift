import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 命令模板（v0.8.40）：保存常用的后台命令，一键运行。
struct JobTemplatesPanel: View {
    @ObservedObject private var store = JobTemplateStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color

    @State private var name = ""
    @State private var tool = ""
    @State private var argsText = ""
    @State private var message: String?
    @State private var pendingImportData: Data?
    @State private var pendingImport: JobTemplateShareCore.Result?
    @State private var showImportOptions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(String(localized: "Command Templates"))
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button(String(localized: "Export…")) { exportTemplates() }
                    .buttonStyle(.borderless)
                    .disabled(store.templates.isEmpty)
                Button(String(localized: "Import…")) { importTemplates() }
                    .buttonStyle(.borderless)
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.borderless)
            }
            Text(String(localized: "Templates are allowlisted tools with argv only — no shell. Run them from here or ask the Agent."))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if store.templates.isEmpty {
                        Text(String(localized: "No templates yet."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 16)
                    }
                    ForEach(store.templates) { template in
                        row(template)
                    }
                }
            }
            .frame(maxHeight: 240)

            Divider()
            Text(String(localized: "New Template"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                TextField(String(localized: "Name"), text: $name)
                    .textFieldStyle(.roundedBorder)
                TextField(String(localized: "Tool (e.g. xcodebuild)"), text: $tool)
                    .textFieldStyle(.roundedBorder)
            }
            TextField(String(localized: "Arguments (space separated)"), text: $argsText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
            HStack {
                if let message {
                    Text(message)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Save Template")) { save() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty
                              || tool.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 560, height: 500)
        .confirmationDialog(
            String(localized: "Import \(pendingImport?.templates.count ?? 0) templates?"),
            isPresented: $showImportOptions, titleVisibility: .visible
        ) {
            Button(String(localized: "Import — skip duplicates")) { applyImport(.keep) }
            Button(String(localized: "Import — replace duplicates"), role: .destructive) {
                applyImport(.replace)
            }
            Button(String(localized: "Import — keep both")) { applyImport(.both) }
            Button(String(localized: "Cancel"), role: .cancel) { resetImport() }
        } message: {
            Text(importPreviewText)
        }
    }

    private var importPreviewText: String {
        guard let pendingImport else { return "" }
        let names = pendingImport.templates.prefix(8).map(\.name).joined(separator: "、")
        var text = names
        if pendingImport.templates.count > 8 { text += "…" }
        if !pendingImport.skipped.isEmpty {
            text += "\n" + String(localized: "Skipped \(pendingImport.skipped.count) invalid entries.")
        }
        return text
    }

    /// 导出只写本地新文件；不覆盖已有文件（文件面板默认名重复时系统会提示）。
    private func exportTemplates() {
        guard !store.templates.isEmpty else {
            message = String(localized: "No templates to export.")
            return
        }
        let panel = NSSavePanel()
        panel.title = String(localized: "Export Command Templates")
        panel.nameFieldStringValue = "Desire-JobTemplates.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try JobTemplateShareCore.encode(store.templates)
            try data.write(to: url, options: .atomic)
            message = String(localized: "Exported \(store.templates.count) templates.")
        } catch {
            message = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
    }

    /// 导入先读文件、校验并预览；确认后才写入，绝不自动运行。
    private func importTemplates() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import Command Templates")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize, size <= 5 * 1_024 * 1_024,
              let data = try? Data(contentsOf: url) else {
            message = String(localized: "Could not read that file.")
            return
        }
        do {
            let preview = try JobTemplateShareCore.decode(
                data, existing: store.templates, mode: .replace)
            guard !preview.templates.isEmpty else {
                message = preview.skipped.first
                    ?? String(localized: "No templates in that file.")
                return
            }
            pendingImportData = data
            pendingImport = preview
            showImportOptions = true
        } catch {
            message = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
    }

    private func applyImport(_ mode: JobTemplateShareCore.Mode) {
        defer { resetImport() }
        guard let data = pendingImportData else { return }
        do {
            let result = try JobTemplateShareCore.decode(
                data, existing: store.templates, mode: mode)
            var imported = 0
            for template in result.templates where store.save(template) {
                imported += 1
            }
            var text = String(localized: "Imported \(imported) templates.")
            if !result.skipped.isEmpty {
                text += " " + String(localized: "Skipped \(result.skipped.count).")
            }
            message = text
        } catch {
            message = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
    }

    private func resetImport() {
        pendingImportData = nil
        pendingImport = nil
        showImportOptions = false
    }

    private func row(_ template: JobTemplate) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "terminal")
                .font(.system(size: 11))
                .foregroundStyle(appAccent)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(template.name)
                    .font(.system(size: 11.5, weight: .medium))
                Text(([template.tool] + template.args).joined(separator: " "))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Button(String(localized: "Run")) { run(template) }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button {
                store.delete(template.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 3)
    }

    private func save() {
        let parts = argsText.split(separator: " ").map(String.init)
        let existing = store.template(named: name)
        let template = JobTemplate(
            id: existing?.id ?? UUID(),
            name: name, tool: tool, args: parts,
            createdAt: existing?.createdAt ?? Date())
        if store.save(template) {
            message = String(localized: "Saved.")
            argsText = ""
        } else {
            message = String(localized: "Check the name and tool.")
        }
    }

    private func run(_ template: JobTemplate) {
        message = String(localized: "Starting…")
        Task { @MainActor in
            let result = await BackgroundCommandStore.shared.start(
                tool: template.tool, args: template.args,
                title: template.name, cwd: template.cwd,
                timeoutMinutes: template.timeoutMinutes,
                conversationID: nil, report: .notify,
                maxAttempts: template.maxAttempts,
                retryOn: template.retryOn,
                priority: template.priority)
            switch result {
            case .success(let id):
                message = String(localized: "Started job \(id.uuidString).")
            case .failure(let error):
                message = error.message
            }
        }
    }
}
