import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// 记忆知识库导入预览 Sheet（v0.9.45 A-16）。
///
/// 只读预览 new / duplicate / needsReview / invalidScope、容量 X/200 与溢出提示；
/// 默认勾选全部 clean new，可按行取消；只有显式点击 `Import N` 才调用
/// `MemoryImportPreviewService.apply`（一次性写 Store + 记录一层 undo）。关闭
/// Sheet 不写任何事实/墓碑/undo 记录。
struct MemoryImportPreviewSheet: View {
    let profileID: UUID?
    private let initialMarkdown: String?
    private let initialPath: String?

    @Environment(\.dismiss) private var dismiss
    @State private var pastedMarkdown = ""
    @State private var showPaste = false
    @State private var plan: MemoryImportPlanCore.Plan?
    @State private var selectedIndices: Set<Int> = []
    @State private var errorCode: String?
    @State private var receipt: MemoryImportPreviewService.ApplyReceipt?
    @State private var undoMessage: String?
    @State private var isWorking = false
    @State private var didLoadInitial = false

    init(profileID: UUID? = nil,
         initialMarkdown: String? = nil,
         initialPath: String? = nil) {
        self.profileID = profileID
        self.initialMarkdown = initialMarkdown
        self.initialPath = initialPath
    }

    private var selectedCount: Int { selectedIndices.count }
    private var selectionOverflow: Int {
        guard let plan else { return 0 }
        return max(0, selectedIndices.count - plan.capacity.available)
    }
    private var canApply: Bool {
        plan != nil && !isWorking && !selectedIndices.isEmpty && selectionOverflow == 0
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.arrow.down",
            title: String(localized: "Import Memory Knowledge Base"),
            subtitle: String(localized: "Preview first. Only clean new memories are imported; existing memories are never replaced or evicted."),
            width: 700,
            height: 600,
            showsFooter: plan != nil || receipt != nil,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { close() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    if let receipt {
                        resultView(receipt)
                    } else if let plan {
                        planView(plan)
                    } else {
                        inputView
                    }
                    if let errorCode {
                        errorBanner(errorCode)
                    }
                }
            },
            footer: {
                if let plan, receipt == nil {
                    footer(plan)
                } else if receipt != nil {
                    HStack {
                        Spacer()
                        Button(String(localized: "Done")) { close() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        )
        .accessibilityIdentifier("memory.import.preview")
        .onAppear { loadInitialIfNeeded() }
    }

    private var inputView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button(String(localized: "Choose File…")) { chooseFile() }
                    .accessibilityIdentifier("memory.import.chooseFile")
                Text(String(localized: "Markdown or JSON backup exported from Desire memory, up to 1 MB and 500 facts."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            Divider()
            HStack(spacing: 8) {
                Button(showPaste
                       ? String(localized: "Hide Pasted Text")
                       : String(localized: "Paste Text or JSON")) {
                    showPaste.toggle()
                }
                Spacer()
                if showPaste {
                    Button(String(localized: "Preview Pasted Text")) {
                        loadPreviewPasted(pastedMarkdown)
                    }
                    .disabled(pastedMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if showPaste {
                TextEditor(text: $pastedMarkdown)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(minHeight: 240)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 1)
                    )
            } else {
                Spacer(minLength: 0)
            }
        }
    }

    private func planView(_ plan: MemoryImportPlanCore.Plan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(plan.sourceName ?? String(localized: "Pasted Markdown"))
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                if plan.sourceBytes > 0 {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(plan.sourceBytes),
                                                   countStyle: .file))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(String(format: String(localized: "Parsed %lld"), Int64(plan.parsedCount)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let format = MemoryImportPreviewService.shared.sourceFormat(for: plan.planID) {
                    Text(sourceFormatLabel(format))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                        .accessibilityIdentifier("memory.import.format")
                }
                Spacer()
            }
            if let profile = MemoryImportPreviewService.shared.profileSummary(for: plan.planID),
               !profile.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Profile (shown for reference; not imported)"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(profileSummaryLine(profile))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("memory.import.profile")
                }
            }
            HStack(spacing: 6) {
                countChip(String(localized: "New facts"), value: plan.counts.new, color: .green)
                countChip(String(localized: "Duplicates"), value: plan.counts.duplicate, color: .gray)
                countChip(String(localized: "Needs review"), value: plan.counts.needsReview, color: .orange)
                countChip(String(localized: "Invalid scope"), value: plan.counts.invalidScope, color: .red)
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Text(String(format: String(localized: "Capacity %lld/%lld (%lld available)"),
                            Int64(plan.capacity.current),
                            Int64(plan.capacity.limit),
                            Int64(plan.capacity.available)))
                if plan.counts.pinnedNew > 0 {
                    Text(String(format: String(localized: "%lld pinned new"),
                                Int64(plan.counts.pinnedNew)))
                }
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if plan.truncated {
                warningRow(String(localized: "Rows are truncated to the first 200 parsed facts."))
            }
            if selectionOverflow > 0 {
                warningRow(String(format: String(localized: "Selected %lld exceeds the %lld available slot(s). Uncheck some rows."),
                                  Int64(selectedCount),
                                  Int64(plan.capacity.available)))
            }
            HStack(spacing: 8) {
                Button(String(localized: "Select all new")) {
                    selectedIndices = Set(plan.rows.filter { $0.classification.isNew }.map(\.index))
                }
                .controlSize(.small)
                Button(String(localized: "Deselect all")) {
                    selectedIndices.removeAll()
                }
                .controlSize(.small)
                Spacer()
                Text(String(format: String(localized: "Selected %lld / %lld available"),
                            Int64(selectedCount),
                            Int64(plan.capacity.available)))
                    .font(.caption)
                    .foregroundStyle(selectionOverflow > 0 ? .orange : .secondary)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(plan.rows, id: \.index) { row in
                        rowView(row)
                        Divider().opacity(0.4)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.4)))
        }
    }

