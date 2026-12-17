import SwiftUI

/// 审批解释的原因文案与视图（v0.9.31 A-01）。只读展示真实 gate 快照。
nonisolated enum ApprovalDecisionReasonText {
    static func label(for code: ApprovalDecisionCore.ReasonCode) -> String {
        switch code {
        case .hookDenied: return String(localized: "Blocked by a user hook")
        case .injectionTaint: return String(localized: "Page injection taint requires confirmation")
        case .crossTurnTaint: return String(localized: "Cross-turn untrusted content requires confirmation")
        case .purchaseGuard: return String(localized: "Purchase guard requires confirmation")
        case .destructiveGuard: return String(localized: "Destructive action guard requires confirmation")
        case .fullAccess: return String(localized: "Full access mode allows this tool")
        case .readOnly: return String(localized: "Read-only tool")
        case .sitePolicyAllow: return String(localized: "Site rule allows this tool")
        case .sitePolicyDeny: return String(localized: "Site rule denies this tool")
        case .globalPolicyAllow: return String(localized: "Global rule allows this tool")
        case .globalPolicyDeny: return String(localized: "Global rule denies this tool")
        case .forceConfirm: return String(localized: "Force confirmation is on for this site")
        case .siteAutoOperate: return String(localized: "Site auto-operate allows this action")
        case .autoEdit: return String(localized: "Auto-edit access allows this action")
        case .guardReviewFlagged: return String(localized: "Guard review flagged this action")
        case .recoveredApproval: return String(localized: "Recovered approval")
        case .recoveredDenial: return String(localized: "Recovered denial")
        case .batchApproval: return String(localized: "Batch allowance for the rest of this turn")
        case .binaryAllowlist: return String(localized: "Command binary allowlist")
        case .whitelist: return String(localized: "Tool allowlist")
        case .dppSiteAllow: return String(localized: "DPP site action grant")
        case .dppSiteDeny: return String(localized: "DPP site action deny")
        case .dangerousRisk: return String(localized: "Dangerous action requires confirmation")
        case .defaultAsk: return String(localized: "No allow rule matched — confirmation required")
        }
    }

    static func summary(for explanation: ApprovalDecisionCore.Explanation) -> String {
        explanation.reasonCodes.map(label(for:)).joined(separator: " · ")
    }
}

/// 审批卡与历史共用的原因列表；`compact` 为历史行单行摘要。
struct ApprovalDecisionReasonsView: View {
    let explanation: ApprovalDecisionCore.Explanation
    var compact = false

    var body: some View {
        if compact {
            Text(ApprovalDecisionReasonText.summary(for: explanation))
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .accessibilityIdentifier("approval.decision.reasons")
        } else {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 9))
                    Text(String(localized: "Why this decision"))
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(.secondary)
                ForEach(explanation.reasonCodes, id: \.rawValue) { code in
                    Text("• " + ApprovalDecisionReasonText.label(for: code))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 5)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("approval.decision.reasons")
        }
    }
}
