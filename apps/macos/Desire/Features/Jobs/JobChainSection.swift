import AppKit
import SwiftUI

/// 作业面板里的「作业链」段（v0.9.21 ④-1）：每条链一张卡片——链名、状态、步骤圆点行、
/// 停因。停住的链有「从第 N 步继续…」，运行中的可取消；点「显示步骤」展开每一步的
/// 明细（类型、状态、参数，链到对应作业）。纯渲染：状态由 `JobChainRunner` 派生好
/// 传进来，动作经回调出去。
struct JobChainSection: View {
    let chains: [JobChainRunner.Snapshot]
    let onResume: (JobChainRunner.Snapshot) -> Void
    let onCancel: (JobChainRunner.Snapshot) -> Void
    let onOpenJob: (UUID) -> Void

    @State private var expanded: UUID?
    @Environment(\.appAccent) private var appAccent: Color

    /// 段里最多摆几张卡片；再多的只报个数（面板高度有限）。
    private static let visibleLimit = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .font(.system(size: 11))
                    .foregroundStyle(appAccent)
                Text("Job chains")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("\(chains.count)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("jobs.chains")
            VStack(spacing: 6) {
                ForEach(chains.prefix(Self.visibleLimit)) { chain in
                    card(chain)
                }
                if chains.count > Self.visibleLimit {
                    Text("+\(chains.count - Self.visibleLimit)")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func card(_ chain: JobChainRunner.Snapshot) -> some View {
        let isExpanded = expanded == chain.id
        // 无障碍标识给 E2E 用（标识不随界面语言变）。
        let key = chain.id.uuidString
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(chain.run.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(chain.run.state.label)
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(chain.run.state == .running
                        ? appAccent.opacity(0.16) : Color.primary.opacity(0.07)))
                    .foregroundStyle(chain.run.state == .running ? appAccent : .secondary)
                    .accessibilityIdentifier("jobs.chain.state.\(key)")
                Spacer()
                if let resumeFrom = chain.resumeFrom {
                    Button(String(localized: "Continue from step \(resumeFrom)…")) {
                        onResume(chain)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("jobs.chain.resume.\(key)")
                } else if chain.run.state == .running {
                    Button(String(localized: "Cancel chain")) {
                        onCancel(chain)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("jobs.chain.cancel.\(key)")
                }
            }
            HStack(spacing: 5) {
                ForEach(Array(chain.statuses.enumerated()), id: \.offset) { index, status in
                    Image(systemName: symbol(status))
                        .font(.system(size: 11))
                        .foregroundStyle(color(status))
                        .accessibilityLabel(String(localized: "Step \(index + 1): \(status.label)"))
                }
                Spacer()
                Button(isExpanded ? String(localized: "Hide steps") : String(localized: "Show steps")) {
                    expanded = isExpanded ? nil : chain.id
                }
                .buttonStyle(.plain)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("jobs.chain.steps.\(key)")
            }
            if chain.run.state == .stopped, let reason = chain.run.stopReason {
                Text(reason)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .accessibilityIdentifier("jobs.chain.reason.\(key)")
            }
            if isExpanded {
                Divider().opacity(0.35)
                ForEach(Array(chain.run.steps.enumerated()), id: \.offset) { index, step in
                    stepRow(index: index, step: step, chain: chain)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35)))
    }

    private func stepRow(index: Int, step: JobChainCore.Step,
                         chain: JobChainRunner.Snapshot) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(String(localized: "Step \(index + 1)"))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 56, alignment: .leading)
            Text(step.kind.label)
                .font(.system(size: 11))
            if chain.statuses.indices.contains(index) {
                Text(chain.statuses[index].label)
                    .font(.system(size: 10))
                    .foregroundStyle(chain.statuses[index] == .failed ? Color.red : Color.secondary)
                    .accessibilityIdentifier("jobs.chain.step.\(chain.id.uuidString).\(index + 1)")
            }
            Text(step.params.sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value)" }
                .joined(separator: "  "))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            if index < chain.run.startedJobIDs.count, let jobID = chain.run.startedJobIDs[index] {
                Button(String(localized: "View job")) {
                    onOpenJob(jobID)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("jobs.chain.job.\(chain.id.uuidString).\(index + 1)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Step \(index + 1)"))
    }

    private func symbol(_ status: JobChainCore.StepStatus) -> String {
        switch status {
        case .done: "checkmark.circle.fill"
        case .running: "arrow.triangle.2.circlepath"
        case .failed: "xmark.circle.fill"
        case .cancelled: "minus.circle.fill"
        case .pending: "circle"
        case .unknown: "questionmark.circle"
        }
    }

    private func color(_ status: JobChainCore.StepStatus) -> Color {
        switch status {
        case .done, .cancelled: .secondary
        case .running: appAccent
        case .failed: .red
        case .pending: Color.secondary.opacity(0.45)
        case .unknown: .orange
        }
    }
}
