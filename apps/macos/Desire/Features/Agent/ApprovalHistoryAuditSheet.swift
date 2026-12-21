import AppKit
import SwiftUI

/// 审批历史审计包 Sheet（v0.9.43 A-14）：按时间/工具/决定类别/来源筛选脱敏预览，
/// 导出审计包并只读校验。只读 `ApprovalPolicyStore.shared.history`，不改历史/规则。
struct ApprovalHistoryAuditSheet: View {
    @ObservedObject private var approvalStore = ApprovalPolicyStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var fromDate: Date
    @State private var toDate: Date
    @State private var toolFilter = ""
    @State private var classFilter = "all"
    @State private var sourceFilter = ""
    @State private var hostFilter = ""
    @State private var resultText: String?
    @State private var errorText: String?
    @State private var verifyReport: ApprovalHistoryAuditCore.VerifyReport?
    @State private var verifyName = ""

    init() {
        let range = ApprovalHistoryAuditService.defaultRange()
        _fromDate = State(initialValue: range.from)
        _toDate = State(initialValue: range.to)
    }

    private var currentFilter: ApprovalHistoryAuditCore.Filter {
        var filter = ApprovalHistoryAuditCore.Filter()
        filter.from = fromDate
        filter.to = toDate
        let tool = toolFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tool.isEmpty { filter.toolName = tool }
        if classFilter != "all",
           let cls = ApprovalHistoryAuditCore.DecisionClass(rawValue: classFilter) {
            filter.decisionClass = cls
        }
        let source = sourceFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        if !source.isEmpty { filter.source = source }
        let host = hostFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        if !host.isEmpty { filter.host = host }
        return filter
    }

