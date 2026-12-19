import SwiftUI

/// 离屏快照夹具（`workflowconfighistory`）：固定工作流/版本/diff，不读取真实 Store。
struct WorkflowConfigHistoryFixtureView: View {
    private let workflowID: UUID
    private let workflow: Workflow
    private let entries: [WorkflowConfigHistoryCore.Snapshot]

    init() {
        let id = UUID(uuidString: "11111111-2222-4333-8444-555555555555") ?? UUID()
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let steps: [Workflow.Step] = [
            Workflow.Step(kind: .navigate, url: "https://example.com/orders",
                          note: "Open orders"),
            Workflow.Step(kind: .input, selectors: ["#email"], value: "alice@example.com",
                          note: "Type the email"),
            Workflow.Step(kind: .click, selectors: ["text:Load more", "#more"],
                          note: "Click load more"),
        ]
        let inputs: [Workflow.Input] = [
            Workflow.Input(name: "order", description: "Order id", required: true),
            Workflow.Input(name: "note", description: "Internal note"),
        ]
        let current = Workflow(
            id: id, name: "Load more orders", host: "example.com",
            startURL: "https://example.com/orders",
            createdAt: base.addingTimeInterval(-86_400),
            updatedAt: base.addingTimeInterval(-120),
            steps: steps,
            offerOnVisit: true,
            inputs: inputs,
            webhook: Workflow.Webhook(
                token: "fixture-workflow-hook-token",
                enabled: true,
                signingEnabled: true,
                requireTimestamp: true,
                secretRef: "fixture-secret-ref"))

        let olderConfig = WorkflowConfigHistoryCore.Config(
            name: "Load orders", host: "example.com",
            startURL: "https://example.com/orders",
            steps: Array(steps.prefix(2)),
            offerOnVisit: false,
            inputs: nil,
            webhookEnabled: false)
        let middleConfig = WorkflowConfigHistoryCore.Config(
            name: "Load more orders", host: "example.com",
            startURL: "https://example.com/orders",
            steps: steps,
            offerOnVisit: false,
            inputs: [inputs[0]],
            webhookEnabled: true,
            signingEnabled: nil,
            requireTimestamp: nil)
        let older = WorkflowConfigHistoryCore.Snapshot(
            workflowID: id, capturedAt: base.addingTimeInterval(-7200),
            reason: .create, config: olderConfig)
        let middle = WorkflowConfigHistoryCore.Snapshot(
            workflowID: id, capturedAt: base.addingTimeInterval(-3600),
            reason: .change, config: middleConfig)
        workflowID = id
        workflow = current
        entries = [middle, older]
    }

    var body: some View {
        WorkflowConfigHistorySheet(workflowID: workflowID,
                                   injectedWorkflow: workflow,
                                   injectedEntries: entries)
    }
}
