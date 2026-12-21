import AppKit
import SwiftUI

/// 运行 Trace 的文案/图标/状态样式（纯渲染辅助）。
nonisolated enum RunTraceText {
    static func kindLabel(_ kind: RunTraceCore.Kind) -> String {
        switch kind {
        case .scheduledRun: return String(localized: "Scheduled run")
        case .workflowRun: return String(localized: "Workflow run")
        case .chain: return String(localized: "Chain")
        case .job: return String(localized: "Job")
        case .approval: return String(localized: "Approval")
        case .artifact: return String(localized: "Artifact")
        }
    }

    static func kindIcon(_ kind: RunTraceCore.Kind) -> String {
        switch kind {
        case .scheduledRun: return "clock.arrow.circlepath"
        case .workflowRun: return "square.stack.3d.up"
        case .chain: return "link"
        case .job: return "wrench.and.screwdriver"
        case .approval: return "hand.raised"
        case .artifact: return "doc"
        }
    }

    static func statusLabel(_ status: RunTraceCore.Status) -> String {
        switch status {
        case .accepted: return String(localized: "Accepted")
        case .queued: return String(localized: "Queued")
        case .running: return String(localized: "Running")
        case .paused: return String(localized: "Paused")
        case .waitingApproval: return String(localized: "Waiting approval")
        case .waitingConfirmation: return String(localized: "Waiting confirmation")
        case .needsReview: return String(localized: "Needs review")
        case .succeeded: return String(localized: "Succeeded")
        case .failed: return String(localized: "Failed")
        case .cancelled: return String(localized: "Cancelled")
        case .interrupted: return String(localized: "Interrupted")
        case .missed: return String(localized: "Missed")
        case .stopped: return String(localized: "Stopped")
        case .skipped: return String(localized: "Skipped")
        case .missing: return String(localized: "Missing")
        }
    }

    static func statusColor(_ status: RunTraceCore.Status) -> Color {
        switch status {
        case .succeeded: return .green
        case .failed, .interrupted, .missing: return .red
        case .waitingApproval, .waitingConfirmation, .needsReview, .stopped, .paused:
            return .orange
        case .cancelled, .missed, .skipped: return .secondary
        case .accepted, .queued, .running: return .primary
        }
    }
}

/// 运行 Trace 只读面板（v0.9.33 W-03）：只渲染 `RunTraceCore.Trace`；
/// 不展示 prompt/context/output/receipt/log，不在此处猜关联。
struct RunTraceSheet: View {
    struct Presentation: Identifiable {
        let id = UUID()
        let title: String
        let trace: RunTraceCore.Trace?
        let errorText: String?

        init(title: String, trace: RunTraceCore.Trace) {
            self.title = title
            self.trace = trace
            self.errorText = nil
        }

        init(title: String, errorText: String) {
            self.title = title
            self.trace = nil
            self.errorText = errorText
        }
    }

    private struct Row: Identifiable {
        let node: RunTraceCore.Node
        let depth: Int
        let relation: String?
        var id: String { node.id }
    }

    private struct JobTarget: Identifiable {
        let id: UUID
    }

    let presentation: Presentation
    @Environment(\.dismiss) private var dismiss
    @State private var openJob: JobTarget?

    static func presentation(
        title: String,
        result: Result<RunTraceCore.Trace, RunTraceCore.QueryError>
    ) -> Presentation {
        switch result {
        case .success(let trace):
            return Presentation(title: title, trace: trace)
        case .failure(let error):
            return Presentation(title: title,
                                errorText: RunTraceService.message(for: error))
        }
    }