    private var previewResult: Result<ApprovalHistoryAuditService.Preview,
                                       ApprovalHistoryAuditCore.AuditError> {
        ApprovalHistoryAuditService.previewReport(history: approvalStore.history,
                                                  filter: currentFilter)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "doc.text.magnifyingglass",
            title: String(localized: "Approval History Audit"),
            subtitle: String(localized: "Exported packs keep only decision class, reason codes and policy context — never hook text, tool arguments or results."),
            width: 760,
            height: 600,
            showsFooter: false,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("agent.approval.audit.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    filters
                    previewSection
                    actionRow
                    if let errorText {
                        Text(errorText)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("agent.approval.audit.error")
                    }
                    if let resultText {
                        Text(resultText)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("agent.approval.audit.result")
                    }
                    if let verifyReport {
                        verifySection(verifyReport)
                    }
                }
            },
            footer: { EmptyView() }
        )
        .accessibilityIdentifier("agent.approval.audit.sheet")
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                DatePicker(String(localized: "From"), selection: $fromDate,
                           displayedComponents: [.date])
                    .accessibilityIdentifier("agent.approval.audit.from")
                DatePicker(String(localized: "To"), selection: $toDate,
                           displayedComponents: [.date])
                    .accessibilityIdentifier("agent.approval.audit.to")
                Picker(String(localized: "Decision Class"), selection: $classFilter) {
                    Text(String(localized: "All Classes")).tag("all")
                    Text(String(localized: "Allowed")).tag("allowed")
                    Text(String(localized: "Denied")).tag("denied")
                    Text(String(localized: "Held")).tag("held")
                    Text(String(localized: "Other")).tag("other")
                }
                .accessibilityIdentifier("agent.approval.audit.class")
            }
            HStack(spacing: 10) {
                TextField(String(localized: "Tool"), text: $toolFilter)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("agent.approval.audit.tool")
                TextField(String(localized: "Source"), text: $sourceFilter)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("agent.approval.audit.source")
                TextField(String(localized: "Host"), text: $hostFilter)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("agent.approval.audit.host")
            }
        }
    }

    @ViewBuilder
    private var previewSection: some View {
        switch previewResult {
        case .failure(let error):
            Text(previewFailureText(error))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                .accessibilityIdentifier("agent.approval.audit.preview")
        case .success(let preview):
            previewCard(preview)
        }
    }

    private func previewFailureText(_ error: ApprovalHistoryAuditCore.AuditError) -> String {
        if error == .invalidPeriod {
            return String(localized: "This period is invalid or longer than 366 days.")
        }
        return String(format: String(localized: "Approval audit preview failed: %@"), error.rawValue)
    }

    private func previewCard(_ preview: ApprovalHistoryAuditService.Preview) -> some View {
        let summary = preview.summary
        let sourceText = summary.bySource.keys.sorted()
            .map { "\($0) \(summary.bySource[$0] ?? 0)" }
            .joined(separator: " · ")
        let bodyText: String
        if preview.entryCount == 0 {
            bodyText = String(localized: "No matching approval history in this period.")
        } else {
            bodyText = String(
                format: String(localized: "%lld decisions · allowed %lld · denied %lld · held %lld · other %lld"),
                Int64(summary.total),
                Int64(summary.byClass["allowed"] ?? 0),
                Int64(summary.byClass["denied"] ?? 0),
                Int64(summary.byClass["held"] ?? 0),
                Int64(summary.byClass["other"] ?? 0))
        }
        return VStack(alignment: .leading, spacing: 5) {
            Text(bodyText)
                .font(.system(size: 12, weight: .semibold))
            if preview.entryCount > 0 {
                Text(String(
                    format: String(localized: "Sources: %@ · with explanation %lld · without %lld"),
                    sourceText.isEmpty ? "—" : sourceText,
                    Int64(summary.withExplanation),
                    Int64(summary.withoutExplanation)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
        .accessibilityIdentifier("agent.approval.audit.preview")
    }

    private var actionRow: some View {
        HStack(spacing: 8) {
            Button(String(localized: "Export Audit Pack…")) { exportPack() }
                .accessibilityIdentifier("agent.approval.audit.export")
            Button(String(localized: "Verify Pack…")) { verifyPack() }
                .accessibilityIdentifier("agent.approval.audit.verify")
            Spacer()
        }
    }

    private func verifySection(_ report: ApprovalHistoryAuditCore.VerifyReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: report.ok ? "checkmark.seal.fill" : "xmark.seal.fill")
                    .foregroundStyle(report.ok ? Color.green : Color.red)
                Text(report.ok
                     ? String(localized: "Audit Pack Verified")
                     : String(localized: "Audit Pack Invalid"))
                    .font(.system(size: 12, weight: .semibold))
                if !verifyName.isEmpty {
                    Text(verifyName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if report.issues.isEmpty {
                Text(String(localized: "No issues found."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(report.issues.enumerated()), id: \.offset) { _, issue in
                            Text("\(issue.severity.uppercased()) · \(issue.code) · \(issue.path) — \(issue.detail)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(issue.severity == "error" ? Color.red : Color.orange)
                                .textSelection(.enabled)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 110)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
        .accessibilityIdentifier("agent.approval.audit.issues")
    }

    private func exportPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Export Here")
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        errorText = nil
        resultText = nil
        verifyReport = nil
        let filter = currentFilter
        switch ApprovalHistoryAuditService.export(history: approvalStore.history,
                                                  directory: directory.path, filter: filter) {
        case .failure(let error):
            errorText = "Error: \(error.rawValue)"
        case .success(let receipt):
            resultText = String(
                format: String(localized: "Exported %lld approval entries · %lld files · %@"),
                Int64(receipt.entryCount), Int64(receipt.files.count), receipt.folderPath)
        }
    }

    private func verifyPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Verify")
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        errorText = nil
        resultText = nil
        let report = ApprovalHistoryAuditService.verifyReport(path: directory.path)
        verifyReport = report
        verifyName = directory.lastPathComponent
        if report.ok {
            resultText = String(
                format: String(localized: "Verify: PASS (warnings %lld)"),
                Int64(report.warnings))
        } else {
            resultText = String(
                format: String(localized: "Verify: FAIL (issues %lld)"),
                Int64(report.issues.count))
        }
    }
}
