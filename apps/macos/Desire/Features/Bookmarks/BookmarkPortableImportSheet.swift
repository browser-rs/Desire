import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 书签可移植导入预览 Sheet（v0.9.53 B-26）：选择文件 → 预览分类 →
/// 冲突逐行 Skip/Merge → 确认应用 → 一步撤销。
struct BookmarkPortableImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @State private var fileURL: URL?
    @State private var plan: BookmarkPortableCore.Plan?
    @State private var resolutions: [Int: String] = [:]
    @State private var errorText: String?
    @State private var receipt: BookmarkPortableService.ApplyReceipt?
    @State private var undoMessage: String?
    @State private var undoAvailable = BookmarkPortableService.undoAvailable
    @State private var isWorking = false

    private let maxRows = 120

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.arrow.down",
            title: String(localized: "Import Bookmarks"),
            subtitle: String(localized: "Titles, links, folders, tags and added dates only — nothing is written until you confirm."),
            width: 640,
            height: 560,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(fileURL?.lastPathComponent ?? String(localized: "No file selected"))
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer()
                        Button(String(localized: "Choose File…")) { chooseFile() }
                            .controlSize(.small)
                            .accessibilityIdentifier("bookmark.import.portable.choose")
                    }
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("bookmark.import.portable.error")
                    }
                    if let plan {
                        countsRow(plan)
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(plan.entries.prefix(maxRows), id: \.index) { entry in
                                    entryRow(entry)
                                }
                                if plan.entries.count > maxRows {
                                    Text(String(format: String(localized: "…and %lld more"), Int64(plan.entries.count - maxRows)))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .frame(maxHeight: .infinity)
                        .accessibilityIdentifier("bookmark.import.portable.list")
                        Text(String(localized: "Conflict rows are skipped by default. Merge unions tags and updates non-empty titles while keeping the existing bookmark's id and folder."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    } else if fileURL == nil {
                        Text(String(localized: "Choose a portable bookmark file (JSON, CSV or bookmarks HTML) to preview before importing."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.top, 20)
                    }
                    if let receipt {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            Text(String(format: String(localized: "Imported %lld · merged %lld · skipped %lld"),
                                        Int64(receipt.added), Int64(receipt.merged), Int64(receipt.skipped)))
                                .font(.system(size: 11.5))
                            Spacer()
                            if undoAvailable {
                                Button(String(localized: "Undo Import")) { undo() }
                                    .controlSize(.small)
                                    .accessibilityIdentifier("bookmark.import.portable.undo")
                            }
                        }
                        .accessibilityIdentifier("bookmark.import.portable.receipt")
                    }
                    if let undoMessage {
                        Text(undoMessage)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 4)
            },
            footer: {
                HStack(spacing: 8) {
                    if let plan {
                        Text(String(format: String(localized: "Will import %lld bookmark(s)"), Int64(willImportCount(plan))))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                    if let plan, receipt == nil {
                        Button(String(format: String(localized: "Import %lld"), Int64(willImportCount(plan)))) { apply(plan) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(isWorking || willImportCount(plan) == 0)
                            .accessibilityIdentifier("bookmark.import.portable.apply")
                    }
                }
            }
        )
        .accessibilityIdentifier("bookmark.import.portable.sheet")
    }

    private func countsRow(_ plan: BookmarkPortableCore.Plan) -> some View {
        HStack(spacing: 6) {
            countChip(String(localized: "New"), value: plan.counts.new, color: .green)
            countChip(String(localized: "Duplicate"), value: plan.counts.duplicate, color: .gray)
            countChip(String(localized: "Conflict"), value: plan.counts.conflict, color: .orange)
            countChip(String(localized: "Invalid"), value: plan.counts.invalid, color: .red)
            Spacer(minLength: 0)
        }
    }

    private func countChip(_ title: String, value: Int, color: Color) -> some View {
        VStack(spacing: 1) {
            Text("\(value)")
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(value > 0 ? color : .secondary)
            Text(title)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 56)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
    }

    private func entryRow(_ entry: BookmarkPortableCore.PlanEntry) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color(for: entry.status))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title.isEmpty ? entry.url : entry.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Text(entry.url)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !entry.differences.isEmpty || entry.withinFile {
                    Text(differencesText(entry))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
            Spacer()
            if entry.status == .conflict {
                Picker("", selection: Binding(
                    get: { resolutions[entry.index] ?? "skip" },
                    set: { newValue in
                        resolutions[entry.index] = newValue
                    }
                )) {
                    Text(String(localized: "Skip")).tag("skip")
                    Text(String(localized: "Merge")).tag("merge")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 130)
                .controlSize(.mini)
                .accessibilityIdentifier("bookmark.import.portable.resolution.\(entry.index)")
            } else {
                Text(statusLabel(entry.status))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(color(for: entry.status))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(color(for: entry.status).opacity(0.12)))
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.025)))
    }

    private func color(for status: BookmarkPortableCore.PlanStatus) -> Color {
        switch status {
        case .new: return .green
        case .duplicate: return .gray
        case .conflict: return .orange
        case .invalid: return .red
        }
    }

    private func statusLabel(_ status: BookmarkPortableCore.PlanStatus) -> String {
        switch status {
        case .new: return String(localized: "New")
        case .duplicate: return String(localized: "Duplicate")
        case .conflict: return String(localized: "Conflict")
        case .invalid: return String(localized: "Invalid")
        }
    }

    private func differencesText(_ entry: BookmarkPortableCore.PlanEntry) -> String {
        if entry.withinFile { return String(localized: "Same URL appears earlier in this file") }
        let parts = entry.differences.map { diff -> String in
            switch diff {
            case "title": return String(localized: "title differs")
            case "folder": return String(localized: "folder differs")
            case "tags": return String(localized: "tags differ")
            default: return diff
            }
        }
        return String(format: String(localized: "Existing bookmark: %@"), parts.joined(separator: " · "))
    }

    private func willImportCount(_ plan: BookmarkPortableCore.Plan) -> Int {
        plan.entries.filter { entry in
            if entry.status == .new { return true }
            if entry.status == .conflict && (resolutions[entry.index] ?? "skip") == "merge" { return true }
            return false
        }.count
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import Bookmarks")
        panel.allowedContentTypes = [.json, .commaSeparatedText, .html, .plainText, .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        load(url)
    }

    private func load(_ url: URL) {
        fileURL = url
        plan = nil
        resolutions = [:]
        receipt = nil
        undoMessage = nil
        errorText = nil
        isWorking = true
        let result = BookmarkPortableService.preview(path: url.path)
        isWorking = false
        switch result {
        case .failure(let failure):
            errorText = failure.message
        case .success(let loaded):
            plan = loaded
            if loaded.counts.conflict > 0 {
                errorText = String(format: String(localized: "%lld conflict row(s) will be skipped unless you choose Merge."),
                                   Int64(loaded.counts.conflict))
            }
        }
    }

    private func apply(_ plan: BookmarkPortableCore.Plan) {
        errorText = nil
        isWorking = true
        let result = BookmarkPortableService.apply(planID: plan.planID, planHash: plan.packHash,
                                                    confirm: true, resolutions: resolutions)
        isWorking = false
        switch result {
        case .failure(let failure):
            errorText = failure.message
        case .success(let applied):
            receipt = applied
            undoAvailable = applied.undoAvailable
            self.plan = nil
            self.resolutions = [:]
            undoMessage = nil
        }
    }

    private func undo() {
        switch BookmarkPortableService.undo() {
        case .success(let receipt):
            undoAvailable = false
            undoMessage = String(format: String(localized: "Restored the previous bookmark tree."))
            _ = receipt
        case .failure(let failure):
            errorText = failure.message
        }
    }
}
