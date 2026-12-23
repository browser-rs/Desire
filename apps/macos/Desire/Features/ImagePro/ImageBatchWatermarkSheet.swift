import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 批量水印 Sheet（v0.9.48 I-19）：本地水印预设 + 文件夹批量作业（manifest/补跑在 Jobs）。
struct ImageBatchWatermarkSheet: View {
    @ObservedObject private var store = ImageBatchWatermarkStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var folderPath = ""
    @State private var params = ImageWatermarkParams(kind: .text)
    @State private var presetName = ""
    @State private var message: String?
    @State private var isError = false
    @State private var packRequest: ImageWatermarkPresetPackRequest?
    @State private var undoAvailable = ImageWatermarkPresetPackService.undoAvailable
    @State private var showOverrides = false

    var body: some View {
        DesireSheetScaffold(
            icon: "drop",
            title: String(localized: "Batch Watermark"),
            subtitle: String(localized: "Writes watermarked copies into Watermarked/ with a manifest; source files are never changed."),
            width: 580,
            height: 620,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Per-image Overrides…")) { showOverrides = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("image.batchWatermark.overrides.open")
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
                            .accessibilityIdentifier("image.batchWatermark.folder")
                        Button(String(localized: "Choose Folder…")) { chooseFolder() }
                            .controlSize(.small)
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(String(localized: "Preset"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Picker("", selection: Binding(
                                    get: { store.presets.first(where: { $0.params == params })?.id },
                                    set: { id in
                                        if let preset = store.presets.first(where: { $0.id == id }) {
                                            params = preset.params
                                        }
                                    })) {
                                    Text(String(localized: "Custom")).tag(Optional<UUID>.none)
                                    ForEach(store.presets) { preset in
                                        Text(preset.name).tag(Optional(preset.id))
                                    }
                                }
                                .labelsHidden()
                                .controlSize(.small)
                                Spacer()
                            }
                            Picker(String(localized: "Kind"), selection: $params.kind) {
                                Text(String(localized: "Text")).tag(ImageWatermarkParams.Kind.text)
                                Text(String(localized: "Image")).tag(ImageWatermarkParams.Kind.image)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            if params.kind == .text {
                                TextField(String(localized: "Watermark text"), text: $params.text)
                                    .textFieldStyle(.roundedBorder)
                                    .accessibilityIdentifier("image.batchWatermark.text")
                            } else {
                                HStack {
                                    TextField(String(localized: "Watermark image path"), text: $params.imagePath)
                                        .textFieldStyle(.roundedBorder)
                                    Button(String(localized: "Choose…")) { chooseWatermarkImage() }
                                        .controlSize(.small)
                                }
                            }
                            HStack(spacing: 8) {
                                Text(String(localized: "Opacity"))
                                    .font(.caption).foregroundStyle(.secondary)
                                Slider(value: $params.opacity, in: 0.05...1)
                                Text("\(Int(params.opacity * 100))%")
                                    .font(.system(size: 10, design: .monospaced))
                                    .frame(width: 36, alignment: .trailing)
                            }
                            HStack(spacing: 8) {
                                Text(String(localized: "Scale"))
                                    .font(.caption).foregroundStyle(.secondary)
                                Slider(value: $params.scale, in: 0.02...0.15)
                                Text(String(format: "%.2f", params.scale))
                                    .font(.system(size: 10, design: .monospaced))
                                    .frame(width: 36, alignment: .trailing)
                            }
                            Toggle(String(localized: "Tile"), isOn: $params.tile)
                                .toggleStyle(.checkbox).controlSize(.small)
                            HStack(spacing: 6) {
                                TextField(String(localized: "Preset name"), text: $presetName)
                                    .textFieldStyle(.roundedBorder)
                                    .controlSize(.small)
                                Button(String(localized: "Save Preset")) {
                                    if let saved = store.savePreset(name: presetName, params: params) {
                                        presetName = ""
                                        message = String(format: String(localized: "Saved preset “%@”."), saved.name)
                                        isError = false
                                    } else {
                                        message = String(localized: "Enter a name and valid watermark first.")
                                        isError = true
                                    }
                                }
                                .controlSize(.small)
                                .disabled(presetName.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                            if let current = store.presets.first(where: { $0.params == params }) {
                                Button(String(localized: "Delete Preset"), role: .destructive) {
                                    store.removePreset(id: current.id)
                                }
                                .controlSize(.small)
                            }
                            HStack(spacing: 6) {
                                Button(String(localized: "Export Presets…")) { exportPresetPack() }
                                    .controlSize(.small)
                                    .disabled(store.presets.isEmpty)
                                    .accessibilityIdentifier("image.batchWatermark.presets.export")
                                Button(String(localized: "Import Presets…")) { importPresetPack() }
                                    .controlSize(.small)
                                    .accessibilityIdentifier("image.batchWatermark.presets.import")
                                if undoAvailable {
                                    Button(String(localized: "Undo Import")) { undoPresetPack() }
                                        .controlSize(.small)
                                        .accessibilityIdentifier("image.batchWatermark.presets.undo")
                                }
                                Spacer()
                            }
                        }
                    }
                    if let message {
                        DesireSheetNotice(kind: isError ? .error : .success, message: message)
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Start Batch")) { start() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(folderPath.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("image.batchWatermark.run")
                }
            }
        )
        .accessibilityIdentifier("image.batchWatermark.sheet")
        .sheet(item: $packRequest) { request in
            ImageWatermarkPresetPackSheet(packURL: request.url) { summary in
                message = summary
                isError = false
                undoAvailable = ImageWatermarkPresetPackService.undoAvailable
            }
        }
        .sheet(isPresented: $showOverrides) {
            ImageBatchWatermarkOverridesSheet()
        }
    }

    private func exportPresetPack() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose Destination Folder")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        switch ImageWatermarkPresetPackService.export(toParent: url.path) {
        case .success(let receipt):
            message = String(format: String(localized: "Exported %lld preset(s) to %@"),
                             Int64(receipt.presetCount), receipt.url.lastPathComponent)
            isError = false
        case .failure(let failure):
            message = failure.message
            isError = true
        }
    }

    private func importPresetPack() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose Watermark Preset Pack")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        packRequest = ImageWatermarkPresetPackRequest(url: url)
    }

    private func undoPresetPack() {
        switch ImageWatermarkPresetPackService.undoLastApply() {
        case .success(let receipt):
            undoAvailable = ImageWatermarkPresetPackService.undoAvailable
            message = String(format: String(localized: "Restored %lld preset(s)."), Int64(receipt.restoredCount))
            isError = false
        case .failure(let failure):
            message = failure.message
            isError = true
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

    private func chooseWatermarkImage() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png, .jpeg, .tiff]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        params.imagePath = url.path
    }

    private func start() {
        let folder = URL(fileURLWithPath: (folderPath as NSString).expandingTildeInPath)
        switch store.start(folder: folder, params: params, conversationID: nil) {
        case .success:
            message = String(localized: "Batch watermark started — progress in Jobs.")
            isError = false
        case .failure(let error):
            message = error.errorDescription
            isError = true
        }
    }
}
