import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 自定义模板库 Sheet（v0.9.43 I-14）：列表/应用/重命名/删除、从当前文档捕获、
/// 导出 `desire-image-templates/1` 包、导入预览与冲突计划（rename/skip/replace）。
struct ImageTemplateLibrarySheet: View {
    let session: ImageEditorSession?
    @ObservedObject private var store = ImageTemplateStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var selectedID: UUID?
    @State private var message: String?
    @State private var messageIsError = false
    @State private var packPath: String?
    @State private var preview: PreviewModel?
    @State private var policy: ImageTemplateCore.ConflictPolicy = .rename
    @State private var confirmReplace = false

    private struct PreviewModel: Equatable {
        var packHash: String
        var count: Int
        var templates: [TemplateRow]
        var items: [PlanRow]
        var addCount: Int
        var renameCount: Int
        var skipCount: Int
        var replaceCount: Int
        var requiresConfirm: Bool
        var truncated: Bool
    }

    private struct TemplateRow: Equatable {
        var name: String
        var width: Int
        var height: Int
        var starterLayerCount: Int
        var backgroundHex: String?
    }

    private struct PlanRow: Equatable {
        var action: String
        var incomingName: String
        var resultName: String?
        var existingID: String?
        var reason: String?
    }

    init(session: ImageEditorSession? = nil) {
        self.session = session
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if store.templates.isEmpty {
                        Text(String(localized: "No templates yet."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                    } else {
                        ForEach(store.templates) { template in
                            templateRow(template)
                        }
                    }
                    if let warning = store.loadWarning {
                        Text(warning)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .padding(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 150, maxHeight: 220)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
            .accessibilityIdentifier("image.templates.list")

            captureRow
            Divider()
            packButtons
            previewPanel

            Text(message ?? "")
                .font(.caption)
                .foregroundStyle(messageIsError ? Color.red : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 16, alignment: .leading)
                .accessibilityIdentifier("image.templates.result")

            HStack {
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 820, height: 700)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("image.templates.sheet")
        .onChange(of: policy) { _, _ in refreshPreview() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up")
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Templates"))
                    .font(.headline)
                Text(verbatim: "\(ImageEditorTemplate.all.count) \(String(localized: "Built-in")) · \(store.templates.count) \(String(localized: "Custom")) / \(ImageTemplateCore.maxTemplates)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func metaText(_ template: ImageTemplateCore.Template) -> String {
        let dims = "\(template.width)×\(template.height)"
        let layers = "\(template.starterLayers.count) \(String(localized: "Layers"))"
        let background = template.backgroundHex ?? String(localized: "Transparent")
        let date = DateFormatter.localizedString(
            from: template.updatedAt, dateStyle: .short, timeStyle: .short)
        return "\(dims) · \(layers) · \(background) · \(date)"
    }

    private func templateRow(_ template: ImageTemplateCore.Template) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(template.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(verbatim: metaText(template))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(String(localized: "Apply")) { applyTemplate(template) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("image.templates.apply")
            Button(String(localized: "Rename")) {
                selectedID = template.id
                name = template.name
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button(String(localized: "Delete")) { deleteTemplate(template) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("image.templates.delete")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(selectedID == template.id
                      ? Color(nsColor: .selectedContentBackgroundColor).opacity(0.18)
                      : Color.clear))
    }

    private var captureRow: some View {
        HStack(spacing: 8) {
            Text(String(localized: "Name"))
                .font(.caption)
            TextField("", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .accessibilityIdentifier("image.templates.name")
            Button(String(localized: "Save Current as Template…")) { saveCurrent() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("image.templates.save")
            Button(String(localized: "Rename")) { renameSelected() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(selectedID == nil
                          || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Spacer()
        }
    }

    private var packButtons: some View {
        HStack(spacing: 8) {
            Button(String(localized: "Export Pack…")) { exportPack() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("image.templates.export")
            Button(String(localized: "Choose Pack…")) { choosePack() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("image.templates.import")
            if let packPath {
                Text(URL(fileURLWithPath: packPath).lastPathComponent)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
    }

    private var previewPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let preview {
                previewView(preview)
            } else {
                Text(String(localized: "No pack selected."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35)))
        .accessibilityIdentifier("image.templates.import.preview")
    }

    private func previewView(_ model: PreviewModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "\(URL(fileURLWithPath: packPath ?? "").lastPathComponent) · \(model.count)")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(model.templates.enumerated()), id: \.offset) { index, row in
                        let planRow = index < model.items.count ? model.items[index] : nil
                        HStack(spacing: 6) {
                            Text(verbatim: actionGlyph(planRow?.action))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(actionStyle(planRow?.action))
                                .frame(width: 14)
                            Text(row.name)
                                .font(.system(size: 10.5))
                                .lineLimit(1)
                            Text(verbatim: previewMeta(row))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            if let planRow, let resultName = planRow.resultName,
                               resultName != planRow.incomingName {
                                Text(verbatim: "→ \(resultName)")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.orange)
                                    .lineLimit(1)
                            }
                            if let reason = planRow?.reason {
                                Text(verbatim: reason)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(4)
            }
            .frame(minHeight: 70, maxHeight: 140)
            HStack(spacing: 8) {
                Text(String(localized: "Conflict Policy"))
                    .font(.caption)
                Picker("", selection: $policy) {
                    Text(String(localized: "Rename conflicts")).tag(ImageTemplateCore.ConflictPolicy.rename)
                    Text(String(localized: "Skip conflicts")).tag(ImageTemplateCore.ConflictPolicy.skip)
                    Text(String(localized: "Replace conflicts")).tag(ImageTemplateCore.ConflictPolicy.replace)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                Spacer()
            }
            HStack(spacing: 8) {
                Toggle(String(localized: "Replace existing templates"),
                       isOn: $confirmReplace)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                if model.requiresConfirm && policy == .replace && !confirmReplace {
                    Text(String(localized: "Replacing existing templates requires confirmation."))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button(String(localized: "Apply Import")) { applyImport() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(preview == nil)
                    .accessibilityIdentifier("image.templates.import.apply")
            }
            Text(verbatim: "+ \(model.addCount) · ~ \(model.renameCount) · = \(model.replaceCount) · - \(model.skipCount)\(model.truncated ? " · truncated" : "")")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
        }
    }


    private func previewMeta(_ row: TemplateRow) -> String {
        var parts = ["\(row.width)×\(row.height)",
                     "\(row.starterLayerCount) \(String(localized: "Layers"))"]
        if let background = row.backgroundHex, !background.isEmpty {
            parts.append(background)
        }
        return parts.joined(separator: " · ")
    }

    private func actionGlyph(_ action: String?) -> String {
        switch action {
        case "add": return "+"
        case "rename": return "~"
        case "replace": return "="
        case "skip": return "-"
        default: return "·"
        }
    }

    private func actionStyle(_ action: String?) -> Color {
        switch action {
        case "rename": return .orange
        case "replace": return .red
        case "skip": return .secondary
        default: return .primary
        }
    }

    // MARK: - Actions

    private func applyTemplate(_ template: ImageTemplateCore.Template) {
        guard let session else {
            message = ImageTemplateService.message(for: "invalid-input")
            messageIsError = true
            return
        }
        Task { @MainActor in
            let result = await ImageTemplateService.applyTemplateToNewDocument(
                template, session: session)
            if result["ok"] as? Bool == true {
                messageIsError = false
                message = String(localized: "New document created")
            } else if result["cancelled"] as? Bool == true {
                messageIsError = true
                message = ImageTemplateService.message(for: "cancelled")
            } else {
                handleFailure(result)
            }
        }
    }

    private func deleteTemplate(_ template: ImageTemplateCore.Template) {
        let result = ImageTemplateService.deleteTemplate(id: template.id)
        if result["ok"] as? Bool == true {
            messageIsError = false
            message = "\(template.name) · \(String(localized: "Deleted"))"
            if selectedID == template.id { selectedID = nil }
        } else {
            handleFailure(result)
        }
    }

    private func saveCurrent() {
        guard let session else {
            message = ImageTemplateService.message(for: "invalid-input")
            messageIsError = true
            return
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = ImageTemplateService.captureCurrentDocument(
            session: session, name: trimmed)
        guard result["ok"] as? Bool == true else {
            handleFailure(result)
            return
        }
        messageIsError = false
        let saved = (result["template"] as? [String: Any])?["name"] as? String ?? trimmed
        let skipped = result["skippedLayerCount"] as? Int ?? 0
        var text = String(format: String(localized: "Saved template “%@”."), saved)
        if skipped > 0 {
            text += " · " + String(format: String(localized: "%lld layer(s) skipped"),
                                   Int64(skipped))
        }
        message = text
        name = ""
        selectedID = (result["id"] as? String).flatMap(UUID.init(uuidString:))
    }

    private func renameSelected() {
        guard let selectedID,
              let template = store.template(id: selectedID) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = ImageTemplateService.saveTemplate(
            name: trimmed, width: template.width, height: template.height,
            backgroundHex: template.backgroundHex,
            starterLayers: template.starterLayers, id: template.id)
        guard result["ok"] as? Bool == true else {
            handleFailure(result)
            return
        }
        messageIsError = false
        message = String(format: String(localized: "Renamed to %@."), trimmed)
        name = ""
    }

    private func exportPack() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.json]
        panel.nameFieldStringValue = "desire-image-templates.json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let existed = FileManager.default.fileExists(atPath: url.path)
        let result = ImageTemplateService.exportPack(
            path: url.path, ids: nil, overwrite: existed)
        guard result["ok"] as? Bool == true else {
            handleFailure(result)
            return
        }
        messageIsError = false
        message = String(format: String(localized: "Exported pack to %@"), url.path)
    }

    private func choosePack() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        packPath = url.path
        confirmReplace = false
        refreshPreview()
    }

    private func refreshPreview() {
        guard let packPath else { return }
        let result = ImageTemplateService.previewImport(
            path: packPath, conflictPolicy: policy.rawValue)
        guard result["ok"] as? Bool == true else {
            preview = nil
            handleFailure(result)
            return
        }
        messageIsError = false
        message = nil
        let templatesRaw = result["templates"] as? [[String: Any]] ?? []
        let planRaw = result["plan"] as? [String: Any] ?? [:]
        let itemsRaw = planRaw["items"] as? [[String: Any]] ?? []
        preview = PreviewModel(
            packHash: result["packHash"] as? String ?? "",
            count: result["count"] as? Int ?? 0,
            templates: templatesRaw.map {
                TemplateRow(name: $0["name"] as? String ?? "",
                            width: $0["width"] as? Int ?? 0,
                            height: $0["height"] as? Int ?? 0,
                            starterLayerCount: $0["starterLayerCount"] as? Int ?? 0,
                            backgroundHex: $0["backgroundHex"] as? String)
            },
            items: itemsRaw.map {
                PlanRow(action: $0["action"] as? String ?? "",
                        incomingName: $0["incomingName"] as? String ?? "",
                        resultName: $0["resultName"] as? String,
                        existingID: $0["existingID"] as? String,
                        reason: $0["reason"] as? String)
            },
            addCount: planRaw["addCount"] as? Int ?? 0,
            renameCount: planRaw["renameCount"] as? Int ?? 0,
            skipCount: planRaw["skipCount"] as? Int ?? 0,
            replaceCount: planRaw["replaceCount"] as? Int ?? 0,
            requiresConfirm: planRaw["requiresConfirm"] as? Bool ?? false,
            truncated: planRaw["truncated"] as? Bool ?? false)
    }

    private func applyImport() {
        guard let packPath, let preview else { return }
        let result = ImageTemplateService.applyImport(
            path: packPath, conflictPolicy: policy.rawValue,
            confirmReplace: confirmReplace, expectedPackHash: preview.packHash)
        guard result["ok"] as? Bool == true else {
            handleFailure(result)
            return
        }
        messageIsError = false
        let added = result["added"] as? Int ?? 0
        let renamed = result["renamed"] as? Int ?? 0
        let replaced = result["replaced"] as? Int ?? 0
        let skipped = result["skipped"] as? Int ?? 0
        message = String(
            format: String(localized: "Imported: %lld added · %lld renamed · %lld replaced · %lld skipped"),
            Int64(added), Int64(renamed), Int64(replaced), Int64(skipped))
        refreshPreview()
    }

    private func handleFailure(_ payload: [String: Any]) {
        let code = payload["code"] as? String ?? "write-failed"
        message = ImageTemplateService.message(for: code)
        messageIsError = true
    }
}