    private func footer(_ plan: MemoryImportPlanCore.Plan) -> some View {
        HStack(spacing: 8) {
            if plan.counts.new == 0 {
                Text(String(localized: "No new memories to import."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(String(localized: "Cancel")) { close() }
            Button(isWorking
                   ? String(localized: "Importing…")
                   : String(format: String(localized: "Import %lld"), Int64(selectedCount))) {
                applyCurrentPlan()
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canApply)
            .accessibilityIdentifier("memory.import.apply")
        }
    }

    private func rowView(_ row: MemoryImportPlanCore.Row) -> some View {
        let isNew = row.classification.isNew
        let isSelected = selectedIndices.contains(row.index)
        return HStack(alignment: .top, spacing: 8) {
            Button {
                toggle(row)
            } label: {
                Image(systemName: isNew
                      ? (isSelected ? "checkmark.circle.fill" : "circle")
                      : "minus.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(isNew
                                     ? AnyShapeStyle(.tint)
                                     : AnyShapeStyle(.secondary))
                    .opacity(isNew && !isSelected ? 0.45 : 1)
            }
            .buttonStyle(.plain)
            .disabled(!isNew)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    badge(classificationLabel(row.classification),
                          color: badgeColor(row.classification))
                    if row.pinned {
                        Label(String(localized: "Pinned"), systemImage: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.orange)
                    }
                    Text(verbatim: row.normalizedScope ?? row.scopeRaw)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let source = row.source {
                        Text(verbatim: source)
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                Text(row.contentPreview)
                    .font(.system(size: 11.5))
                    .lineLimit(2)
                if let note = rowNote(row) {
                    Text(note)
                        .font(.system(size: 9.5))
                        .foregroundStyle(row.classification.kind == "invalidScope" ? .red : .orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("memory.import.row.\(row.index)")
    }

    private func resultView(_ receipt: MemoryImportPreviewService.ApplyReceipt) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(String(format: String(localized: "Imported %lld facts."),
                            Int64(receipt.addedCount)))
                    .font(.headline)
                Spacer()
            }
            Text(String(format: String(localized: "Skipped: %lld duplicate, %lld needs review, %lld invalid scope, %lld unselected."),
                        Int64(receipt.skippedCounts.duplicate),
                        Int64(receipt.skippedCounts.needsReview),
                        Int64(receipt.skippedCounts.invalidScope),
                        Int64(receipt.skippedCounts.unselected)))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                if let undoMessage {
                    Text(undoMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if receipt.undoAvailable && undoMessage == nil {
                    Button(isWorking
                           ? String(localized: "Undoing…")
                           : String(localized: "Undo Import")) {
                        undoLatest(receipt)
                    }
                    .disabled(isWorking)
                    .accessibilityIdentifier("memory.import.undo")
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
    }

    private func errorBanner(_ code: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(verbatim: "\(Self.message(for: code)) (\(code))")
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.10)))
    }

    private func warningRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
            Text(text)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func countChip(_ title: String, value: Int, color: Color) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
            Text(verbatim: "\(value)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.12)))
        .foregroundStyle(color)
    }

    private func badge(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(color.opacity(0.14)))
            .foregroundStyle(color)
    }

    private func classificationLabel(_ classification: MemoryImportPlanCore.Classification) -> String {
        switch classification {
        case .new:
            return String(localized: "New fact")
        case .duplicate(let kind, _):
            return kind == .exact
                ? String(localized: "Duplicate (exact)")
                : String(localized: "Near duplicate")
        case .needsReview:
            return String(localized: "Needs review")
        case .invalidScope:
            return String(localized: "Invalid scope")
        }
    }

    private func badgeColor(_ classification: MemoryImportPlanCore.Classification) -> Color {
        switch classification {
        case .new: return .green
        case .duplicate: return .gray
        case .needsReview: return .orange
        case .invalidScope: return .red
        }
    }

    private func rowNote(_ row: MemoryImportPlanCore.Row) -> String? {
        switch row.classification {
        case .new:
            return nil
        case .duplicate:
            return String(localized: "Skipped — already in memory.")
        case .needsReview:
            return String(format: String(localized: "Related to %lld existing memory(ies) — not imported. Review in the Conflict Wizard."),
                          Int64(row.relatedCount))
        case .invalidScope:
            return String(format: String(localized: "Invalid scope “%@” — not imported and never promoted to global."),
                          row.scopeRaw)
        }
    }

    static func message(for code: String) -> String {
        switch MemoryImportPlanCore.Failure(rawValue: code) {
        case .invalidInput:
            return String(localized: "Invalid import input.")
        case .notFound:
            return String(localized: "The selected file was not found.")
        case .tooLarge:
            return String(localized: "The file is too large or has too many facts.")
        case .emptyFacts:
            return String(localized: "No facts were recognized in this file.")
        case .invalidPlan:
            return String(localized: "This import plan is invalid or was already applied.")
        case .stalePlan:
            return String(localized: "The memory archive changed since preview. Import the file again.")
        case .planExpired:
            return String(localized: "The import plan expired. Import the file again.")
        case .confirmRequired:
            return String(localized: "Confirmation is required.")
        case .capExceeded:
            return String(localized: "Selected facts exceed the available memory slots.")
        case .notImportable:
            return String(localized: "This entry cannot be imported.")
        case .emptySelection:
            return String(localized: "Select at least one new fact.")
        case .undoUnavailable:
            return String(localized: "There is no import to undo.")
        case .undoConflict:
            return String(localized: "Imported memories changed or were removed; undo is no longer safe.")
        case .writeFailed:
            return String(localized: "Could not save the imported memories.")
        case .invalidJSON:
            return String(localized: "The memory JSON backup is not valid JSON.")
        case .unsupportedSchema:
            return String(localized: "This memory backup uses an unsupported schema.")
        case .invalidPack:
            return String(localized: "This memory backup is invalid or failed its checksum.")
        case .none:
            return String(localized: "Import failed")
        }
    }

    // MARK: - Actions

    private func loadInitialIfNeeded() {
        guard !didLoadInitial else { return }
        didLoadInitial = true
        if let initialMarkdown {
            pastedMarkdown = initialMarkdown
            showPaste = true
            loadPreview(markdown: initialMarkdown, path: nil)
        } else if let initialPath {
            loadPreview(markdown: nil, path: initialPath)
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .utf8PlainText, .json, .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadPreview(markdown: nil, path: url.path)
    }

    private func loadPreviewPasted(_ text: String) {
        if let plan {
            MemoryImportPreviewService.shared.discardPlan(plan.planID)
        }
        plan = nil
        selectedIndices = []
        receipt = nil
        undoMessage = nil
        errorCode = nil
        isWorking = true
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let result: Result<MemoryImportPlanCore.Plan, MemoryImportPlanCore.Failure>
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            result = MemoryImportPreviewService.shared.preview(
                markdown: nil, path: nil, json: text, profileID: profileID)
        } else {
            result = MemoryImportPreviewService.shared.preview(
                markdown: text, path: nil, json: nil, profileID: profileID)
        }
        isWorking = false
        handlePreviewResult(result)
    }

    private func sourceFormatLabel(_ format: String) -> String {
        switch format {
        case "json-v1": return String(localized: "JSON backup")
        case "legacy-object", "legacy-array": return String(localized: "Legacy JSON")
        default: return String(localized: "Markdown")
        }
    }

    private func profileSummaryLine(_ profile: MemoryPortableCore.Profile) -> String {
        var parts: [String] = []
        if !profile.name.isEmpty { parts.append(profile.name) }
        if !profile.language.isEmpty { parts.append(profile.language) }
        if !profile.style.isEmpty { parts.append(profile.style) }
        if !profile.customInstructions.isEmpty { parts.append(profile.customInstructions) }
        return parts.joined(separator: " · ")
    }

    private func handlePreviewResult(_ result: Result<MemoryImportPlanCore.Plan,
                                     MemoryImportPlanCore.Failure>) {
        switch result {
        case .failure(let error):
            errorCode = error.rawValue
        case .success(let loaded):
            plan = loaded
            selectedIndices = Set(loaded.rows
                .filter { $0.classification.isNew }
                .map(\.index))
        }
    }

    private func loadPreview(markdown: String?, path: String?) {
        if let plan {
            MemoryImportPreviewService.shared.discardPlan(plan.planID)
        }
        plan = nil
        selectedIndices = []
        receipt = nil
        undoMessage = nil
        errorCode = nil
        isWorking = true
        let result = MemoryImportPreviewService.shared.preview(
            markdown: markdown, path: path, profileID: profileID)
        isWorking = false
        switch result {
        case .failure(let error):
            errorCode = error.rawValue
        case .success(let loaded):
            plan = loaded
            selectedIndices = Set(loaded.rows
                .filter { $0.classification.isNew }
                .map(\.index))
        }
    }

    private func toggle(_ row: MemoryImportPlanCore.Row) {
        guard row.classification.isNew else { return }
        if selectedIndices.contains(row.index) {
            selectedIndices.remove(row.index)
        } else {
            selectedIndices.insert(row.index)
        }
    }

    private func applyCurrentPlan() {
        guard let plan else { return }
        errorCode = nil
        isWorking = true
        let result = MemoryImportPreviewService.shared.apply(
            planID: plan.planID,
            planHash: plan.planHash,
            selectedIndices: selectedIndices.sorted(),
            confirm: true,
            profileID: profileID)
        isWorking = false
        switch result {
        case .failure(let error):
            errorCode = error.rawValue
        case .success(let applied):
            receipt = applied
            self.plan = nil
            selectedIndices = []
        }
    }

    private func undoLatest(_ receipt: MemoryImportPreviewService.ApplyReceipt) {
        errorCode = nil
        isWorking = true
        let result = MemoryImportPreviewService.shared.undo(
            importID: receipt.importID, confirm: true, profileID: profileID)
        isWorking = false
        switch result {
        case .failure(let error):
            errorCode = error.rawValue
        case .success(let undone):
            undoMessage = String(format: String(localized: "Undid import — removed %lld facts."),
                                 Int64(undone.removed))
            var updated = receipt
            updated.undoAvailable = false
            self.receipt = updated
        }
    }

    private func close() {
        if let plan {
            MemoryImportPreviewService.shared.discardPlan(plan.planID)
        }
        dismiss()
    }
}
