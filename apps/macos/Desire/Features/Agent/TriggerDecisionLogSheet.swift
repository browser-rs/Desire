import SwiftUI

private typealias Entry = TriggerDecisionLogCore.Entry

/// 触发决策日志窗口（v0.9.46 W-18）：本机脱敏、最多 200 条；按 surface 过滤、
/// 刷新/清空需确认。不展示/存储请求体、密钥或签名。
struct TriggerDecisionLogSheet: View {
    @Environment(\.appAccent) private var appAccent
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var log = TriggerDecisionLogStore.shared

    @State private var filter: SurfaceFilter = .all
    @State private var showClearConfirm = false

    private enum SurfaceFilter: String, CaseIterable, Identifiable {
        case all, task, workflow
        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: String(localized: "All")
            case .task: String(localized: "Tasks")
            case .workflow: String(localized: "Workflows")
            }
        }
    }

    private var entries: [Entry] {
        log.filtered(surface: filter == .all ? nil : filter.rawValue, limit: 200)
    }

    private var total: Int { log.entries.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet.clipboard")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(appAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Trigger Decisions"))
                        .font(.system(size: 13, weight: .semibold))
                    Text(String(localized: "Local, redacted, newest first · up to 200 entries"))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(String(format: String(localized: "%lld / %lld"), Int64(total), Int64(TriggerDecisionLogCore.maxEntries)))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            if let warning = log.loadWarning {
                Text(String(format: String(localized: "Decision log load warning: %@"), warning))
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("tasks.triggerLog.warning")
            }
            HStack(spacing: 6) {
                Picker(String(localized: "Filter"), selection: $filter) {
                    ForEach(SurfaceFilter.allCases) { item in
                        Text(item.label).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 210)
                Spacer()
                Button(String(localized: "Clear…")) { showClearConfirm = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(total == 0)
                    .accessibilityIdentifier("tasks.triggerLog.clear")
            }
            if entries.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.system(size: 18))
                        .foregroundStyle(.tertiary)
                    Text(String(localized: "No trigger decisions yet"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(String(localized: "Folder, feed, deep link and webhook trigger decisions appear here as local redacted entries."))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(entries, id: \.id) { entry in
                            row(entry)
                        }
                    }
                }
                .accessibilityIdentifier("tasks.triggerLog.list")
            }
            HStack {
                Spacer()
                Button(String(localized: "Done")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 640, height: 480)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert(String(localized: "Clear trigger decisions?"), isPresented: $showClearConfirm) {
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(String(localized: "Clear"), role: .destructive) {
                _ = log.clear()
            }
        } message: {
            Text(String(localized: "Removes all local trigger decision entries. Tasks, workflows and run history are not changed."))
        }
    }

    private func row(_ entry: Entry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(entry.at.formatted(.dateTime.month().day().hour().minute().second()))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 88, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(entry.targetName.isEmpty
                         ? String(localized: "Untitled")
                         : entry.targetName)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                    Text(entry.surface == TriggerDecisionLogCore.Surface.workflow
                         ? String(localized: "Workflow")
                         : String(localized: "Task"))
                        .font(.system(size: 8.5, weight: .medium))
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                        .foregroundStyle(.secondary)
                    Text(entry.source)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                HStack(spacing: 5) {
                    outcomeBadge(entry.outcome)
                    if let reason = entry.reasonCode, reason != entry.outcome {
                        Text(reason)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    if let detail = entry.detail {
                        Text(detail)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let runID = entry.runID {
                        Text(String(format: String(localized: "run %@"),
                                    String(runID.uuidString.prefix(8))))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
        .accessibilityIdentifier("tasks.triggerLog.row")
    }

    private func outcomeBadge(_ outcome: String) -> some View {
        let color: Color
        switch outcome {
        case TriggerDecisionLogCore.Outcome.fired,
             TriggerDecisionLogCore.Outcome.accepted,
             TriggerDecisionLogCore.Outcome.queued:
            color = .green
        case TriggerDecisionLogCore.Outcome.throttled,
             TriggerDecisionLogCore.Outcome.conditionsUnmet,
             TriggerDecisionLogCore.Outcome.filtered:
            color = .orange
        case TriggerDecisionLogCore.Outcome.signatureInvalid,
             TriggerDecisionLogCore.Outcome.signatureMissing,
             TriggerDecisionLogCore.Outcome.timestampInvalid,
             TriggerDecisionLogCore.Outcome.replayDetected,
             TriggerDecisionLogCore.Outcome.credentialsUnavailable,
             TriggerDecisionLogCore.Outcome.busy:
            color = .red
        default:
            color = .secondary
        }
        return Text(outcome)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.14)))
            .foregroundStyle(color)
    }
}
