import SwiftUI

/// 恢复会话/标签生命周期摘要 Sheet（v0.9.33 B-01）。纯渲染外部传入的只读快照，
/// 激活动作只通过回调走现有的标签切换/唤醒路径。
struct TabLifecycleSheet: View {
    @Environment(\.dismiss) private var dismiss
    let report: TabLifecycleCore.Report
    let onActivate: (Int) -> Void

    private var summary: TabLifecycleCore.Counts { report.summary }

    var body: some View {
        DesireSheetScaffold(
            icon: "rectangle.stack.badge.person.crop",
            title: String(localized: "Tab Lifecycle"),
            subtitle: summaryLine,
            width: 620,
            height: 430,
            showsFooter: false,
            actions: {
                Button(String(localized: "Done")) { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("tabs.lifecycle.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if report.tabs.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "rectangle.stack",
                            title: String(localized: "No tabs in this window."))
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(report.tabs.enumerated()), id: \.offset) { index, row in
                                rowView(row)
                                if index < report.tabs.count - 1 {
                                    Divider().opacity(0.5)
                                }
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
                    }
                    Text(String(localized: "Waiting tabs keep their saved page state and load only when opened; reading this list never creates a web view."))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            },
            footer: { EmptyView() }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabs.lifecycle.sheet")
    }

    private var summaryLine: String {
        String(format: String(localized: "%lld loaded · %lld waiting to activate · %lld crashed"),
               summary.loaded, summary.waiting, summary.crashed)
    }

    private func rowView(_ row: TabLifecycleCore.Row) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Circle()
                .fill(stageColor(row.stage))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title.isEmpty ? String(localized: "Untitled Tab") : row.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    if !row.host.isEmpty {
                        Text(row.host)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Text(stageLabel(row.stage))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(stageColor(row.stage))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(stageColor(row.stage).opacity(0.10)))
                }
            }
            Spacer(minLength: 8)
            if row.selected {
                Text(String(localized: "Active"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("tabs.lifecycle.selected.\(row.id)")
            }
            if isWaiting(row.stage) || row.stage == .crashed {
                Button(String(localized: "Open")) {
                    onActivate(row.index)
                }
                .controlSize(.small)
                .accessibilityIdentifier("tabs.lifecycle.activate.\(row.id)")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabs.lifecycle.row.\(row.id)")
    }

    private func isWaiting(_ stage: TabLifecycleCore.Stage) -> Bool {
        stage == .waitingActivation || stage == .waitingNewTab
    }

    private func stageLabel(_ stage: TabLifecycleCore.Stage) -> String {
        switch stage {
        case .active:
            return String(localized: "Loaded")
        case .activeLoading:
            return String(localized: "Loading")
        case .backgroundLoaded:
            return String(localized: "Loaded in background")
        case .backgroundLoading:
            return String(localized: "Loading in background")
        case .waitingActivation:
            return String(localized: "Loads when opened")
        case .waitingNewTab:
            return String(localized: "New tab when opened")
        case .crashed:
            return String(localized: "Content process crashed")
        }
    }

    private func stageColor(_ stage: TabLifecycleCore.Stage) -> Color {
        switch stage {
        case .active, .backgroundLoaded: return .green
        case .activeLoading, .backgroundLoading: return .orange
        case .waitingActivation, .waitingNewTab: return .secondary
        case .crashed: return .red
        }
    }
}
