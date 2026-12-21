import AppKit
import SwiftUI

/// 导出预设包导出/导入 Sheet（v0.9.44 V-16）。
/// 导出：选父目录 → 新建 `VideoPresetPack-<UTC>/`（不覆盖）；导入：选目录 →
/// 只读校验与冲突预览（rename/skip/replace，replace 需确认）→ 原子应用。
struct VideoExportPresetPackSheet: View {
    enum Mode: String, Identifiable, Sendable {
        case export
        case importPack = "import"

        var id: String { rawValue }
    }

    let mode: Mode
    @ObservedObject private var store = VideoExportPresetStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var exportDirectory = ""
    @State private var exportReceipt: VideoExportPresetPackageService.ExportReceipt?
    @State private var exportError: String?
    @State private var exportBusy = false

    @State private var importState = VideoExportPresetPackImportViewState()
    @State private var policy: VideoExportPresetPackageCore.ConflictPolicy = .rename
    @State private var confirmReplace = false

    init(mode: Mode) {
        self.mode = mode
    }

    var body: some View {
        Group {
            switch mode {
            case .export:
                VideoExportPresetPackExportContent(
                    presetNames: store.presets.map(\.name),
                    directory: exportDirectory,
                    receipt: exportReceipt,
                    busy: exportBusy,
                    errorText: exportError,
                    actions: VideoExportPresetPackActions(
                        pick: pickExportDirectory,
                        export: runExport,
                        close: { dismiss() }))
            case .importPack:
                VideoExportPresetPackImportContent(
                    state: $importState,
                    policy: $policy,
                    confirmReplace: $confirmReplace,
                    actions: VideoExportPresetPackActions(
                        pick: pickImportDirectory,
                        preview: { runPreview() },
                        verify: runVerify,
                        apply: runApply,
                        close: { dismiss() }))
            }
        }
        .frame(width: 720, height: 620)
        .accessibilityIdentifier("video.presets.pack.sheet")
        .onChange(of: policy) { _, _ in
            confirmReplace = false
            if !importState.path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                runPreview(clearResult: true)
            }
        }
    }

    // MARK: - Export

    private func pickExportDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exportDirectory = url.path
        exportReceipt = nil
        exportError = nil
    }

    private func runExport() {
        guard !exportBusy else { return }
        let directory = exportDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !directory.isEmpty else {
            exportError = String(localized: "Choose a destination folder first.")
            return
        }
        exportBusy = true
        exportError = nil
        exportReceipt = nil
        switch VideoExportPresetPackageService.export(directory: directory) {
        case .failure(let failure):
            exportError = VideoExportPresetPackageService.message(for: failure.rawValue)
        case .success(let receipt):
            exportReceipt = receipt
        }
        exportBusy = false
    }

    // MARK: - Import

    private func pickImportDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importState.path = url.path
        importState.resultText = nil
        runPreview(clearResult: true)
    }

    private func runPreview(clearResult: Bool = true) {
        let path = importState.path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            importState.plan = nil
            importState.verified = false
            importState.errorText = String(localized: "Choose a preset pack folder first.")
            return
        }
        guard !importState.busy else { return }
        importState.busy = true
        importState.errorText = nil
        if clearResult { importState.resultText = nil }
        switch VideoExportPresetPackageService.preview(path: path, policy: policy) {
        case .failure(let failure):
            importState.plan = nil
            importState.verified = false
            importState.warnings = []
            importState.errorText = VideoExportPresetPackageService.message(for: failure.rawValue)
        case .success(let outcome):
            importState.path = outcome.path
            importState.plan = outcome.plan
            importState.packHash = outcome.packHash
            importState.verified = outcome.verified
            importState.warnings = outcome.warnings
            importState.bytes = outcome.bytes
        }
        importState.busy = false
    }

    private func runVerify() {
        let path = importState.path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            importState.errorText = String(localized: "Choose a preset pack folder first.")
            return
        }
        guard !importState.busy else { return }
        importState.busy = true
        importState.errorText = nil
        importState.resultText = nil
        let response = VideoExportPresetPackageService.verify(path: path)
        importState.busy = false
        if (response["ok"] as? Bool) == true {
            let warnings = (response["warnings"] as? [String]) ?? []
            importState.verified = true
            importState.warnings = warnings
            importState.resultText = warnings.isEmpty
                ? String(localized: "Preset pack verified.")
                : String(format: String(localized: "Preset pack verified with %lld warning(s)."),
                         Int64(warnings.count))
        } else {
            let code = (response["code"] as? String) ?? "verification-failed"
            importState.verified = false
            importState.errorText = VideoExportPresetPackageService.message(for: code)
        }
    }

    private func runApply() {
        guard importState.plan != nil, !importState.busy else { return }
        let path = importState.path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return }
        if policy == .replace && !confirmReplace {
            importState.errorText = VideoExportPresetPackageService.message(for: "confirm-required")
            return
        }
        importState.busy = true
        importState.errorText = nil
        importState.resultText = nil
        let expected = importState.packHash
        switch VideoExportPresetPackageService.apply(
            path: path, policy: policy, confirmReplace: confirmReplace,
            expectedPackHash: expected.isEmpty ? nil : expected) {
        case .failure(let failure):
            importState.errorText = VideoExportPresetPackageService.message(for: failure.rawValue)
        case .success(let receipt):
            importState.resultText = applySummary(receipt)
        }
        importState.busy = false
        if importState.errorText == nil {
            runPreview(clearResult: false)
        }
    }

    private func applySummary(_ receipt: VideoExportPresetPackageService.ApplyReceipt) -> String {
        String(format: String(localized: "Applied: %lld added, %lld renamed, %lld replaced, %lld skipped. Total presets: %lld."),
               Int64(receipt.addedNames.count), Int64(receipt.renamedNames.count),
               Int64(receipt.replacedNames.count), Int64(receipt.skippedNames.count),
               Int64(receipt.countsAfter))
    }
}

