import SwiftUI

/// 对话消息条（大纲导航）：左侧刻度对应每轮对话，悬停/点选显示预览卡片，
/// 点击由上层滚动到该轮并展开折叠。只持有悬停态，不直接操作 Store。
struct AgentMessageOutlineRail: View {
    let turns: [AgentConversationTurn]
    let selectedTurnID: UUID?
    let onSelect: (AgentConversationTurn) -> Void

    @State private var hoveredTurnID: UUID?

    private var activeTurnID: UUID? { hoveredTurnID ?? selectedTurnID }

    var body: some View {
        GeometryReader { geo in
            let count = turns.count
            let available = max(40, geo.size.height - 28)
            let spacing = count > 1
                ? min(10, max(1.5, available / CGFloat(count - 1)))
                : 0
            let tickHeight = min(2, max(1.5, spacing * 0.5))
            let total = count > 1 ? CGFloat(count - 1) * spacing : 0
            let startY = max(14, (geo.size.height - total) / 2)
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(Array(turns.enumerated()), id: \.element.id) { index, turn in
                    let active = activeTurnID == turn.id
                    let y = startY + CGFloat(index) * spacing
                    Button {
                        onSelect(turn)
                    } label: {
                        Capsule()
                            .fill(active ? Color.primary : Color.secondary.opacity(0.55))
                            .frame(width: active ? 15 : (turn.userMessageID != nil ? 10 : 7),
                                   height: active ? max(2.5, tickHeight + 0.5) : tickHeight)
                            .frame(width: 20, height: max(2, spacing))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .position(x: 10, y: y)
                    .onHover { inside in
                        if inside {
                            hoveredTurnID = turn.id
                        } else if hoveredTurnID == turn.id {
                            hoveredTurnID = nil
                        }
                    }
                    .accessibilityLabel(Text(turn.userPreview.isEmpty
                                             ? String(localized: "Untitled")
                                             : turn.userPreview))
                    .accessibilityIdentifier("agent.outline.tick.\(index)")
                }
                if let active = turns.first(where: { $0.id == activeTurnID }),
                   let idx = turns.firstIndex(where: { $0.id == active.id }) {
                    let y = startY + CGFloat(idx) * spacing
                    let cardY = max(6, min(geo.size.height - 116, y - 54))
                    AgentTurnPreviewCard(turn: active)
                        .frame(width: 300)
                        .offset(x: 26, y: cardY)
                        .zIndex(20)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
        }
        .frame(width: 20)
        .frame(maxHeight: .infinity)
        .animation(.hoverFast, value: hoveredTurnID)
        .animation(.hoverFast, value: selectedTurnID)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("agent.outline.rail")
    }
}

/// 消息条悬停/选中预览卡：用户提问首行 + 最终回复摘要 + 耗时/工具调用。
private struct AgentTurnPreviewCard: View {
    let turn: AgentConversationTurn

    private var accessibilitySummary: String {
        let parts = [turn.userPreview, turn.replyPreview].filter { !$0.isEmpty }
        return parts.isEmpty ? String(localized: "Untitled") : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(turn.userPreview.isEmpty
                 ? String(localized: "Untitled")
                 : turn.userPreview)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if !turn.replyPreview.isEmpty {
                Text(turn.replyPreview)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if turn.toolCallCount > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "wrench.and.screwdriver")
                            .font(.system(size: 9))
                        Text("\(turn.toolCallCount)")
                            .font(.system(size: 9.5, design: .monospaced))
                    }
                }
                if let elapsed = AgentConversationOutlineCore.durationText(turn.elapsed) {
                    Text(String(format: String(localized: "Worked for %@"), elapsed))
                }
                Spacer(minLength: 0)
                Text(String(localized: "Jump to turn"))
            }
            .font(.system(size: 9.5))
            .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilitySummary))
        .accessibilityIdentifier("agent.outline.preview")
    }
}
