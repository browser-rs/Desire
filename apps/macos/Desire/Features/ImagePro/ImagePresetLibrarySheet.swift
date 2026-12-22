import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// ImagePro 统一预设迁移包 Sheet（v0.9.50 I-21 / schema v2）：
/// 导出/导入 adjust/export/text/brush/watermark 五类与受管图片资产；兼容 v1 两类旧包。
struct ImagePresetLibrarySheet: View {
    @ObservedObject private var adjustStore = ImageAdjustPresetStore.shared
    @ObservedObject private var exportStore = ImageExportPresetStore.shared
    @ObservedObject private var textStore = ImageTextPresetStore.shared
    @ObservedObject private var brushStore = ImageBrushPresetStore.shared
    @ObservedObject private var watermarkStore = ImageBatchWatermarkStore.shared

    @State private var preview: ImagePresetPackV2Service.Preview?
    @State private var policy: ImagePresetPackV2Core.ConflictPolicy = .rename
    @State private var message: String?
    @State private var messageIsError = false
    @State private var showReplaceConfirm = false
    @State private var undoAvailable = false

    var body: some View {
        DesireSheetScaffold(
            icon: "square.stack.3d.up",
            title: String(localized: "Preset Pack Library"),
            subtitle: String(localized: "One v2 pack carries all preset types and managed watermark images; legacy v1 packs remain importable."),
            width: 760,
            height: 640,
            closeTitle: String(localized: "Close"),
            showsFooter: false,
            scrollsContent: false,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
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
                }
            },
            footer: { EmptyView() })
        .accessibilityIdentifier("image.presetLibrary.sheet")
        .onChange(of: policy) { _, _ in refreshPreview() }
        .alert(String(localized: "Replace existing presets?"), isPresented: $showReplaceConfirm) {
            Button(String(localized: "Replace Presets"), role: .destructive) {
                applyPreview(confirm: true)
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Same-name presets are overwritten in place and keep their existing IDs. Built-in brushes are never modified."))
        }
    }

    private var countsRow: some View {
        HStack(spacing: 10) {
            countChip(String(localized: "Adjust"), adjustStore.presets.count,
                      identifier: "image.presetLibrary.count.adjust")
            countChip(String(localized: "Export"), exportStore.presets.count,
                      identifier: "image.presetLibrary.count.export")
            countChip(String(localized: "Text"), textStore.presets.count,
                      identifier: "image.presetLibrary.count.text")
            countChip(String(localized: "Brush"), brushStore.presets.count,
                      identifier: "image.presetLibrary.count.brush")
            countChip(String(localized: "Watermark"), watermarkStore.presets.count,
                      identifier: "image.presetLibrary.count.watermark")
            Spacer()
        }
    }

    private func countChip(_ title: String, _ count: Int, identifier: String) -> some View {
        Text("\(title): \(count)")
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
            .accessibilityIdentifier(identifier)
    }

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Export v2 Pack"))
                .font(.system(size: 12, weight: .semibold))
            Text(String(localized: "Includes adjust, export, text, brush and watermark presets plus managed watermark images. Existing folders are never overwritten."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(String(localized: "Export Pack…")) { exportPack() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityIdentifier("image.presetLibrary.export")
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
            if let preview {
                Text(preview.sourcePath)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                previewView(preview)
            } else {
                Text(String(localized: "No pack selected. Choose a v2 folder, v1 watermark folder, or legacy v1 JSON file."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("image.presetLibrary.importPreview")
            }
            HStack(spacing: 8) {
                Text(String(localized: "Conflict Policy"))
                    .font(.caption)
                Picker("", selection: $policy) {
                    Text(String(localized: "Rename conflicts")).tag(ImagePresetPackV2Core.ConflictPolicy.rename)
                    Text(String(localized: "Skip conflicts")).tag(ImagePresetPackV2Core.ConflictPolicy.skip)
                    Text(String(localized: "Replace conflicts")).tag(ImagePresetPackV2Core.ConflictPolicy.replace)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .accessibilityIdentifier("image.presetLibrary.policy")
                Spacer()
                if undoAvailable {
                    Button(String(localized: "Undo")) { undoImport() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("image.presetLibrary.undo")
                }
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

    private func previewView(_ model: ImagePresetPackV2Service.Preview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(format: String(localized: "Source %@ · %lld adjust · %lld export · %lld text · %lld brush · %lld watermark · %lld asset(s)"),
                        model.sourceSchema,
                        Int64(model.counts.adjust), Int64(model.counts.export), Int64(model.counts.text),
                        Int64(model.counts.brush), Int64(model.counts.watermark), Int64(model.assetCount)))
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("image.presetLibrary.importPreview")
            Text(String(format: String(localized: "Resulting total: %lld / 380 · %lld invalid item(s)"),
                        Int64(model.resultingCounts.total),
                        Int64(model.issues.count)))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(model.items.enumerated()), id: \.offset) { _, item in
                        HStack(spacing: 6) {
                            Text(item.action.uppercased())
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundStyle(item.action == "skip"
                                                 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                                .frame(width: 52, alignment: .leading)
                            Text(item.section)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .frame(width: 66, alignment: .leading)
                            Text(item.name)
                                .font(.system(size: 11))
                                .lineLimit(1)
                            if item.finalName != item.name {
                                Text("→ \(item.finalName)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.04)))
                    }
                    ForEach(Array(model.issues.enumerated()), id: \.offset) { _, issue in
                        HStack(spacing: 6) {
                            Text(String(localized: "INVALID"))
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.orange)
                                .frame(width: 52, alignment: .leading)
                            Text(issue.section)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .frame(width: 66, alignment: .leading)
                            Text(issue.name)
                                .font(.system(size: 11))
                                .lineLimit(1)
                            Text(issue.reason)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                    }
                }
            }
            .frame(maxHeight: 260)
        }
    }

    private func exportPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Export Here")
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        switch ImagePresetPackV2Service.export(parent: parent.path) {
        case .failure(let failure):
            message = failure.message
            messageIsError = true
        case .success(let payload):
            let counts = payload["counts"] as? [String: Int] ?? [:]
            message = String(format: String(localized: "Exported v2 preset pack: %@ · %lld preset(s) · %lld asset(s)"),
                             payload["path"] as? String ?? "",
                             Int64(counts["total"] ?? 0), Int64(payload["assetCount"] as? Int ?? 0))
            messageIsError = false
        }
    }

    private func choosePack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        switch ImagePresetPackV2Service.preview(path: url.path, policyRaw: policy.rawValue) {
        case .failure(let failure):
            preview = nil
            message = failure.message
            messageIsError = true
        case .success(let value):
            preview = value
            message = nil
        }
    }

    private func refreshPreview() {
        guard let current = preview else { return }
        switch ImagePresetPackV2Service.preview(path: current.sourcePath, policyRaw: policy.rawValue) {
        case .failure(let failure):
            preview = nil
            message = failure.message
            messageIsError = true
        case .success(let value):
            preview = value
        }
    }

    private func requestApply() {
        guard let preview else { return }
        if preview.requiresConfirmReplace && policy == .replace {
            showReplaceConfirm = true
        } else {
            applyPreview(confirm: false)
        }
    }

    private func applyPreview(confirm: Bool) {
        guard let preview else { return }
        switch ImagePresetPackV2Service.apply(planID: preview.planID, planHash: preview.planHash,
                                             confirmReplace: confirm) {
        case .failure(let failure):
            message = failure.message
            messageIsError = true
        case .success(let result):
            message = String(format: String(localized: "Applied preset pack: %lld updated · %lld skipped; one-step Undo available."),
                             Int64(result.appliedCount), Int64(result.skippedCount))
            messageIsError = false
            undoAvailable = result.undoAvailable
            self.preview = nil
        }
    }

    private func undoImport() {
        switch ImagePresetPackV2Service.undo() {
        case .failure(let failure):
            message = failure.message
            messageIsError = true
        case .success(let result):
            undoAvailable = false
            message = String(format: String(localized: "Undid import: restored %lld preset(s), removed %lld new asset(s)."),
                             Int64(result.restored), Int64(result.removedAssets))
            messageIsError = false
        }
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