/// 导出预设包 Sheet 的回调集合。
struct VideoExportPresetPackActions {
    var pick: () -> Void = {}
    var preview: () -> Void = {}
    var verify: () -> Void = {}
    var apply: () -> Void = {}
    var export: () -> Void = {}
    var close: () -> Void = {}
}

/// 导入 Sheet 的界面状态（Fixture 可注入固定值）。
struct VideoExportPresetPackImportViewState: Equatable {
    var path: String = ""
    var plan: VideoExportPresetPackageCore.Plan?
    var packHash: String = ""
    var verified: Bool = false
    var warnings: [String] = []
    var bytes: Int = 0
    var errorText: String?
    var resultText: String?
    var busy: Bool = false
}

private func videoPresetPackByteText(_ bytes: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
}

// MARK: - Export content

struct VideoExportPresetPackExportContent: View {
    let presetNames: [String]
    let directory: String
    let receipt: VideoExportPresetPackageService.ExportReceipt?
    let busy: Bool
    let errorText: String?
    let actions: VideoExportPresetPackActions

    var body: some View {
        DesireSheetScaffold(
            icon: "shippingbox.and.arrow.up",
            title: String(localized: "Export Preset Pack"),
            subtitle: String(localized: "Creates a new folder with presets.json and manifest.json. Existing folders and presets are never modified."),
            width: 720,
            height: 620,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close"), action: actions.close)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("video.presets.pack.export.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    Text(String(format: String(localized: "%lld preset(s) will be exported."),
                                Int64(presetNames.count)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(presetNames.enumerated()), id: \.offset) { _, name in
                                Text(verbatim: name)
                                    .font(.system(size: 11, design: .monospaced))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                    }
                    .frame(maxHeight: 240)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                    .accessibilityIdentifier("video.presets.pack.export.presets")

                    HStack(spacing: 8) {
                        Text(directory.isEmpty
                             ? String(localized: "No folder selected")
                             : directory)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("video.presets.pack.export.path")
                        Spacer(minLength: 8)
                        Button(String(localized: "Choose Folder…"), action: actions.pick)
                            .disabled(busy)
                            .accessibilityIdentifier("video.presets.pack.export.pick")
                    }
                    if let errorText {
                        Text(errorText)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("video.presets.pack.export.error")
                    }
                    if let receipt {
                        VStack(alignment: .leading, spacing: 3) {
                            Label(String(localized: "Preset pack exported."), systemImage: "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.green)
                            Text(receipt.path)
                                .font(.system(size: 10.5, design: .monospaced))
                                .textSelection(.enabled)
                            Text(String(format: String(localized: "%lld preset(s) · %@ · SHA-256 %@"),
                                        Int64(receipt.count),
                                        videoPresetPackByteText(receipt.bytes),
                                        String(receipt.sha256.prefix(16))))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityIdentifier("video.presets.pack.export.result")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    if busy { ProgressView().controlSize(.small) }
                    Spacer()
                    Button(String(localized: "Export Preset Pack"), action: actions.export)
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || directory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("video.presets.pack.export.export")
                }
            }
        )
        .accessibilityIdentifier("video.presets.pack.export.sheet")
    }

}

// MARK: - Import content

struct VideoExportPresetPackImportContent: View {
    @Binding var state: VideoExportPresetPackImportViewState
    @Binding var policy: VideoExportPresetPackageCore.ConflictPolicy
    @Binding var confirmReplace: Bool
    let actions: VideoExportPresetPackActions

    private var trimmedPath: String {
        state.path.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "shippingbox.and.arrow.backward",
            title: String(localized: "Import Preset Pack"),
            subtitle: String(localized: "Preview incoming presets and name conflicts before applying. Built-in preset names can only be renamed or skipped."),
            width: 720,
            height: 620,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close"), action: actions.close)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("video.presets.pack.import.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    pathRow
                    if let plan = state.plan {
                        packSummary(plan)
                        itemList(plan)
                        policyRow(plan)
                        summaryRow(plan)
                        if !state.warnings.isEmpty {
                            Text(String(format: String(localized: "Warnings: %@"),
                                        state.warnings.joined(separator: ", ")))
                                .font(.caption2)
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("video.presets.pack.import.warnings")
                        }
                        if plan.blocked {
                            Text(String(localized: "Built-in preset names can only be renamed or skipped. Choose Rename or Skip."))
                                .font(.caption)
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("video.presets.pack.import.blocked")
                        }
                    } else if state.errorText == nil && state.resultText == nil {
                        VStack(spacing: 6) {
                            Image(systemName: "shippingbox")
                                .font(.system(size: 22))
                                .foregroundStyle(.tertiary)
                            Text(String(localized: "Choose a preset pack folder to preview incoming presets and name conflicts."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if let errorText = state.errorText {
                        Text(errorText)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("video.presets.pack.import.error")
                    }
                    if let resultText = state.resultText {
                        Text(resultText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("video.presets.pack.import.result")
                    }
                }
            },
            footer: { footerContent }
        )
        .accessibilityIdentifier("video.presets.pack.import.sheet")
    }

    private var pathRow: some View {
        HStack(spacing: 8) {
            TextField(String(localized: "Preset pack folder path"), text: $state.path)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
                .disabled(state.busy)
                .onSubmit { actions.preview() }
                .accessibilityIdentifier("video.presets.pack.import.path")
            Button(String(localized: "Choose Folder…"), action: actions.pick)
                .disabled(state.busy)
                .accessibilityIdentifier("video.presets.pack.import.pick")
            Button(String(localized: "Preview"), action: actions.preview)
                .disabled(state.busy || trimmedPath.isEmpty)
                .accessibilityIdentifier("video.presets.pack.import.preview")
        }
    }

    private func packSummary(_ plan: VideoExportPresetPackageCore.Plan) -> some View {
        HStack(spacing: 6) {
            Text(URL(fileURLWithPath: state.path).lastPathComponent)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .lineLimit(1)
            Text(String(format: String(localized: "%lld preset(s) · %@"),
                        Int64(plan.counts.total), videoPresetPackByteText(state.bytes)))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
            if state.verified {
                Label(String(localized: "Verified"), systemImage: "checkmark.shield.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.green)
            }
            Spacer()
            if !state.packHash.isEmpty {
                Text(verbatim: String(state.packHash.prefix(12)))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .accessibilityIdentifier("video.presets.pack.import.packSummary")
    }

    private func itemList(_ plan: VideoExportPresetPackageCore.Plan) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 5) {
                ForEach(Array(plan.items.enumerated()), id: \.offset) { _, item in
                    row(item)
                }
            }
            .padding(2)
        }
        .frame(minHeight: 150, maxHeight: 260)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35)))
        .accessibilityIdentifier("video.presets.pack.import.previewList")
    }

    private func row(_ item: VideoExportPresetPackageCore.PlanItem) -> some View {
        let p = item.normalizedPreset
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: p.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                if p.name != item.original.name {
                    Text(String(format: String(localized: "Normalized from “%@”"),
                                item.original.name))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let existing = item.existingPreset {
                    Text(String(format: String(localized: "Existing: %@ / %lldp"),
                                existing.codec.rawValue, Int64(existing.height)))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: 230, alignment: .leading)
            Text(p.height == 0
                 ? String(format: String(localized: "%@ / source"), p.codec)
                 : String(format: String(localized: "%@ / %lldp"), p.codec, Int64(p.height)))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 126, alignment: .leading)
            Text(stateLabel(item.state))
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(stateColor(item.state))
                .frame(width: 64, alignment: .leading)
            Text(actionLabel(item))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(item.action == .blocked ? Color.red : Color.primary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
    }

    private func policyRow(_ plan: VideoExportPresetPackageCore.Plan) -> some View {
        HStack(spacing: 8) {
            Picker(String(localized: "Name conflict"), selection: $policy) {
                Text(String(localized: "Rename"))
                    .tag(VideoExportPresetPackageCore.ConflictPolicy.rename)
                Text(String(localized: "Skip"))
                    .tag(VideoExportPresetPackageCore.ConflictPolicy.skip)
                Text(String(localized: "Replace"))
                    .tag(VideoExportPresetPackageCore.ConflictPolicy.replace)
            }
            .frame(width: 250)
            .controlSize(.small)
            .disabled(state.busy)
            .accessibilityIdentifier("video.presets.pack.import.policy")
            if policy == .replace {
                Toggle(String(localized: "Confirm replacing existing presets"),
                       isOn: $confirmReplace)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .disabled(state.busy)
                    .accessibilityIdentifier("video.presets.pack.import.confirmReplace")
            }
            Spacer(minLength: 8)
            if plan.requiresConfirm {
                Text(String(localized: "Replace requires confirmation"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func summaryRow(_ plan: VideoExportPresetPackageCore.Plan) -> some View {
        let c = plan.counts
        return Text(String(format: String(localized: "%lld add · %lld rename · %lld skip · %lld replace · %lld blocked"),
                           Int64(c.add), Int64(c.rename), Int64(c.skip),
                           Int64(c.replace), Int64(c.blocked)))
            .font(.system(size: 10.5, design: .monospaced))
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("video.presets.pack.import.summary")
    }

    private var footerContent: some View {
        HStack(spacing: 8) {
            Button(String(localized: "Verify Pack…"), action: actions.verify)
                .disabled(state.busy || trimmedPath.isEmpty)
                .accessibilityIdentifier("video.presets.pack.import.verify")
            if state.busy { ProgressView().controlSize(.small) }
            Spacer()
            Button(String(localized: "Apply Preset Pack"), action: actions.apply)
                .buttonStyle(.borderedProminent)
                .disabled(state.busy || state.plan == nil
                          || (state.plan?.blocked ?? false)
                          || (policy == .replace && !confirmReplace))
                .accessibilityIdentifier("video.presets.pack.import.apply")
        }
    }

    private func stateLabel(_ state: VideoExportPresetPackageCore.ItemState) -> String {
        switch state {
        case .new: return String(localized: "New")
        case .conflict: return String(localized: "Conflict")
        case .builtin: return String(localized: "Built-in")
        }
    }

    private func stateColor(_ state: VideoExportPresetPackageCore.ItemState) -> Color {
        switch state {
        case .new: return .green
        case .conflict: return .orange
        case .builtin: return .secondary
        }
    }

    private func actionLabel(_ item: VideoExportPresetPackageCore.PlanItem) -> String {
        switch item.action {
        case .add: return String(localized: "Add")
        case .rename:
            return String(format: String(localized: "Rename → %@"), item.finalName)
        case .skip: return String(localized: "Skip")
        case .replace: return String(localized: "Replace")
        case .blocked: return String(localized: "Blocked — built-in name")
        }
    }
}
