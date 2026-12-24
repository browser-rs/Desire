import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 批量修图 Sheet（v0.9.52 I-23）：选择文件夹/格式/质量/长边/抠图/预设后启动
/// 批量修图作业；逐图覆盖与取消后继续在 Jobs 详情的 Overrides Sheet 里操作。
struct ImageBatchEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject private var presetStore = ImageAdjustPresetStore.shared
    @ObservedObject private var batchPresetStore = ImageBatchEditPresetStore.shared
    @State private var folderPath = ""
    @State private var format = "jpeg"
    @State private var quality = 0.9
    @State private var longEdgeText = ""
    @State private var recursive = false
    @State private var cutout = false
    @State private var presetName = ""
    @State private var batchPresetName = ""
    @State private var batchPresetAdjustJSON: String?
    @State private var batchPresetFilterRaw: String?
    @State private var message: String?
    @State private var isError = false

    var body: some View {
        DesireSheetScaffold(
            icon: "photo.stack",
            title: String(localized: "Batch Edit Folder"),
            subtitle: String(localized: "Writes edited copies into Edited/ with a manifest; source images are never changed."),
            width: 560,
            height: 470,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        TextField(String(localized: "Source Folder"), text: $folderPath)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityIdentifier("image.batchEdit.folder")
                        Button(String(localized: "Choose Folder…")) { chooseFolder() }
                            .controlSize(.small)
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(String(localized: "Format"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Picker("", selection: $format) {
                                    Text("JPEG").tag("jpeg")
                                    Text("PNG").tag("png")
                                    Text("HEIC").tag("heic")
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                                .frame(width: 200)
                                .accessibilityIdentifier("image.batchEdit.format")
                                Spacer()
                            }
                            HStack(spacing: 8) {
                                Text(String(localized: "Quality"))
                                    .font(.caption).foregroundStyle(.secondary)
                                Slider(value: $quality, in: 0.1...1)
                                Text("\(Int((quality * 100).rounded()))%")
                                    .font(.system(size: 10, design: .monospaced))
                                    .frame(width: 36, alignment: .trailing)
                            }
                            HStack(spacing: 8) {
                                Text(String(localized: "Long edge"))
                                    .font(.caption).foregroundStyle(.secondary)
                                TextField(String(localized: "auto"), text: $longEdgeText)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 80)
                                    .accessibilityIdentifier("image.batchEdit.longEdge")
                                Text(String(localized: "pixels, blank keeps original size"))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            HStack(spacing: 10) {
                                Toggle(String(localized: "Include subfolders"), isOn: $recursive)
                                    .toggleStyle(.checkbox)
                                    .controlSize(.small)
                                Toggle(String(localized: "Cutout (PNG only)"), isOn: $cutout)
                                    .toggleStyle(.checkbox)
                                    .controlSize(.small)
                                    .disabled(format != "png")
                                    .accessibilityIdentifier("image.batchEdit.cutout")
                            }
                            HStack(spacing: 8) {
                                Text(String(localized: "Adjust preset"))
                                    .font(.caption).foregroundStyle(.secondary)
                                Picker("", selection: $presetName) {
                                    Text(String(localized: "None")).tag("")
                                    ForEach(presetStore.presets) { preset in
                                        Text(preset.name).tag(preset.name)
                                    }
                                }
                                .labelsHidden()
                                .controlSize(.small)
                                .frame(maxWidth: 240)
                                Spacer()
                            }
                            // v0.9.53 I-24：命名批量预设（保存当前 Sheet 参数 / 选择套用 / 删除）。
                            HStack(spacing: 8) {
                                Text(String(localized: "Batch preset"))
                                    .font(.caption).foregroundStyle(.secondary)
                                Menu {
                                    Button(String(localized: "None")) { applyBatchPreset(nil) }
                                    if !batchPresetStore.presets.isEmpty {
                                        Divider()
                                        ForEach(batchPresetStore.presets) { preset in
                                            Button(preset.name) { applyBatchPreset(preset) }
                                        }
                                    }
                                    Divider()
                                    Button(String(localized: "Save Current as Preset…")) {
                                        promptSaveBatchPreset()
                                    }
                                    if let selected = currentBatchPreset {
                                        Button(String(format: String(localized: "Delete \"%@\"…"), selected.name),
                                               role: .destructive) {
                                            confirmDeleteBatchPreset(selected)
                                        }
                                    }
                                } label: {
                                    Text(batchPresetName.isEmpty
                                         ? String(localized: "None")
                                         : batchPresetName)
                                        .font(.system(size: 11))
                                }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                                .accessibilityIdentifier("image.batchEdit.batchPreset")
                                Spacer()
                            }
                        }
                    }
                    if let message {
                        DesireSheetNotice(kind: isError ? .error : .success, message: message)
                    }
                    Text(String(localized: "Per-image overrides and “Continue Remaining” are available from the job’s detail view after the batch starts."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Start Batch")) { start() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(folderPath.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("image.batchEdit.run")
                }
            }
        )
        .accessibilityIdentifier("image.batchEdit.sheet")
        .onChange(of: format) { _, newValue in
            if newValue != "png" { cutout = false }
        }
        .onChange(of: presetName) { _, _ in
            batchPresetAdjustJSON = nil
            batchPresetFilterRaw = nil
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folderPath = url.path
    }

    private func start() {
        let trimmedEdge = longEdgeText.trimmingCharacters(in: .whitespacesAndNewlines)
        var longEdge: Int?
        if !trimmedEdge.isEmpty {
            guard let parsed = Int(trimmedEdge), parsed >= 16, parsed <= 20000 else {
                message = String(localized: "Long edge must be between 16 and 20000 pixels.")
                isError = true
                return
            }
            longEdge = parsed
        }
        if cutout && format != "png" {
            message = String(localized: "Batch cutout writes transparent PNG — set format to png")
            isError = true
            return
        }
        let folder = URL(fileURLWithPath: (folderPath as NSString).expandingTildeInPath)
        // v0.9.53 I-24：选中批量预设且其 adjust 预设本机不存在时，用保存的内联参数。
        let adjustMissing = !presetName.isEmpty
            && ImageAdjustPresetStore.shared.preset(named: presetName) == nil
        let result = ImageBatchEditStore.shared.start(
            folder: folder, format: format, quality: quality, longEdge: longEdge,
            recursive: recursive, presetName: presetName.isEmpty ? nil : presetName,
            cutout: cutout, conversationID: nil,
            inlineAdjustJSON: adjustMissing ? batchPresetAdjustJSON : nil,
            inlineFilterRaw: adjustMissing ? batchPresetFilterRaw : nil)
        switch result {
        case .success:
            message = String(localized: "Batch edit started — progress in Jobs.")
            isError = false
        case .failure(let error):
            message = error.message
            isError = true
        }
    }

    // MARK: - Batch presets (v0.9.53 I-24)

    private var currentBatchPreset: ImageBatchEditPresetCore.BatchPreset? {
        guard !batchPresetName.isEmpty else { return nil }
        return batchPresetStore.preset(named: batchPresetName)
    }

    private func applyBatchPreset(_ preset: ImageBatchEditPresetCore.BatchPreset?) {
        guard let preset else {
            batchPresetName = ""
            batchPresetAdjustJSON = nil
            batchPresetFilterRaw = nil
            return
        }
        let op = preset.operation
        format = op.format
        quality = op.quality
        longEdgeText = op.longEdge.map { String($0) } ?? ""
        cutout = op.cutout
        recursive = preset.recursive
        presetName = op.presetName ?? ""
        batchPresetAdjustJSON = op.adjustJSON
        batchPresetFilterRaw = op.filterRaw
        batchPresetName = preset.name
        message = nil
        isError = false
    }

    private func promptSaveBatchPreset() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Save Batch Preset")
        alert.informativeText = String(localized: "Saves the current format, quality, long edge, cutout, subfolder, adjust preset and inline adjust parameters under a name.")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = String(localized: "Preset name")
        field.stringValue = batchPresetName
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        saveBatchPreset(named: name)
    }

    private func saveBatchPreset(named name: String) {
        let trimmedEdge = longEdgeText.trimmingCharacters(in: .whitespacesAndNewlines)
        var longEdge: Int?
        if !trimmedEdge.isEmpty {
            guard let parsed = Int(trimmedEdge), parsed >= 16, parsed <= 20000 else {
                message = String(localized: "Long edge must be between 16 and 20000 pixels.")
                isError = true
                return
            }
            longEdge = parsed
        }
        // 解析当前 adjust 预设参数内联进 adjustJSON（跨机自包含）。
        let resolved = presetName.isEmpty ? nil : ImageAdjustPresetStore.shared.preset(named: presetName)
        var inlineJSON = batchPresetAdjustJSON
        var inlineFilter = batchPresetFilterRaw
        if let resolved {
            if let data = try? JSONEncoder().encode(resolved.params),
               let text = String(data: data, encoding: .utf8) {
                inlineJSON = text
            }
            inlineFilter = resolved.filterRaw
        }
        let operation = ImageBatchEditManifestCore.Operation(
            format: format, quality: quality, longEdge: longEdge,
            presetName: presetName.isEmpty ? nil : presetName,
            filterRaw: inlineFilter, cutout: cutout, adjustJSON: inlineJSON)
        switch batchPresetStore.save(name: name, operation: operation, recursive: recursive) {
        case .success(let preset):
            batchPresetName = preset.name
            batchPresetAdjustJSON = preset.operation.adjustJSON
            batchPresetFilterRaw = preset.operation.filterRaw
            message = String(format: String(localized: "Saved batch preset \"%@\"."), preset.name)
            isError = false
        case .failure(let failure):
            message = failure.message
            isError = true
        }
    }

    private func confirmDeleteBatchPreset(_ preset: ImageBatchEditPresetCore.BatchPreset) {
        let alert = NSAlert()
        alert.messageText = String(format: String(localized: "Delete batch preset \"%@\"?"), preset.name)
        alert.informativeText = String(localized: "This removes the saved preset; existing jobs and files are not changed.")
        alert.addButton(withTitle: String(localized: "Delete"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        switch batchPresetStore.delete(id: preset.id) {
        case .success:
            if batchPresetName.caseInsensitiveCompare(preset.name) == .orderedSame {
                batchPresetName = ""
                batchPresetAdjustJSON = nil
                batchPresetFilterRaw = nil
            }
            message = String(format: String(localized: "Deleted batch preset \"%@\"."), preset.name)
            isError = false
        case .failure(let failure):
            message = failure.message
            isError = true
        }
    }
}
