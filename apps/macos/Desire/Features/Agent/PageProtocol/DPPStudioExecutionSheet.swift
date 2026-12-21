import SwiftUI

/// DPP Studio 受控本地执行确认/回执界面（v0.9.36 F-07）。
struct DPPStudioExecutionSheet: View {
    let actionName: String
    let plan: DPPStudioExecutionCore.Plan
    let onApprove: () -> Void
    let onCancel: () -> Void
    @State private var confirmed = false

    init(actionName: String, plan: DPPStudioExecutionCore.Plan,
         onApprove: @escaping () -> Void, onCancel: @escaping () -> Void) {
        self.actionName = actionName
        self.plan = plan
        self.onApprove = onApprove
        self.onCancel = onCancel
        _confirmed = State(initialValue: false)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "hand.raised.fill",
            title: String(localized: "Review & Run Once"),
            subtitle: actionName,
            accent: .orange,
            width: 620,
            height: 460,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "This will run local steps on the current page once. Values stay hidden; no navigation, submit, upload or outbound action is allowed."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(plan.steps.enumerated()), id: \.offset) { _, step in
                                HStack(spacing: 8) {
                                    Text("\(step.index)")
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                        .frame(width: 18, alignment: .leading)
                                    Text(step.op.rawValue)
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .frame(width: 46, alignment: .leading)
                                    Text(step.selector)
                                        .font(.system(size: 10, design: .monospaced))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    if step.value != nil {
                                        Text(String(localized: "value hidden"))
                                            .font(.system(size: 9))
                                            .foregroundStyle(.tertiary)
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                    Text(String(localized: "Plan hash: \(plan.planHash)"))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .textSelection(.enabled)
                    DesireSectionCard(padding: 10) {
                        Toggle(String(localized: "I understand this changes page state and approve one local run"),
                               isOn: $confirmed)
                            .toggleStyle(.checkbox)
                            .font(.caption)
                            .accessibilityIdentifier("dppstudio.execute.confirm")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel"), action: onCancel)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Approve & Run Once"), action: onApprove)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(!confirmed || !plan.canApprove)
                        .accessibilityIdentifier("dppstudio.execute.approve")
                }
            }
        )
        .accessibilityIdentifier("dppstudio.execution.sheet")
    }

}

/// 离屏快照夹具（`dppstudioexecution`）：固定 plan/receipt。
struct DPPStudioExecutionFixtureView: View {
    let plan: DPPStudioExecutionCore.Plan
    let receipt: DPPStudioExecutionCore.Receipt

    init() {
        let run = "[{\"fill\":{\"#title\":\"Hello\"}},{\"select\":{\"#range\":\"7d\"}},{\"click\":\"#refresh\"}]"
        plan = DPPStudioExecutionCore.plan(
            actionName: "opsRefresh", effects: "local", danger: false, run: run,
            host: "example.com", pageURL: "https://example.com/compose",
            adapterHosts: ["example.com"], pageState: "ready",
            targetStates: ["#title": .visible, "#range": .visible, "#refresh": .visible])
        receipt = DPPStudioExecutionCore.Receipt(
            actionName: "opsRefresh", host: "example.com",
            pageURL: "https://example.com/compose", planHash: plan.planHash,
            ticketID: UUID(uuidString: "33333333-3333-4333-8333-333333333333"),
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            finishedAt: Date(timeIntervalSince1970: 1_800_000_001),
            steps: [
                .init(index: 1, op: "fill", selector: "#title", status: "ok", code: nil),
                .init(index: 2, op: "select", selector: "#range", status: "ok", code: nil),
                .init(index: 3, op: "click", selector: "#refresh", status: "ok", code: nil),
            ],
            postcondition: "not-configured", code: nil, ok: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(Color.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Review & Run Once"))
                        .font(.headline)
                    Text("\(plan.actionName) · \(plan.effectsClass) · \(plan.planHash)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(Array(plan.steps.enumerated()), id: \.offset) { _, step in
                HStack(spacing: 8) {
                    Text("\(step.index)").font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary).frame(width: 18, alignment: .leading)
                    Text(step.op.rawValue).font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .frame(width: 46, alignment: .leading)
                    Text(step.selector).font(.system(size: 10, design: .monospaced))
                    if step.value != nil {
                        Text(String(localized: "value hidden")).font(.system(size: 9)).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(5)
                .background(RoundedRectangle(cornerRadius: 5)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
            }
            Text(String(localized: "Receipt: \(receipt.ok ? "ok" : "blocked") · \((receipt.code ?? "none")) · postcondition \(receipt.postcondition)"))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(receipt.ok ? Color.secondary : Color.orange)
            Text(String(localized: "No values are stored in the receipt; outbound/persist/danger actions remain plan-only."))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("dppstudio.execution.fixture")
    }
}
