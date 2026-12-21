import SwiftUI

/// 一轮回复的折叠条：显示耗时 / 工具调用数；折叠时给出最终回复的预览。
/// 纯渲染，折叠状态由面板管理。
struct AgentTurnSummaryBar: View {
    let turn: AgentConversationTurn
    let replyPreview: String
    let isCollapsed: Bool
    let isStreaming: Bool
    let onToggle: () -> Void

    private var title: String {
        if isStreaming { return String(localized: "Working…") }
        if let elapsed = AgentConversationOutlineCore.durationText(turn.elapsed) {
            return String(format: String(localized: "Worked for %@"), elapsed)
        }
        return String(localized: "Response")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: onToggle) {
                HStack(spacing: 6) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 10)
                    Text(title)
                        .font(.system(size: 10.5, weight: .medium))
                    if turn.toolCallCount > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "wrench.and.screwdriver")
                                .font(.system(size: 9))
                            Text("\(turn.toolCallCount)")
                                .font(.system(size: 9.5, design: .monospaced))
                        }
                        .foregroundStyle(.tertiary)
                        .help(String(localized: "Tool calls"))
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(isCollapsed ? String(localized: "Expand") : String(localized: "Collapse"))
            .accessibilityIdentifier("agent.turn.toggle.\(turn.id.uuidString)")
            if isCollapsed {
                if !replyPreview.isEmpty {
                    Text(replyPreview)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("agent.turn.preview.\(turn.id.uuidString)")
                } else if !isStreaming {
                    Text(String(localized: "No text response."))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .accessibilityIdentifier("agent.turn.preview.\(turn.id.uuidString)")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(isCollapsed ? 0.045 : 0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.5)
        )
        .padding(.horizontal, 12)
    }
}
