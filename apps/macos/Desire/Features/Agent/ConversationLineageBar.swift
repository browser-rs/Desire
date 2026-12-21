import SwiftUI

/// 当前分支会话的谱系导航条（v0.9.46 A-18）：来源父会话、分支序号、
/// 父会话/兄弟分支跳转。非分支会话不渲染。
struct ConversationLineageBar: View {
    @Environment(\.appAccent) private var appAccent
    let summary: ConversationForkCore.LineageSummary
    let onSelect: (UUID) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(appAccent)
            if let parent = summary.parent {
                Text(String(format: String(localized: "Forked from %@"), parent.title))
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else if summary.parentMissing {
                Text(String(localized: "Source conversation unavailable"))
                    .lineLimit(1)
            }
            if summary.hasCycle {
                Text(String(localized: "Invalid fork link"))
                    .foregroundStyle(.orange)
            }
            if summary.isFork, summary.siblingCount > 0 {
                Text(String(format: String(localized: "Branch %lld/%lld"),
                            Int64((summary.siblingIndex ?? 0) + 1),
                            Int64(summary.siblingCount)))
                    .monospacedDigit()
            }
            Spacer(minLength: 4)
            if let parent = summary.parent {
                Button(String(localized: "Parent")) { onSelect(parent.id) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(appAccent)
                    .help(String(localized: "Go to Parent"))
                    .accessibilityIdentifier("agent.lineage.parent")
            }
            if summary.siblingCount > 1, let index = summary.siblingIndex {
                Button {
                    let previous = (index - 1 + summary.siblingCount) % summary.siblingCount
                    onSelect(summary.siblings[previous].id)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.borderless)
                .help(String(localized: "Previous Sibling"))
                .accessibilityIdentifier("agent.lineage.prev")
                Button {
                    let next = (index + 1) % summary.siblingCount
                    onSelect(summary.siblings[next].id)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.borderless)
                .help(String(localized: "Next Sibling"))
                .accessibilityIdentifier("agent.lineage.next")
            }
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(appAccent.opacity(0.08))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.lineage.bar")
    }
}
