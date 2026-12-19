import AppKit
import SwiftUI

/// 离屏快照夹具（`approvalhistoryaudit`）：固定摘要与校验结果，不读取真实 store。
struct ApprovalHistoryAuditFixtureView: View {
    private static let total = 24
    private static let allowed = 9
    private static let denied = 8
    private static let held = 6
    private static let other = 1
    private static let withExplanation = 22
    private static let withoutExplanation = 2

    private var summaryText: String {
        String(
            format: String(localized: "%lld decisions · allowed %lld · denied %lld · held %lld · other %lld"),
            Int64(Self.total), Int64(Self.allowed), Int64(Self.denied),
            Int64(Self.held), Int64(Self.other))
    }

    private var sourceText: String {
        String(
            format: String(localized: "Sources: %@ · with explanation %lld · without %lld"),
            "policy 9 · ui 6 · hook 4 · other 5",
            Int64(Self.withExplanation), Int64(Self.withoutExplanation))
    }

    private var resultLine: String {
        String(
            format: String(localized: "Exported %lld approval entries · %lld files · %@"),
            Int64(Self.total), Int64(3), "/Archive/ApprovalAudit-20261219-150000")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Approval History Audit"))
                        .font(.headline)
                    Text(String(localized: "Exported packs keep only decision class, reason codes and policy context — never hook text, tool arguments or results."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            HStack(spacing: 10) {
                Text(String(localized: "From") + " 2026-11-19")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(String(localized: "To") + " 2026-12-19")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(String(localized: "Decision Class") + ": " + String(localized: "All Classes"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(summaryText)
                    .font(.system(size: 12, weight: .semibold))
                Text(sourceText)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            .accessibilityIdentifier("agent.approval.audit.preview")

            HStack(spacing: 8) {
                Button(String(localized: "Export Audit Pack…")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button(String(localized: "Verify Pack…")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            Text(resultLine)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("agent.approval.audit.result")

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Text(String(localized: "Audit Pack Verified"))
                        .font(.system(size: 12, weight: .semibold))
                    Text("ApprovalAudit-20261219-150000")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(String(localized: "No issues found."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            .accessibilityIdentifier("agent.approval.audit.issues")

            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: 720, height: 500)
        .accessibilityIdentifier("agent.approval.audit.sheet")
    }
}
