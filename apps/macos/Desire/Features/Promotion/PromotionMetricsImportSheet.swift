import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 指标导入（v0.8.3；v0.9.53 P-25 旧→新 diff 预览 / 计划确认 / 一步撤销）：
/// 平台报表 CSV/TSV → 帖子指标快照；预览分类 unchanged/replace/append/invalid，
/// 确认后应用并记录一层 undo。
struct PromotionMetricsImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @ObservedObject private var store = PromotionStore.shared

    /// 直通路径（v0.8.12 融合 15）：从"已打开的表格标签"导入时由调用方传入，
    /// onAppear 直接加载，跳过文件选择器。
    var initialFileURL: URL? = nil
    @State private var fileName = ""
    @State private var plan: PromotionMetricsImportPlanCore.Plan?
    @State private var receipt: PromotionMetricsImportService.ApplyReceipt?
    @State private var message: String?
    @State private var error: String?
    @State private var undoMessage: String?
    @State private var isWorking = false

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.arrow.down",
            title: String(localized: "Import Metrics"),
            subtitle: String(localized: "CSV/TSV export from a platform dashboard. Matched by URL first, then exact title. Preview shows old → new values; same-day rows replace only when source and window match, otherwise a new snapshot is appended."),
            width: 720,
            height: 600,
            actions: {
                Button(String(localized: "Choose File…")) { chooseFile() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if !fileName.isEmpty {
                        Text(fileName)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if let error {
                        DesireSheetNotice(kind: .warning, message: error)
                    }
                    if let plan {
                        DesireSectionCard(padding: 10) {
                            HStack(spacing: 10) {
                                Text(String(localized: "\(plan.parsedRows) rows"))
                                Text(String(format: String(localized: "%lld matched"), Int64(plan.matched)))
                                    .foregroundStyle(plan.matched > 0 ? Color.secondary : Color.orange)
                                if plan.counts.unmatched > 0 {
                                    Text(String(format: String(localized: "%lld unmatched"), Int64(plan.counts.unmatched)))
                                        .foregroundStyle(.orange)
                                }
                                if plan.skipped > 0 {
                                    Text(String(format: String(localized: "%lld skipped"), Int64(plan.skipped)))
                                        .foregroundStyle(.orange)
                                }
                                Spacer(minLength: 0)
                            }
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 6) {
                            countChip(String(localized: "Replace"), value: plan.counts.replace, color: .orange)
                            countChip(String(localized: "Append"), value: plan.counts.append, color: .green)
                            countChip(String(localized: "Unchanged"), value: plan.counts.unchanged, color: .gray)
                            countChip(String(localized: "Invalid"), value: plan.counts.invalid, color: .red)
                            Spacer(minLength: 0)
                        }
                        if !plan.errors.isEmpty {
                            DesireSheetNotice(kind: .warning,
                                              message: plan.errors.prefix(6).joined(separator: "\n"))
                        }
                        DesireSectionCard(padding: 8) {
                            VStack(alignment: .leading, spacing: 4) {
                                headerRow
                                ScrollView {
                                    LazyVStack(alignment: .leading, spacing: 4) {
                                        ForEach(plan.entries, id: \.rowIndex) { entry in
                                            entryRow(entry)
                                        }
                                    }
                                }
                                .frame(maxHeight: 260)
                            }
                        }
                        if plan.truncated {
                            Text(String(localized: "Only the first 200 changes are listed; all matched rows are applied."))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    } else if receipt == nil {
                        Text(String(localized: "No file selected."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                    if let receipt {
                        DesireSheetNotice(kind: .success, message: receiptText(receipt))
                        if receipt.undoAvailable {
                            HStack(spacing: 8) {
                                Spacer()
                                Button(String(localized: "Undo Import")) { undo() }
                                    .controlSize(.small)
                                    .disabled(isWorking)
                                    .accessibilityIdentifier("promotion.metrics.undo")
                            }
                        }
                    }
                    if let undoMessage {
                        DesireSheetNotice(kind: .success, message: undoMessage)
                    }
                    if let message {
                        DesireSheetNotice(kind: .success, message: message)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Close")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(applyButtonTitle) { applyCurrent() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(plan == nil || isWorking || applicableCount == 0)
                        .accessibilityIdentifier("promotion.metrics.apply")
                }
            }
        )
        .accessibilityIdentifier("promotion.metrics.sheet")
        .onAppear {
            if let initialFileURL, plan == nil, receipt == nil {
                load(initialFileURL)
            }
        }
    }

    private var applicableCount: Int {
        guard let plan else { return 0 }
        return plan.counts.replace + plan.counts.append
    }

    private var applyButtonTitle: String {
        if applicableCount > 0 {
            return String(format: String(localized: "Import %lld Changes"), Int64(applicableCount))
        }
        return String(localized: "Import Changes")
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Text(String(localized: "Post")).frame(width: 150, alignment: .leading)
            Text(String(localized: "Before/After")).frame(maxWidth: .infinity, alignment: .leading)
            Text(String(localized: "Action")).frame(width: 70, alignment: .leading)
            Spacer(minLength: 0)
        }
        .font(.system(size: 9.5, weight: .medium))
        .foregroundStyle(.tertiary)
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
        .frame(minWidth: 64)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
    }

    private func entryRow(_ entry: PromotionMetricsImportPlanCore.Entry) -> some View {
        HStack(spacing: 8) {
            Text(entry.postTitle.isEmpty ? String(localized: "Untitled") : entry.postTitle)
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(1)
                .frame(width: 150, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(snapshotSummary(entry.before)) → \(snapshotSummary(entry.after))")
                    .font(.system(size: 10, design: .monospaced))
                    .lineLimit(1)
                if !entry.notes.isEmpty {
                    Text(entry.notes.joined(separator: " · "))
                        .font(.system(size: 9))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(actionLabel(entry.action))
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(actionColor(entry.action))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(actionColor(entry.action).opacity(0.12)))
                .frame(width: 70, alignment: .leading)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("promotion.metrics.row")
    }

    private func snapshotSummary(_ snapshot: PromotionMetricsImportPlanCore.Snapshot?) -> String {
        guard let snapshot else { return "—" }
        func v(_ value: Int?) -> String { value.map(String.init) ?? "–" }
        return "\(v(snapshot.views))/\(v(snapshot.likes))/\(v(snapshot.comments))"
    }

    private func actionLabel(_ action: PromotionMetricsImportPlanCore.Action) -> String {
        switch action {
        case .replace: return String(localized: "Replace")
        case .append: return String(localized: "Append")
        case .unchanged: return String(localized: "Unchanged")
        case .invalid: return String(localized: "Invalid")
        }
    }

    private func actionColor(_ action: PromotionMetricsImportPlanCore.Action) -> Color {
        switch action {
        case .replace: return .orange
        case .append: return .green
        case .unchanged: return .secondary
        case .invalid: return .red
        }
    }

    private func receiptText(_ receipt: PromotionMetricsImportService.ApplyReceipt) -> String {
        String(format: String(localized: "Replaced %lld · appended %lld · unchanged %lld · skipped %lld"),
               Int64(receipt.replaced), Int64(receipt.appended),
               Int64(receipt.unchanged), Int64(receipt.skipped + receipt.unmatched))
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import Metrics")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText, .text]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            load(url)
        }
    }

    private func load(_ url: URL) {
        error = nil
        message = nil
        undoMessage = nil
        plan = nil
        receipt = nil
        let data = (try? Data(contentsOf: url)) ?? Data()
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
            ?? String(data: data, encoding: .isoLatin1)
        guard let text else {
            error = String(localized: "Could not read the file as text. Export it as UTF-8 CSV/TSV.")
            return
        }
        fileName = url.lastPathComponent
        isWorking = true
        let result = PromotionMetricsImportService.shared.preview(text: text)
        isWorking = false
        switch result {
        case .failure(let failure):
            error = failure.message
        case .success(let loaded):
            plan = loaded
            if !loaded.errors.isEmpty {
                error = loaded.errors.prefix(6).joined(separator: "\n")
            }
        }
    }

    private func applyCurrent() {
        guard let plan else { return }
        error = nil
        message = nil
        undoMessage = nil
        isWorking = true
        let result = PromotionMetricsImportService.shared.apply(
            planID: plan.planID, planHash: plan.planHash, confirm: true)
        isWorking = false
        switch result {
        case .failure(let failure):
            error = failure.message
        case .success(let applied):
            receipt = applied
            self.plan = nil
        }
    }

    private func undo() {
        error = nil
        isWorking = true
        let result = PromotionMetricsImportService.shared.undo(confirm: true)
        isWorking = false
        switch result {
        case .failure(let failure):
            error = failure.message
        case .success(let undone):
            receipt = nil
            undoMessage = String(format: String(localized: "Restored %lld post(s) to their previous metrics."),
                                 Int64(undone.restoredPosts))
        }
    }
}
