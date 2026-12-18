import SwiftUI

/// 周报交付包核验结果（v0.9.38 P-10）：只读展示 manifest/文件/快照一致性核验。
struct PromotionReportPackVerifySheet: View {
    let fileName: String
    let report: PromotionReportPackVerifyCore.Report
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: report.ok ? "checkmark.seal.fill" : "xmark.seal.fill")
                    .foregroundStyle(report.ok ? Color.green : Color.red)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Report Pack Verification"))
                        .font(.headline)
                    Text(fileName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            HStack(spacing: 10) {
                Text(report.ok ? String(localized: "Verified") : String(localized: "Verification Failed"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(report.ok ? Color.green : Color.red)
                if let snapshotID = report.snapshotID {
                    Text(String(snapshotID.uuidString.prefix(12)))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Text(String(localized: "Files checked \(report.checkedFiles)/2"))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("promotion.reports.verify.result")
            Text(String(localized: "Missing \(report.missingCount) · Size \(report.sizeMismatchCount) · Hash \(report.hashMismatchCount) · Warnings \(report.warningCount) · Errors \(report.errorCount)"))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(report.errorCount > 0 ? Color.orange : Color.secondary)
            if report.issues.isEmpty {
                Text(String(localized: "No issues found in this report pack."))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(report.issues.enumerated()), id: \.offset) { _, issue in
                            HStack(alignment: .top, spacing: 8) {
                                Text(issue.severity == .error
                                     ? String(localized: "ERROR")
                                     : String(localized: "WARN"))
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(issue.severity == .error ? Color.red : Color.orange)
                                    .frame(width: 42, alignment: .leading)
                                Text(issue.code)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 150, alignment: .leading)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(issue.path)
                                        .font(.system(size: 10, design: .monospaced))
                                    Text(issue.detail)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                        }
                    }
                }
                .accessibilityIdentifier("promotion.reports.verify.file")
            }
        }
        .padding(16)
        .frame(width: 620, height: 460)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("promotion.reports.verify.sheet")
    }
}

/// 离屏快照夹具（`promotionreportverify`）：固定失败报告（缺失 + 哈希不一致 + warning）。
struct PromotionReportPackVerifyFixtureView: View {
    let report: PromotionReportPackVerifyCore.Report

    init() {
        let sid = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        report = PromotionReportPackVerifyCore.makeReport(issues: [
            .init(severity: .error, code: "hash-mismatch", path: "report.md",
                  detail: "file SHA-256 does not match manifest"),
            .init(severity: .error, code: "missing-file", path: "report.json",
                  detail: "required report pack file is missing"),
            .init(severity: .warning, code: "unexpected-file", path: "README.md",
                  detail: "extra file is not part of the report pack"),
        ], checkedFiles: 1, schema: PromotionReportPackVerifyCore.schema, snapshotID: sid)
    }

    var body: some View {
        PromotionReportPackVerifySheet(fileName: "PromotionReport-11111111-20261218-100000",
                                       report: report)
            .accessibilityIdentifier("promotion.reports.verify.fixture")
    }
}
