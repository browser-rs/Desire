import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// ImagePro 统一预设迁移包 Sheet（v0.9.40 I-11）：导出四类预设、预览冲突/无效条目、
/// 按 rename/skip/replace 策略应用。只写四个预设 Store，不改当前文档/图层。
struct ImagePresetLibrarySheet: View {
    @ObservedObject private var adjustStore = ImageAdjustPresetStore.shared
    @ObservedObject private var exportStore = ImageExportPresetStore.shared
    @ObservedObject private var textStore = ImageTextPresetStore.shared
    @ObservedObject private var brushStore = ImageBrushPresetStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var exportAdjust = true
    @State private var exportExport = true
    @State private var exportText = true
    @State private var exportBrush = true
    @State private var packPath: String?
    @State private var preview: PreviewModel?
    @State private var policy: ImagePresetPackCore.ConflictPolicy = .rename
    @State private var message: String?
    @State private var messageIsError = false
    @State private var showReplaceConfirm = false

    private struct PreviewModel: Equatable {
        var packHash: String
        var counts: [String: Int]
        var validBySection: [String: Int]
        var invalid: [IssueRow]
        var conflicts: [ConflictRow]
        var normalized: Int
        var sectionsPresent: [String]
    }

    private struct IssueRow: Equatable {
        var section: String
        var index: Int
        var name: String
        var reason: String
    }

    private struct ConflictRow: Equatable {
        var section: String
        var name: String
        var existingName: String
        var action: String
        var finalName: String
    }

