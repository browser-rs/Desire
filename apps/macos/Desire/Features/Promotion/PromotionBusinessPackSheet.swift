import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 运营业务台账迁移包 UI 标签（Sheet 与离屏夹具共用）。
enum PromotionBusinessPackLabels {
    static func collection(_ collection: PromotionBusinessPackCore.Collection) -> String {
        switch collection {
        case .goals: String(localized: "Goals")
        case .posts: String(localized: "Posts")
        case .accounts: String(localized: "Accounts")
        case .lessons: String(localized: "Lessons")
        case .interactions: String(localized: "Interactions")
        case .campaigns: String(localized: "Campaigns")
        case .mentionSources: String(localized: "Mention Sources")
        case .experiments: String(localized: "Experiments")
        case .competitorSources: String(localized: "Competitor Sources")
        }
    }

    static func warning(_ code: String) -> String {
        switch code {
        case "dangling-references":
            String(localized: "Some links point to records missing from both the pack and this ledger. Those records keep their original IDs.")
        case "local-assets-not-included":
            String(localized: "Local asset files are not included in the pack; campaign asset paths may need relinking.")
        case "accounts-import-unbound":
            String(localized: "Imported accounts stay unbound and are not signed in automatically.")
        default:
            code
        }
    }

    static func bytes(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }

    static func date(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter.string(from: date)
    }
}

/// 运营业务台账本地导出/导入恢复包 Sheet（v0.9.45 P-17）。
///
/// 导出选择目录并展示明文警示/路径/字节/SHA-256/九类计数；导入只读预览后
/// 显示每集合新增/跳过/现有计数与警示，勾选确认后才 add-only 合并。绝不自动
/// 登录/绑定会话/覆盖或删除既有记录。
struct PromotionBusinessPackSheet: View {
    enum Mode {
        case export
        case importData
    }

    @Environment(\.dismiss) private var dismiss

    @State private var mode: Mode
    @State private var exportDirectory = ""
    @State private var exportReceipt: PromotionBusinessPackService.Receipt?
    @State private var packPath = ""
    @State private var preview: PromotionBusinessPackService.Preview?
    @State private var applyReceipt: PromotionBusinessPackService.ApplyReceipt?
    @State private var confirmed = false
    @State private var errorText: String?

