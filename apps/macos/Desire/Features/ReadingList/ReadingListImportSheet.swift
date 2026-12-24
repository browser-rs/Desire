import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 阅读列表导入预览 Sheet（v0.9.52 B-25）：选择 pack → 预览分类 →
/// 冲突逐行 Skip/Replace → 二次确认应用 → 一步撤销。
struct ReadingListImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var packURL: URL?
    @State private var plan: ReadingListPortableCore.Plan?
    @State private var resolutions: [Int: String] = [:]
    @State private var errorText: String?
    @State private var receipt: ReadingListPortableService.ApplyReceipt?
    @State private var undoAvailable = ReadingListPortableService.undoAvailable
    @State private var showConfirm = false

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.arrow.down",
            title: String(localized: "Import Reading List"),
            subtitle: String(localized: "Titles, links, tags and summaries only — offline copies and reading progress are not included."),
            width: 640,
            height: 580,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(packURL?.lastPathComponent ?? String(localized: "No file selected"))
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer()
                        Button(String(localized: "Choose File…")) { choosePack() }
                            .controlSize(.small)
                            .accessibilityIdentifier("readingList.import.choose")
                    }
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("readingList.import.error")
                    }
                    if let plan {
                        countsRow(plan)
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(plan.entries, id: \.index) { entry in
                                    planRow(entry)
                                }
                            }
                        }
                        .frame(maxHeight: .infinity)
                        .accessibilityIdentifier("readingList.import.list")
                        Text(String(localized: "Replace updates title, tags and summary only; saved state, reading progress and offline copies stay local."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    } else if packURL == nil {
                        Text(String(localized: "Choose a .desire-readinglist or bookmarks HTML file to preview before importing."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.top, 20)
                    }
                    if let receipt {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            Text(String(format: String(localized: "Imported %lld · replaced %lld · skipped %lld"), Int64(receipt.added), Int64(receipt.replaced), Int64(receipt.skipped)))
                                .font(.system(size: 11.5))
                            Spacer()
                            if undoAvailable {
                                Button(String(localized: "Undo Import")) { undo() }
                                    .controlSize(.small)
                                    .accessibilityIdentifier("readingList.import.undo")
                            }
                        }
                    } else {
                        HStack {
                            Spacer()
                            if undoAvailable {
                                Button(String(localized: "Undo Import")) { undo() }
                                    .controlSize(.small)
                                    .accessibilityIdentifier("readingList.import.undo")
                            }
                            Button(String(localized: "Apply Import…")) {
                                showConfirm = true
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(plan == nil)
                            .accessibilityIdentifier("readingList.import.apply")
                        }
                    }
                }
                .padding(.horizontal, 4)
            },
            footer: { EmptyView() }
        )
        .accessibilityIdentifier("readingList.import.sheet")
        .confirmationDialog(String(localized: "Apply this Reading List import?"),
                            isPresented: $showConfirm, titleVisibility: .visible) {
            Button(String(localized: "Apply Import")) { apply() }
                .accessibilityIdentifier("readingList.import.confirmApply")
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Existing items are updated only where you chose Replace. You can undo once after applying."))
        }
    }

    private func countsRow(_ plan: ReadingListPortableCore.Plan) -> some View {
        HStack(spacing: 8) {
            countChip(String(localized: "New"), plan.counts.new, color: .green)
            countChip(String(localized: "Duplicate"), plan.counts.duplicate, color: .secondary)
            countChip(String(localized: "Conflict"), plan.counts.conflict, color: .orange)
            countChip(String(localized: "Invalid"), plan.counts.invalid, color: .red)
            Spacer()
        }
    }

    private func countChip(_ label: String, _ value: Int, color: Color) -> some View {
        Text("\(label) \(value)")
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    @ViewBuilder
    private func planRow(_ entry: ReadingListPortableCore.PlanEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: statusIcon(entry.status))
                .foregroundStyle(statusColor(entry.status))
                .font(.system(size: 12))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title.isEmpty ? entry.url : entry.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Text(entry.url)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let code = entry.code {
                    Text(code)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.red)
                }
                if entry.status == .conflict {
                    Text(entry.differences.joined(separator: ", "))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if entry.status == .conflict {
                Picker("", selection: Binding(
                    get: { resolutions[entry.index] ?? "skip" },
                    set: { resolutions[entry.index] = $0 })) {
                    Text(String(localized: "Skip")).tag("skip")
                    Text(String(localized: "Replace")).tag("replace")
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 96)
                .accessibilityIdentifier("readingList.import.resolution.\(entry.index)")
            } else {
                Text(statusLabel(entry.status))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(statusColor(entry.status))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .accessibilityIdentifier("readingList.import.row.\(entry.index)")
    }

    private func statusIcon(_ status: ReadingListPortableCore.PlanStatus) -> String {
        switch status {
        case .new: return "plus.circle.fill"
        case .duplicate: return "checkmark.circle"
        case .conflict: return "exclamationmark.triangle.fill"
        case .invalid: return "xmark.circle.fill"
        }
    }

    private func statusColor(_ status: ReadingListPortableCore.PlanStatus) -> Color {
        switch status {
        case .new: return .green
        case .duplicate: return .secondary
        case .conflict: return .orange
        case .invalid: return .red
        }
    }

    private func statusLabel(_ status: ReadingListPortableCore.PlanStatus) -> String {
        switch status {
        case .new: return String(localized: "New")
        case .duplicate: return String(localized: "Duplicate")
        case .conflict: return String(localized: "Conflict")
        case .invalid: return String(localized: "Invalid")
        }
    }

    private func choosePack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json, .html]
        panel.allowedFileTypes = [ReadingListPortableCore.fileExtension, "html", "htm"]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        packURL = url
        resolutions = [:]
        receipt = nil
        switch ReadingListPortableService.preview(packURL: url) {
        case .success(let plan):
            self.plan = plan
            errorText = nil
        case .failure(let failure):
            self.plan = nil
            errorText = failure.code
        }
    }

    private func apply() {
        guard let plan else { return }
        switch ReadingListPortableService.apply(planID: plan.planID, confirm: true,
                                                resolutions: resolutions) {
        case .success(let receipt):
            self.receipt = receipt
            undoAvailable = receipt.undoAvailable
            errorText = nil
        case .failure(let failure):
            errorText = failure.code
        }
    }

    private func undo() {
        switch ReadingListPortableService.undo() {
        case .success:
            undoAvailable = ReadingListPortableService.undoAvailable
            receipt = nil
            errorText = nil
        case .failure(let failure):
            errorText = failure.code
        }
    }
}
