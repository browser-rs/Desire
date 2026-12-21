import AppKit
import SwiftUI

/// 运营发布审计包 Sheet（v0.9.42 P-14）：只读预览/导出/校验脱敏发布审计包。
struct PromotionPublicationAuditSheet: View {
    @ObservedObject private var publication = PromotionPublicationStore.shared
    @ObservedObject private var promotion = PromotionStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var fromDate: Date
    @State private var toDate: Date
    @State private var selectedAccountID: UUID?
    @State private var resultText: String?
    @State private var errorText: String?
    @State private var verifyReport: PromotionPublicationAuditCore.VerifyReport?
    @State private var verifyName: String = ""
    @State private var busy = false

    init() {
        let range = PromotionPublicationAuditService.defaultRange()
        _fromDate = State(initialValue: range.from)
        _toDate = State(initialValue: range.to)
    }

    private var preview: [String: Any] {
        PromotionPublicationAuditService.previewPayload(
            attempts: publication.attempts,
            from: fromDate, to: toDate, accountID: selectedAccountID)
    }

    private var summary: PromotionPublicationAuditCore.Summary? {
        guard (preview["ok"] as? Bool) == true,
              let raw = preview["summary"] as? [String: Any],
              let total = raw["total"] as? Int,
              let byState = raw["byState"] as? [String: Int] else { return nil }
        let ledger = raw["ledgerByStatus"] as? [String: Int] ?? [:]
        return PromotionPublicationAuditCore.Summary(
            total: total, byState: byState,
            verified: raw["verified"] as? Int ?? 0,
            outcomeUnknown: raw["outcomeUnknown"] as? Int ?? 0,
            pendingModeration: raw["pendingModeration"] as? Int ?? 0,
            rejected: raw["rejected"] as? Int ?? 0,
            invalidated: raw["invalidated"] as? Int ?? 0,
            needsApproval: raw["needsApproval"] as? Int ?? 0,
            ledgerByStatus: ledger)
    }

