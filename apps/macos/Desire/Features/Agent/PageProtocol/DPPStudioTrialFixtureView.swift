import SwiftUI

/// Studio 动作计划与受限试跑区（v0.9.35 F-05）：只渲染计划/回执；出站动作无执行按钮。
struct DPPStudioActionPlanSection: View {
    let plans: [DPPStudioValidationCore.ActionPlan]
    let trialPlans: [String: DPPStudioActionPlanCore.Plan]
    let receipt: DPPStudioActionPlanCore.Receipt?
    let message: String?
    let runningAction: String?
    let onTrial: (String) -> Void
    var onExecute: ((String) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(String(localized: "Action plans (local trial fill or one-time approved local run)"))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            ForEach(Array(plans.enumerated()), id: \.offset) { _, action in
                let plan = trialPlans[action.name]
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(action.name)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                        Text(plan?.effectsClass.rawValue ?? action.effects ?? "unknown")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                        if plan?.requiresApproval == true {
                            Text(String(localized: "Requires approval"))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.orange)
                        }
                        Spacer(minLength: 4)
                        if plan?.canTrialInStudio == true {
                            Button(String(localized: "Trial Fill Locally")) { onTrial(action.name) }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .disabled(runningAction != nil)
                                .accessibilityIdentifier("dppstudio.trial.\(action.name)")
                        }
                        if let onExecute, plan?.effectsClass == .local,
                           !action.danger {
                            Button(String(localized: "Run Once Locally…")) { onExecute(action.name) }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                                .disabled(runningAction != nil)
                                .accessibilityIdentifier("dppstudio.execute.\(action.name)")
                        } else if plan?.requiresApproval == true || action.danger {
                            Text(String(localized: "Needs pageAction approval"))
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.orange)
                                .accessibilityIdentifier("dppstudio.plan.approval")
                        }
                    }
                    if let blockers = plan?.blockers, !blockers.isEmpty {
                        Text(blockers.joined(separator: " · "))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.red)
                    }
                    if let steps = plan?.steps, !steps.isEmpty {
                        Text(steps.map { "\($0.action) \($0.selector)" }.joined(separator: " → "))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(2)
                    }
                    if let hash = plan?.planHash {
                        Text(String(localized: "Plan hash: \(hash)"))
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(5)
                .background(RoundedRectangle(cornerRadius: 5)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
                .accessibilityIdentifier("dppstudio.action.\(action.name)")
            }
            if let receipt {
                let blockedCode = receipt.blockedCode ?? "failed"
                let status = receipt.ok
                    ? String(localized: "Trial filled \(receipt.filledSelectors.count) field(s) locally")
                    : String(localized: "Trial blocked: \(blockedCode)")
                Text(status + " · " + receipt.actionName + " · no submit/click")
                    .font(.system(size: 9.5))
                    .foregroundStyle(receipt.ok ? Color.secondary : Color.orange)
                    .accessibilityIdentifier("dppstudio.trial.receipt")
            }
            if let message, !message.isEmpty {
                Text(message)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("dppstudio.trial.message")
            }
        }
    }
}

/// 离屏快照夹具（`dppstudiotrial`）：固定 plan/receipt/blocked 行在 init 备好。
struct DPPStudioTrialFixtureView: View {
    let actions: [DPPStudioValidationCore.ActionPlan]
    let plans: [String: DPPStudioActionPlanCore.Plan]
    let receipt: DPPStudioActionPlanCore.Receipt

    init() {
        let host = "example.com"
        let url = "https://example.com/compose"
        let composeRun = "[{\"fill\":{\"#title\":\"Hello\"}},{\"fill\":{\"#body\":\"World\"}}]"
        let publishRun = "[{\"fill\":{\"#title\":\"Hello\"}},{\"click\":\"#submit\"}]"
        let composeInput = DPPStudioActionPlanCore.ActionInput(
            name: "opsCompose", effects: "local", danger: false, run: composeRun)
        let publishInput = DPPStudioActionPlanCore.ActionInput(
            name: "opsPublish", effects: "outbound", danger: false, run: publishRun)
        let targets: [String: DPPStudioActionPlanCore.TargetStatus] = [
            "#title": .visible, "#body": .visible, "#submit": .visible,
        ]
        let composePlan = DPPStudioActionPlanCore.plan(
            action: composeInput, host: host, pageURL: url,
            adapterHosts: [host], pageState: "ready", targetStates: targets)
        let publishPlan = DPPStudioActionPlanCore.plan(
            action: publishInput, host: host, pageURL: url,
            adapterHosts: [host], pageState: "ready", targetStates: targets)
        actions = [
            DPPStudioValidationCore.ActionPlan(
                name: "opsCompose", effects: "local", danger: false,
                steps: [
                    .init(index: 1, action: "fill", target: "#title", value: nil, note: nil),
                    .init(index: 2, action: "fill", target: "#body", value: nil, note: nil),
                ]),
            DPPStudioValidationCore.ActionPlan(
                name: "opsPublish", effects: "outbound", danger: false,
                steps: [
                    .init(index: 1, action: "fill", target: "#title", value: nil, note: nil),
                    .init(index: 2, action: "click", target: "#submit", value: nil, note: nil),
                ]),
        ]
        plans = ["opsCompose": composePlan, "opsPublish": publishPlan]
        receipt = DPPStudioActionPlanCore.Receipt(
            planHash: composePlan.planHash, actionName: "opsCompose",
            host: host, pageURL: url,
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            finishedAt: Date(timeIntervalSince1970: 1_800_000_001),
            filledSelectors: ["#title", "#body"], blockedCode: nil, ok: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "DPP Studio"))
                .font(.headline)
            Text(String(localized: "Studio trial is local fill-only; no clicks, submits, navigation or storage writes."))
                .font(.caption)
                .foregroundStyle(.secondary)
            DPPStudioActionPlanSection(
                plans: actions, trialPlans: plans, receipt: receipt,
                message: String(localized: "Trial filled 2 field(s) locally — nothing was clicked or submitted."),
                runningAction: nil, onTrial: { _ in },
                onExecute: { _ in })
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("dppstudio.trial.fixture")
    }
}
