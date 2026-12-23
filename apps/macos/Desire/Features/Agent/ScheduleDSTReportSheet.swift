import SwiftUI

/// DST 风险报告 Sheet（v0.9.51 W-23）：只读展示未来窗口内 gap/overlap 风险。
struct ScheduleDSTReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @State private var onlyRisks = false
    @State private var tasks: [ScheduleDSTService.TaskReport] = []
    @State private var truncated = false
    @State private var errorText: String?
    @State private var loaded = false

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.badge.exclamationmark",
            title: String(localized: "DST Report"),
            subtitle: String(localized: "Read-only preview of upcoming daylight-saving gaps and overlaps. Tasks are never changed."),
            width: 680,
            height: 600,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Toggle(String(localized: "Only risks"), isOn: $onlyRisks)
                            .toggleStyle(.checkbox)
                            .controlSize(.small)
                            .accessibilityIdentifier("agent.tasks.dstReport.onlyRisks")
                        Spacer()
                        if truncated {
                            Text(String(localized: "Showing first 200 tasks."))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.red)
                    } else if loaded && tasks.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 18))
                                .foregroundStyle(.secondary)
                            Text(String(localized: "No DST risks in the next 365 days."))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 30)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(Array(tasks.enumerated()), id: \.element.taskID) { index, item in
                                    taskRow(item, index: index)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
                .padding(.horizontal, 4)
                .onAppear { reload() }
                .onChange(of: onlyRisks) { _, _ in reload() }
            },
            footer: { EmptyView() }
        )
        .accessibilityIdentifier("agent.tasks.dstReport.sheet")
    }

    private func reload() {
        let result = ScheduleDSTService.reportAll(onlyRisks: onlyRisks)
        loaded = true
        if result.invalidDays {
            errorText = "invalid-days"
            tasks = []
        } else {
            errorText = nil
            tasks = result.tasks
            truncated = result.truncated
        }
    }

    private func riskLabel(_ level: ScheduleDSTCore.RiskLevel) -> String {
        switch level {
        case .high: return String(localized: "High risk")
        case .low: return String(localized: "Low")
        case .none: return String(localized: "None")
        }
    }

    private func riskColor(_ level: ScheduleDSTCore.RiskLevel) -> Color {
        switch level {
        case .high: return .orange
        case .low: return .secondary
        case .none: return .secondary
        }
    }

    @ViewBuilder
    private func taskRow(_ item: ScheduleDSTService.TaskReport, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(item.name.isEmpty ? String(localized: "Untitled") : item.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(item.report.timeZone)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Text(riskLabel(item.report.riskLevel))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(riskColor(item.report.riskLevel))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(riskColor(item.report.riskLevel).opacity(0.14)))
            }
            if item.report.riskLevel == .high {
                ForEach(Array(item.report.occurrences.enumerated()), id: \.offset) { _, occ in
                    if occ.classification == .gapShifted || occ.classification == .ambiguousFirst
                        || occ.classification == .ambiguousSecond {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.orange)
                            Text("\(occ.requestedLocal) → \(occ.actualLocal)")
                                .font(.system(size: 10.5, design: .monospaced))
                            Text(occ.classification.rawValue + (occ.deltaMinutes != 0 ? " (\(occ.deltaMinutes) min)" : ""))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else if !item.report.transitions.isEmpty {
                Text(String(format: String(localized: "Timezone transition in window: %lld"), Int64(item.report.transitions.count)))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            if item.report.fallbackUsed {
                Text(String(localized: "Unknown time zone — using this Mac's local time."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .accessibilityIdentifier("agent.tasks.dstReport.row.\(index)")
    }
}