    private var rows: [Row] {
        guard let trace = presentation.trace else { return [] }
        let byID = Dictionary(uniqueKeysWithValues: trace.nodes.map { ($0.id, $0) })
        var children: [String: [(String, String)]] = [:]
        for edge in trace.edges {
            children[edge.from, default: []].append((edge.to, edge.relation))
        }
        var out: [Row] = []
        var visited = Set<String>()
        func visit(_ id: String, depth: Int, relation: String?) {
            guard depth < 64, !visited.contains(id), let node = byID[id] else { return }
            visited.insert(id)
            out.append(Row(node: node, depth: depth, relation: relation))
            for child in children[id] ?? [] {
                visit(child.0, depth: depth + 1, relation: child.1)
            }
        }
        for root in trace.roots { visit(root, depth: 0, relation: nil) }
        for node in trace.nodes where !visited.contains(node.id) {
            visit(node.id, depth: 0, relation: nil)
        }
        return out
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "point.3.connected.trianglepath.dotted",
            title: headerTitle,
            width: 680,
            height: 520,
            showsFooter: false,
            actions: {
                Button(String(localized: "Done")) { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("run.trace.done")
            },
            content: {
                if let trace = presentation.trace {
                    VStack(alignment: .leading, spacing: 8) {
                        if trace.truncated {
                            DesireSheetNotice(
                                kind: .warning,
                                message: String(localized: "Showing the first 64 nodes. Narrow the query or inspect a specific job for the rest."))
                        }
                        if !trace.missing.isEmpty {
                            DesireSheetNotice(
                                kind: .error,
                                message: String(format: String(localized: "%lld missing reference(s) — shown as Missing."),
                                                trace.missing.count))
                                .accessibilityIdentifier("run.trace.missing")
                        }
                        if rows.isEmpty {
                            DesireSheetEmptyState(
                                symbol: "point.3.connected.trianglepath.dotted",
                                title: String(localized: "No linked nodes yet."))
                        } else {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                    rowView(row, index: index)
                                }
                            }
                        }
                    }
                } else {
                    DesireSheetNotice(
                        kind: .info,
                        message: presentation.errorText ?? String(localized: "No matching run trace was found."))
                        .accessibilityIdentifier("run.trace.error")
                }
            },
            footer: { EmptyView() }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("run.trace.sheet")
        .sheet(item: $openJob) { target in
            JobDetailView(jobID: target.id)
        }
    }

    private var headerTitle: String {
        guard let trace = presentation.trace else { return presentation.title }
        let short = String(trace.traceID.uuidString.prefix(8))
        return String(format: String(localized: "Run Trace · %@"), short)
    }

    private static func jobID(from nodeID: String) -> UUID? {
        guard nodeID.hasPrefix("job:") else { return nil }
        return UUID(uuidString: String(nodeID.dropFirst("job:".count)))
    }

    @ViewBuilder
    private func rowView(_ row: Row, index: Int) -> some View {
        let node = row.node
        HStack(alignment: .top, spacing: 6) {
            if row.depth > 0 {
                Rectangle()
                    .fill(Color.clear)
                    .frame(width: CGFloat(min(row.depth, 12)) * 14, height: 1)
            }
            Image(systemName: RunTraceText.kindIcon(node.kind))
                .font(.system(size: 10))
                .foregroundStyle(RunTraceText.statusColor(node.status))
                .frame(width: 14)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(RunTraceText.kindLabel(node.kind))
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                    Text(node.title)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if row.node.isMissing {
                        Text(String(localized: "Missing reference"))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.red)
                    }
                    Spacer(minLength: 8)
                    Text(RunTraceText.statusLabel(node.status))
                        .font(.system(size: 9, weight: .medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(RunTraceText.statusColor(node.status).opacity(0.14)))
                        .foregroundStyle(RunTraceText.statusColor(node.status))
                }
                HStack(spacing: 6) {
                    if let relation = row.relation, !relation.isEmpty {
                        Text(relation)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    if let artifactPath = node.refs["artifactPath"], !artifactPath.isEmpty {
                        Button(String(localized: "Reveal")) {
                            NSWorkspace.shared.activateFileViewerSelecting(
                                [URL(fileURLWithPath: artifactPath)])
                        }
                        .controlSize(.mini)
                        .accessibilityIdentifier("trace.artifact.reveal.\(index)")
                    }
                    if node.kind == .job, let id = Self.jobID(from: node.id) {
                        Button(String(localized: "Open Job")) {
                            openJob = JobTarget(id: id)
                        }
                        .controlSize(.mini)
                        .accessibilityIdentifier("trace.job.open.\(index)")
                    }
                }
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Color.primary.opacity(node.isMissing ? 0.01 : 0.03)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trace.node.\(node.id)")
    }
}
