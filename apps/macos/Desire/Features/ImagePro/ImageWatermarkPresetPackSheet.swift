import SwiftUI

struct ImageWatermarkPresetPackRequest: Identifiable {
    let id = UUID()
    let url: URL
}

/// 批量水印预设包导入预览 Sheet（v0.9.49 I-20）。
struct ImageWatermarkPresetPackSheet: View {
    let packURL: URL
    var onApplied: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var preview: ImageWatermarkPresetPackService.Preview?
    @State private var policy: ImageWatermarkPresetPackCore.ConflictPolicy = .rename
    @State private var confirmReplace = false
    @State private var errorText: String?
    @State private var busy = false

    var body: some View {
        DesireSheetScaffold(
            icon: "shippingbox",
            title: String(localized: "Import Watermark Presets"),
            subtitle: packURL.lastPathComponent,
            width: 660,
            height: 620,
            actions: {
                Button(String(localized: "Cancel")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                    if let preview {
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Text(String(format: String(localized: "%lld preset(s) · %lld image asset(s)"),
                                                Int64(preview.presetCount), Int64(preview.assetCount)))
                                        .font(.system(size: 11.5, weight: .medium))
                                    Spacer()
                                    Text(String(localized: "Conflicts"))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                    Picker("", selection: $policy) {
                                        Text(String(localized: "Rename")).tag(ImageWatermarkPresetPackCore.ConflictPolicy.rename)
                                        Text(String(localized: "Skip")).tag(ImageWatermarkPresetPackCore.ConflictPolicy.skip)
                                        Text(String(localized: "Replace")).tag(ImageWatermarkPresetPackCore.ConflictPolicy.replace)
                                    }
                                    .labelsHidden()
                                    .frame(width: 130)
                                    .onChange(of: policy) { _, newValue in
                                        refresh(policy: newValue)
                                    }
                                    .accessibilityIdentifier("image.watermarkPack.policy")
                                }
                                Text(String(format: String(localized: "Resulting presets: %lld of 30 max · new %lld · renamed %lld · replaced %lld · skipped %lld"),
                                            Int64(preview.resultingCount),
                                            Int64(preview.counts["add"] ?? 0), Int64(preview.counts["rename"] ?? 0),
                                            Int64(preview.counts["replace"] ?? 0), Int64(preview.counts["skip"] ?? 0)))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 5) {
                                ForEach(Array(preview.items.enumerated()), id: \.offset) { _, item in
                                    HStack(spacing: 6) {
                                        Text(actionBadge(item.action))
                                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(actionColor(item.action))
                                            .frame(width: 70, alignment: .leading)
                                        Text(item.name)
                                            .font(.system(size: 11))
                                            .lineLimit(1)
                                        if item.finalName != item.name {
                                            Text("→ " + item.finalName)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        if item.assetSHA != nil {
                                            Image(systemName: "photo")
                                                .font(.system(size: 9))
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.secondary.opacity(0.06)))
                                }
                            }
                        }
                        .frame(maxHeight: 240)
                        if preview.requiresConfirmReplace {
                            Toggle(String(format: String(localized: "I understand %lld existing preset(s) will be replaced."),
                                          Int64(preview.counts["replace"] ?? 0)), isOn: $confirmReplace)
                                .toggleStyle(.checkbox)
                                .controlSize(.small)
                                .accessibilityIdentifier("image.watermarkPack.confirmReplace")
                        }
                    } else if !busy {
                        Text(String(localized: "No preview available."))
                            .font(.system(size: 11)).foregroundStyle(.tertiary)
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Apply")) { applyPreview() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(busy || preview == nil || ((preview?.requiresConfirmReplace ?? false) && !confirmReplace))
                        .accessibilityIdentifier("image.watermarkPack.apply")
                }
            }
        )
        .accessibilityIdentifier("image.watermarkPack.sheet")
        .onAppear { refresh(policy: policy) }
    }

    private func refresh(policy newPolicy: ImageWatermarkPresetPackCore.ConflictPolicy) {
        busy = true
        errorText = nil
        confirmReplace = false
        switch ImageWatermarkPresetPackService.preview(packURL: packURL, policy: newPolicy) {
        case .success(let p): preview = p
        case .failure(let failure):
            preview = nil
            errorText = failure.message
        }
        busy = false
    }

    private func applyPreview() {
        guard let preview else { return }
        busy = true
        errorText = nil
        let result = ImageWatermarkPresetPackService.apply(
            planID: preview.planID, planHash: preview.planHash, confirmReplace: confirmReplace)
        busy = false
        switch result {
        case .success(let receipt):
            let summary = String(format: String(localized: "Imported watermark presets: %lld total (new %lld, renamed %lld, replaced %lld, skipped %lld)."),
                                 Int64(receipt.presetCount),
                                 Int64(receipt.preview.counts["add"] ?? 0),
                                 Int64(receipt.preview.counts["rename"] ?? 0),
                                 Int64(receipt.preview.counts["replace"] ?? 0),
                                 Int64(receipt.preview.counts["skip"] ?? 0))
            onApplied(summary)
            dismiss()
        case .failure(let failure):
            errorText = failure.message
        }
    }

    private func actionBadge(_ action: String) -> String {
        switch action {
        case "add": return String(localized: "NEW")
        case "rename": return String(localized: "RENAME")
        case "replace": return String(localized: "REPLACE")
        default: return String(localized: "SKIP")
        }
    }

    private func actionColor(_ action: String) -> Color {
        switch action {
        case "add": return .green
        case "replace": return .orange
        case "skip": return .secondary
        default: return .primary
        }
    }
}
