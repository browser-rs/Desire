import SwiftUI

/// 离屏快照夹具（`operationsloop`）：固定分步运行结果在 init 备好。
struct OperationsLoopFixtureView: View {
    let run: OperationsRunCore.RunRecord

    init() {
        let started = Date(timeIntervalSince1970: 1_800_000_000)
        run = OperationsRunCore.RunRecord(
            id: UUID(uuidString: "88888888-8888-4888-8888-888888888888")!,
            dayKey: "2026-12-17", trigger: "manual", startedAt: started,
            finishedAt: started.addingTimeInterval(4), status: .completed,
            steps: [
                .init(id: "mention-1", kind: .mentionScan, targetName: "DuckDuckGo",
                      status: .changed, summary: "Scanned 1 source(s), +2",
                      counts: ["scanned": 1, "added": 2]),
                .init(id: "competitor-1", kind: .competitorCheck, targetName: "Market page",
                      status: .noChange, summary: "No competitor change",
                      counts: ["lines": 12]),
                .init(id: "attribution", kind: .attributionDelta, targetName: "Attribution",
                      status: .skipped, code: "not-signed-in", summary: "Not signed in"),
                .init(id: "todo", kind: .todoCollect, targetName: "Inbox",
                      status: .done, summary: "Operations: 3 item(s)",
                      counts: ["todo": 3, "overdue": 1]),
            ],
            warnings: [], notificationDelivered: true, interrupted: false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Operations daily loop"))
                        .font(.headline)
                    Text(OperationsRunCore.summaryLine(run))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Run now")) { }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(true)
            }
            ForEach(Array(run.steps.enumerated()), id: \.offset) { _, step in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: icon(step.status))
                        .font(.system(size: 11))
                        .foregroundStyle(color(step.status))
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(step.kind.label)
                                .font(.system(size: 11, weight: .semibold))
                            Text(step.targetName)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(step.status.rawValue)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(color(step.status))
                        }
                        Text(step.summary)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        if let code = step.code, !code.isEmpty {
                            Text(code)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                .accessibilityIdentifier("ops.loop.step.\(step.kind.rawValue)")
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("ops.loop.fixture")
    }

    private func icon(_ status: OperationsRunCore.StepStatus) -> String {
        switch status {
        case .done, .changed: "checkmark.circle.fill"
        case .noChange: "equal.circle"
        case .skipped: "minus.circle"
        case .failed, .blocked: "exclamationmark.triangle.fill"
        }
    }

    private func color(_ status: OperationsRunCore.StepStatus) -> Color {
        switch status {
        case .done, .changed: .green
        case .noChange, .skipped: .secondary
        case .failed, .blocked: .red
        }
    }
}