    init(mode: Mode = .importData) {
        _mode = State(initialValue: mode)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "shippingbox",
            title: mode == .export
                ? String(localized: "Export Operations Data…")
                : String(localized: "Import Operations Data…"),
            subtitle: mode == .export
                ? String(localized: "Includes goals, posts, accounts, lessons, interactions, campaigns, mention sources, experiments, and competitor sources.")
                : String(localized: "Only adds new records; existing records are never overwritten or deleted."),
            width: 720,
            height: 580,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("ops.businessPack.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if mode == .export {
                        exportBody
                    } else {
                        importBody
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            },
            footer: { footer })
        .accessibilityIdentifier("ops.businessPack.sheet")
    }

    // MARK: - Header / footer

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "shippingbox")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(mode == .export
                     ? String(localized: "Export Operations Data…")
                     : String(localized: "Import Operations Data…"))
                    .font(.headline)
                Text(mode == .export
                     ? String(localized: "Includes goals, posts, accounts, lessons, interactions, campaigns, mention sources, experiments, and competitor sources.")
                     : String(localized: "Only adds new records; existing records are never overwritten or deleted."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(String(localized: "Close")) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("ops.businessPack.close")
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let errorText {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .accessibilityIdentifier("ops.businessPack.error")
            }
            Spacer(minLength: 0)
            if mode == .export && exportReceipt == nil {
                Button(String(localized: "Choose Folder and Export…")) { chooseExportDirectory() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("ops.businessPack.export.run")
            }
            if mode == .importData && applyReceipt == nil {
                Button(preview == nil
                       ? String(localized: "Choose Pack File…")
                       : String(localized: "Choose Another File…")) {
                    choosePackFile()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("ops.businessPack.import.preview")
                Button(String(localized: "Confirm Import")) { runApply() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!canConfirm)
                    .accessibilityIdentifier("ops.businessPack.import.apply")
            }
            Button(String(localized: "Close")) { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    private var canConfirm: Bool {
        guard mode == .importData, let preview, confirmed, applyReceipt == nil else {
            return false
        }
        return preview.totalNew > 0 && preview.expiresAt > Date()
    }

    // MARK: - Export

    @ViewBuilder
    private var exportBody: some View {
        warningBox(String(localized: "Contains local operations ledger text and is not encrypted. Store the file securely."))
        if let receipt = exportReceipt {
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Export receipt"))
                    .font(.system(size: 12, weight: .semibold))
                infoRow(String(localized: "File"), value: receipt.path, monospaced: false)
                infoRow(String(localized: "Bytes"), value: "\(PromotionBusinessPackLabels.bytes(receipt.bytes)) (\(receipt.bytes))", monospaced: true)
                infoRow(String(localized: "SHA-256"), value: receipt.sha256, monospaced: true)
                infoRow(String(localized: "Total records"), value: "\(receipt.total)", monospaced: true)
            }
            countsTable(
                newCounts: receipt.counts,
                conflictCounts: [:],
                existingCounts: [:],
                columns: [String(localized: "Records")])
        } else {
            infoBox(String(localized: "Choose a folder for a new pack file. Existing files are never overwritten."))
            infoBox(String(localized: "Device-local sessions, cookies, identity history, publication receipts, revisions, templates, cadence settings, and tombstones are not included."))
            if !exportDirectory.isEmpty {
                infoRow(String(localized: "Folder"), value: exportDirectory)
            }
        }
    }

    // MARK: - Import

    @ViewBuilder
    private var importBody: some View {
        if let receipt = applyReceipt {
            importReceiptView(receipt)
        } else if let preview {
            previewView(preview)
        } else {
            infoBox(String(localized: "Imported accounts stay unbound and are not signed in automatically."))
            infoBox(String(localized: "Device-local sessions, cookies, identity history, publication attempts, revisions, templates, cadence settings, and deletion tombstones are not imported or changed."))
            infoBox(String(localized: "Local asset files are not included in the pack; campaign asset paths may need relinking."))
        }
    }

    private func previewView(_ preview: PromotionBusinessPackService.Preview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            infoRow(String(localized: "File"), value: packPath)
            infoRow(String(localized: "Exported"), value: preview.exportedAt, monospaced: true)
            infoRow(String(localized: "App"), value: preview.appVersion, monospaced: true)
            infoRow(String(localized: "Bytes"), value: "\(PromotionBusinessPackLabels.bytes(preview.bytes)) (\(preview.bytes))", monospaced: true)
            infoRow(String(localized: "Expires"), value: PromotionBusinessPackLabels.date(preview.expiresAt))
            countsTable(
                newCounts: preview.newCounts,
                conflictCounts: preview.conflictCounts,
                existingCounts: preview.existingCounts,
                columns: [
                    String(localized: "New"),
                    String(localized: "Skipped"),
                    String(localized: "In ledger"),
                ])
            HStack(spacing: 14) {
                infoRow(String(localized: "New records"), value: "\(preview.totalNew)", monospaced: true)
                infoRow(String(localized: "Skipped records"), value: "\(preview.totalConflicts)", monospaced: true)
            }
            if preview.totalNew == 0 {
                warningBox(String(localized: "No new records to import."))
            }
            warningBox(String(localized: "Only adds new records; existing records are never overwritten or deleted."))
            ForEach(preview.warnings, id: \.self) { warning in
                let text = PromotionBusinessPackLabels.warning(warning)
                warningBox(text)
            }
            Toggle(isOn: $confirmed) {
                Text(String(localized: "I understand this only adds missing records and never overwrites or deletes existing records."))
                    .font(.system(size: 11))
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)
            .accessibilityIdentifier("ops.businessPack.import.confirm")
        }
    }

    private func importReceiptView(_ receipt: PromotionBusinessPackService.ApplyReceipt) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Import Complete"))
                .font(.system(size: 12, weight: .semibold))
            HStack(spacing: 14) {
                infoRow(String(localized: "Total added"), value: "\(receipt.totalAdded)", monospaced: true)
                infoRow(String(localized: "Total skipped"), value: "\(receipt.totalSkipped)", monospaced: true)
            }
            countsTable(
                newCounts: receipt.added,
                conflictCounts: receipt.skippedExisting,
                existingCounts: [:],
                columns: [
                    String(localized: "Added"),
                    String(localized: "Skipped"),
                ])
            warningBox(String(localized: "Imported accounts stay unbound and are not signed in automatically."))
            ForEach(receipt.warnings, id: \.self) { warning in
                let text = PromotionBusinessPackLabels.warning(warning)
                warningBox(text)
            }
        }
    }

    // MARK: - Shared rows

    private func infoRow(_ label: String, value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 112, alignment: .leading)
            Text(verbatim: value)
                .font(monospaced ? .system(size: 10.5, design: .monospaced) : .system(size: 11))
                .lineLimit(2)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    private func countsTable(newCounts: [String: Int], conflictCounts: [String: Int],
                             existingCounts: [String: Int], columns: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(String(localized: "Collection"))
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 150, alignment: .leading)
                ForEach(columns, id: \.self) { column in
                    Text(column)
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 80, alignment: .trailing)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            Divider()
            ForEach(PromotionBusinessPackCore.Collection.allCases, id: \.self) { collection in
                HStack(spacing: 8) {
                    Text(PromotionBusinessPackLabels.collection(collection))
                        .font(.system(size: 11))
                        .frame(width: 150, alignment: .leading)
                    Text(verbatim: "\(newCounts[collection.rawValue] ?? 0)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .frame(width: 80, alignment: .trailing)
                    if columns.count >= 2 {
                        Text(verbatim: "\(conflictCounts[collection.rawValue] ?? 0)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .frame(width: 80, alignment: .trailing)
                    }
                    if columns.count >= 3 {
                        Text(verbatim: "\(existingCounts[collection.rawValue] ?? 0)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .frame(width: 80, alignment: .trailing)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 6)
            .stroke(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5))
    }

    private func warningBox(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
            Text(text)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color.orange.opacity(0.10)))
    }

    private func infoBox(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
    }

    // MARK: - Actions

    private func chooseExportDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Export")
        panel.message = String(localized: "Choose a folder for the new operations data pack.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exportDirectory = url.path
        exportReceipt = nil
        errorText = nil
        switch PromotionBusinessPackService.export(directory: url.path) {
        case .failure(let failure):
            errorText = String(localized: "Export failed: \(failure.rawValue)")
        case .success(let receipt):
            exportReceipt = receipt
        }
    }

    private func choosePackFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        panel.prompt = String(localized: "Preview")
        panel.message = String(localized: "Choose an operations data pack JSON file.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        packPath = url.path
        preview = nil
        applyReceipt = nil
        confirmed = false
        errorText = nil
        switch PromotionBusinessPackService.previewImport(path: url.path) {
        case .failure(let failure):
            errorText = String(localized: "Import failed: \(failure.rawValue)")
        case .success(let value):
            preview = value
        }
    }

    private func runApply() {
        guard canConfirm, let preview else { return }
        switch PromotionBusinessPackService.applyImport(
            planID: preview.planID.uuidString, planHash: preview.planHash, confirm: true) {
        case .failure(let failure):
            confirmed = false
            errorText = String(localized: "Import failed: \(failure.rawValue)")
            if [.planExpired, .stalePlan, .packChanged, .invalidPlan].contains(failure) {
                self.preview = nil
            }
        case .success(let receipt):
            errorText = nil
            confirmed = false
            applyReceipt = receipt
        }
    }
}