    private var selectedSections: [String] {
        var result: [String] = []
        if exportAdjust { result.append("adjust") }
        if exportExport { result.append("export") }
        if exportText { result.append("text") }
        if exportBrush { result.append("brush") }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            countsRow
            Divider()
            HStack(alignment: .top, spacing: 16) {
                exportSection
                Divider()
                importSection
            }
            .frame(maxHeight: .infinity, alignment: .top)
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(messageIsError ? Color.red : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("image.presetLibrary.message")
            }
            HStack {
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 760, height: 640)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("image.presetLibrary.sheet")
        .onChange(of: policy) { _, _ in refreshPreview() }
        .alert(String(localized: "Replace existing presets?"), isPresented: $showReplaceConfirm) {
            Button(String(localized: "Replace Presets"), role: .destructive) {
                performApply(confirm: true)
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Same-name presets are overwritten in place and keep their existing IDs. Built-in brushes are never modified."))
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up")
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Preset Pack Library"))
                    .font(.headline)
                Text(String(localized: "Packages contain preset values only; no images, layers or document content."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var countsRow: some View {
        HStack(spacing: 14) {
            countChip(String(localized: "Adjust"), adjustStore.presets.count,
                      identifier: "image.presetLibrary.count.adjust")
            countChip(String(localized: "Export"), exportStore.presets.count,
                      identifier: "image.presetLibrary.count.export")
            countChip(String(localized: "Text"), textStore.presets.count,
                      identifier: "image.presetLibrary.count.text")
            countChip(String(localized: "Brush"), brushStore.presets.count,
                      identifier: "image.presetLibrary.count.brush")
            Spacer()
        }
    }

    private func countChip(_ title: String, _ count: Int, identifier: String) -> some View {
        Text("\(title): \(count)")
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
            .accessibilityIdentifier(identifier)
    }

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Presets to Export"))
                .font(.system(size: 12, weight: .semibold))
            VStack(alignment: .leading, spacing: 6) {
                Toggle(String(localized: "Adjust"), isOn: $exportAdjust)
                Toggle(String(localized: "Export"), isOn: $exportExport)
                Toggle(String(localized: "Text"), isOn: $exportText)
                Toggle(String(localized: "Brush"), isOn: $exportBrush)
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)
            Button(String(localized: "Export Pack…")) { exportPack() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(selectedSections.isEmpty)
                .accessibilityIdentifier("image.presetLibrary.export")
            Text(String(localized: "Choose which preset types to include. Existing files are never overwritten without confirmation."))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .frame(width: 220, alignment: .leading)
    }

    private var importSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(String(localized: "Import Pack"))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(String(localized: "Choose Pack…")) { choosePack() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("image.presetLibrary.choose")
            }
            if let packPath {
                Text(packPath)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if let preview {
                previewView(preview)
            } else {
                Text(String(localized: "No pack selected."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("image.presetLibrary.importPreview")
            }
            HStack(spacing: 8) {
                Text(String(localized: "Conflict Policy"))
                    .font(.caption)
                Picker("", selection: $policy) {
                    Text(String(localized: "Rename conflicts")).tag(ImagePresetPackCore.ConflictPolicy.rename)
                    Text(String(localized: "Skip conflicts")).tag(ImagePresetPackCore.ConflictPolicy.skip)
                    Text(String(localized: "Replace conflicts")).tag(ImagePresetPackCore.ConflictPolicy.replace)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .accessibilityIdentifier("image.presetLibrary.policy")
                Spacer()
                Button(String(localized: "Apply Import")) { requestApply() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(preview == nil)
                    .accessibilityIdentifier("image.presetLibrary.apply")
            }
            if policy == .replace && preview != nil {
                Label(String(localized: "Replacing existing presets requires confirmation."),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func previewView(_ model: PreviewModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(format: String(localized: "%lld valid · %lld conflict · %lld invalid · %lld normalized"),
                        Int64(model.counts["valid"] ?? 0),
                        Int64(model.counts["conflict"] ?? 0),
                        Int64(model.counts["invalid"] ?? 0),
                        Int64(model.normalized)))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .accessibilityIdentifier("image.presetLibrary.importPreview")
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if !model.conflicts.isEmpty {
                        Text(String(localized: "Conflicts"))
                            .font(.system(size: 10.5, weight: .semibold))
                        ForEach(Array(model.conflicts.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 6) {
                                Text(row.section)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .leading)
                                Text(row.name)
                                    .font(.system(size: 10.5))
                                    .lineLimit(1)
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.tertiary)
                                Text(row.action == "skip" ? String(localized: "Skip conflicts")
                                     : (row.finalName.isEmpty ? row.name : row.finalName))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(row.action == "replace" ? Color.orange : Color.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    if !model.invalid.isEmpty {
                        Text(String(localized: "Invalid Items"))
                            .font(.system(size: 10.5, weight: .semibold))
                        ForEach(Array(model.invalid.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 6) {
                                Text(row.section)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .leading)
                                Text(row.name.isEmpty ? "#\(row.index)" : row.name)
                                    .font(.system(size: 10.5))
                                    .lineLimit(1)
                                Spacer()
                                Text(row.reason)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                    if model.conflicts.isEmpty && model.invalid.isEmpty {
                        Text(String(localized: "No conflicts or invalid items."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Actions

    private func exportPack() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.json]
        panel.nameFieldStringValue = "desire-image-presets.json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let existed = FileManager.default.fileExists(atPath: url.path)
        let result = ImagePresetPackService.export(
            path: url.path, sections: selectedSections, overwrite: existed)
        handle(result)
        if result["ok"] as? Bool == true {
            let counts = result["counts"] as? [String: Int] ?? [:]
            let bytes = result["bytes"] as? Int ?? 0
            let hash = (result["packHash"] as? String ?? "").prefix(12)
            message = String(format: String(localized: "Exported %lld presets (%lld bytes) · %@"),
                             Int64(counts["total"] ?? 0), Int64(bytes), String(hash))
        }
    }

    private func choosePack() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        packPath = url.path
        refreshPreview()
    }

    private func refreshPreview() {
        guard let packPath else { return }
        let result = ImagePresetPackService.preview(
            path: packPath, conflictPolicy: policy.rawValue)
        guard result["ok"] as? Bool == true else {
            preview = nil
            handle(result)
            return
        }
        message = nil
        messageIsError = false
        let invalidRaw = result["invalid"] as? [[String: Any]] ?? []
        let conflictRaw = result["conflicts"] as? [[String: Any]] ?? []
        preview = PreviewModel(
            packHash: result["packHash"] as? String ?? "",
            counts: result["counts"] as? [String: Int] ?? [:],
            validBySection: result["valid"] as? [String: Int] ?? [:],
            invalid: invalidRaw.map {
                IssueRow(section: $0["section"] as? String ?? "",
                         index: $0["index"] as? Int ?? 0,
                         name: $0["name"] as? String ?? "",
                         reason: $0["reason"] as? String ?? "")
            },
            conflicts: conflictRaw.map {
                ConflictRow(section: $0["section"] as? String ?? "",
                            name: $0["name"] as? String ?? "",
                            existingName: $0["existingName"] as? String ?? "",
                            action: $0["action"] as? String ?? "",
                            finalName: $0["finalName"] as? String ?? "")
            },
            normalized: result["normalizedCount"] as? Int ?? 0,
            sectionsPresent: result["sectionsPresent"] as? [String] ?? [])
    }

    private func requestApply() {
        guard preview != nil, packPath != nil else { return }
        if policy == .replace {
            showReplaceConfirm = true
        } else {
            performApply(confirm: false)
        }
    }

    private func performApply(confirm: Bool) {
        guard let packPath, let preview else { return }
        let result = ImagePresetPackService.apply(
            path: packPath, conflictPolicy: policy.rawValue, confirm: confirm,
            expectedSHA256: preview.packHash)
        guard result["ok"] as? Bool == true else {
            handle(result)
            return
        }
        messageIsError = false
        let applied = result["applied"] as? [String: [String: Int]] ?? [:]
        let added = applied.values.reduce(0) { $0 + ($1["added"] ?? 0) }
        let replaced = applied.values.reduce(0) { $0 + ($1["replaced"] ?? 0) }
        let skipped = applied.values.reduce(0) { $0 + ($1["skipped"] ?? 0) }
        message = String(format: String(localized: "Imported: %lld added · %lld replaced · %lld skipped"),
                         Int64(added), Int64(replaced), Int64(skipped))
        refreshPreview()
    }

    private func handle(_ payload: [String: Any]) {
        guard payload["ok"] as? Bool != true else { return }
        let code = payload["code"] as? String ?? "failed"
        message = ImagePresetPackService.message(for: code)
        messageIsError = true
    }
}

/// 离屏夹具：固定四类计数 + rename 冲突/无效预览（不读写用户 Store 或磁盘）。
struct ImagePresetPackFixtureView: View {
    private let counts: [(String, Int)] = [
        ("Adjust", 6), ("Export", 4), ("Text", 5), ("Brush", 3),
    ]
    private let conflicts: [(String, String, String)] = [
        ("adjust", "Portrait Warm", "Portrait Warm (Imported)"),
        ("export", "Web Small", "Web Small (Imported)"),
        ("text", "Caption Bold", "Caption Bold (Imported)"),
        ("brush", "Soft Ink", "Soft Ink (Imported)"),
    ]
    private let invalid: [(String, String, String)] = [
        ("export", "Legacy Format", "invalid-value"),
        ("brush", "Soft Round", "reserved-name"),
        ("text", "Duplicate Caption", "duplicate-name"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Preset Pack Library"))
                        .font(.headline)
                    Text(String(localized: "Packages contain preset values only; no images, layers or document content."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack(spacing: 14) {
                ForEach(Array(counts.enumerated()), id: \.offset) { _, pair in
                    Text("\(pair.0): \(pair.1)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                }
                Spacer()
            }
            Divider()
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Presets to Export"))
                        .font(.system(size: 12, weight: .semibold))
                    ForEach(Array([("Adjust", true), ("Export", true), ("Text", true), ("Brush", false)].enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 6) {
                            Image(systemName: row.1 ? "checkmark.square.fill" : "square")
                                .font(.system(size: 11))
                                .foregroundStyle(row.1 ? Color.primary : Color.secondary)
                            Text(row.0)
                                .font(.system(size: 11))
                        }
                    }
                    Button(String(localized: "Export Pack…")) {}
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(true)
                    Text(String(localized: "Choose which preset types to include. Existing files are never overwritten without confirmation."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .frame(width: 220, alignment: .leading)
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(String(localized: "Import Pack"))
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Button(String(localized: "Choose Pack…")) {}
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(true)
                    }
                    Text("/tmp/desire-image-presets.json")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(String(format: String(localized: "%lld valid · %lld conflict · %lld invalid · %lld normalized"),
                                Int64(18), Int64(4), Int64(3), Int64(2)))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(localized: "Conflicts"))
                                .font(.system(size: 10.5, weight: .semibold))
                            ForEach(Array(conflicts.enumerated()), id: \.offset) { _, row in
                                HStack(spacing: 6) {
                                    Text(row.0)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 44, alignment: .leading)
                                    Text(row.1)
                                        .font(.system(size: 10.5))
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 8))
                                        .foregroundStyle(.tertiary)
                                    Text(row.2)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Text(String(localized: "Invalid Items"))
                                .font(.system(size: 10.5, weight: .semibold))
                            ForEach(Array(invalid.enumerated()), id: \.offset) { _, row in
                                HStack(spacing: 6) {
                                    Text(row.0)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 44, alignment: .leading)
                                    Text(row.1)
                                        .font(.system(size: 10.5))
                                    Spacer()
                                    Text(row.2)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.red)
                                }
                            }
                        }
                        .padding(4)
                    }
                    HStack(spacing: 8) {
                        Text(String(localized: "Conflict Policy"))
                            .font(.caption)
                        Text(String(localized: "Rename conflicts"))
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                        Spacer()
                        Button(String(localized: "Apply Import")) {}
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(true)
                    }
                }
            }
            HStack {
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("image.presetLibrary.sheet")
    }
}