    private var previewError: String? {
        guard (preview["ok"] as? Bool) != true else { return nil }
        return preview["error"] as? String
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "doc.text.magnifyingglass",
            title: String(localized: "Publication Audit"),
            subtitle: String(localized: "Exported packs never include post title, body, cookies, headers or keys."),
            width: 680,
            height: 560,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("ops.audit.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 10) {
                        HStack(spacing: 10) {
                            DatePicker(String(localized: "From"), selection: $fromDate, displayedComponents: [.date])
                                .accessibilityIdentifier("ops.audit.from")
                            DatePicker(String(localized: "To"), selection: $toDate, displayedComponents: [.date])
                                .accessibilityIdentifier("ops.audit.to")
                            Picker(String(localized: "Account"), selection: $selectedAccountID) {
                                Text(String(localized: "All Accounts")).tag(Optional<UUID>.none)
                                ForEach(promotion.accounts) { account in
                                    Text(account.handle).tag(Optional(account.id))
                                }
                            }
                            .accessibilityIdentifier("ops.audit.account")
                        }
                    }
                    if let summary {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(String(format: String(localized: "%lld attempts · verified %lld · unknown %lld · pending %lld"),
                                            Int64(summary.total), Int64(summary.verified),
                                            Int64(summary.outcomeUnknown), Int64(summary.pendingModeration)))
                                    .font(.system(size: 12, weight: .semibold))
                                Text(String(format: String(localized: "rejected %lld · invalidated %lld · needs approval %lld · ledger unknown %lld"),
                                            Int64(summary.rejected), Int64(summary.invalidated),
                                            Int64(summary.needsApproval), Int64(summary.ledgerByStatus["unknown"] ?? 0)))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("ops.audit.preview")
                    } else {
                        DesireSheetEmptyState(
                            symbol: "doc.text.magnifyingglass",
                            title: previewError ?? String(localized: "No publication attempts in this period."))
                            .accessibilityIdentifier("ops.audit.preview")
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("ops.audit.error")
                    }
                    if let resultText {
                        DesireSheetNotice(kind: .info, message: resultText)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("ops.audit.result")
                    }
                    if let report = verifyReport {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Image(systemName: report.ok ? "checkmark.seal.fill" : "xmark.seal.fill")
                                        .foregroundStyle(report.ok ? Color.green : Color.red)
                                    Text(report.ok ? String(localized: "Audit Pack Verified") : String(localized: "Audit Pack Invalid"))
                                        .font(.system(size: 12, weight: .semibold))
                                    if !verifyName.isEmpty {
                                        Text(verifyName).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                if report.issues.isEmpty {
                                    Text(String(localized: "No issues found."))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    VStack(alignment: .leading, spacing: 3) {
                                        ForEach(Array(report.issues.enumerated()), id: \.offset) { _, issue in
                                            Text("\(issue.severity.uppercased()) · \(issue.code) · \(issue.path) — \(issue.detail)")
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundStyle(issue.severity == "error" ? Color.red : Color.orange)
                                                .textSelection(.enabled)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .accessibilityIdentifier("ops.audit.issues")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Export Audit Pack…")) { exportPack() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(busy || summary == nil)
                        .accessibilityIdentifier("ops.audit.export")
                    Button(String(localized: "Verify Pack…")) { verifyPack() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(busy)
                        .accessibilityIdentifier("ops.audit.verify")
                    if busy { ProgressView().controlSize(.small) }
                    Spacer()
                }
            }
        )
        .accessibilityIdentifier("ops.audit.sheet")
    }

    private func exportPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Export Here")
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        busy = true
        errorText = nil
        resultText = nil
        verifyReport = nil
        let start = fromDate
        let end = toDate
        let accountID = selectedAccountID
        Task { @MainActor in
            defer { busy = false }
            switch PromotionPublicationAuditService.export(
                attempts: publication.attempts, directory: directory.path, from: start, to: end, accountID: accountID) {
            case .failure(let error):
                errorText = "Error: \(error.rawValue)"
            case .success(let receipt):
                resultText = String(format: String(localized: "Exported %lld attempts · %lld files · %@"),
                                    Int64(receipt.entryCount), Int64(receipt.files.count), receipt.folderPath)
            }
        }
    }

    private func verifyPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Verify")
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        busy = true
        errorText = nil
        resultText = nil
        let payload = PromotionPublicationAuditService.verifyPayload(path: directory.path)
        verifyReport = decodeReport(payload)
        verifyName = directory.lastPathComponent
        busy = false
    }

    private func decodeReport(_ payload: [String: Any]) -> PromotionPublicationAuditCore.VerifyReport {
        let issuesRaw = payload["issues"] as? [[String: Any]] ?? []
        let issues = issuesRaw.map { row in
            PromotionPublicationAuditCore.VerifyIssue(
                severity: row["severity"] as? String ?? "error",
                code: row["code"] as? String ?? "invalid-manifest",
                path: row["path"] as? String ?? "",
                detail: row["detail"] as? String ?? "")
        }
        return PromotionPublicationAuditCore.VerifyReport(
            ok: payload["ok"] as? Bool ?? false,
            entryCount: payload["entryCount"] as? Int,
            summary: nil, entriesSHA256: payload["entriesSHA256"] as? String,
            issues: issues)
    }
}

/// 离屏快照夹具（`promotionpublicationaudit`）：固定摘要与校验结果，不读取真实 store。
struct PromotionPublicationAuditFixtureView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Publication Audit")).font(.headline)
                    Text(String(localized: "Exported packs never include post title, body, cookies, headers or keys."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered).controlSize(.small)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(String(format: String(localized: "%lld attempts · verified %lld · unknown %lld · pending %lld"),
                            Int64(6), Int64(4), Int64(1), Int64(1)))
                    .font(.system(size: 12, weight: .semibold))
                Text(String(format: String(localized: "rejected %lld · invalidated %lld · needs approval %lld · ledger unknown %lld"),
                            Int64(0), Int64(0), Int64(0), Int64(1)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            HStack(spacing: 8) {
                Button(String(localized: "Export Audit Pack…")) {}
                    .buttonStyle(.bordered).controlSize(.small)
                Button(String(localized: "Verify Pack…")) {}
                    .buttonStyle(.bordered).controlSize(.small)
            }
            Text(String(format: String(localized: "Exported %lld attempts · %lld files · %@"),
                        Int64(6), Int64(3), "/Archive/PublicationAudit-20261219-150000"))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                    Text(String(localized: "Audit Pack Verified")).font(.system(size: 12, weight: .semibold))
                    Text("PublicationAudit-20261219-150000").font(.caption).foregroundStyle(.secondary)
                }
                Text(String(localized: "No issues found.")).font(.caption).foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: 660, height: 430)
        .accessibilityIdentifier("ops.audit.sheet")
    }
}
