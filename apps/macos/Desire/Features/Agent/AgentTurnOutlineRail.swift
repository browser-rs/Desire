import SwiftUI

/// 对话消息条（大纲导航）：左侧刻度对应每轮对话，悬停/点选显示预览卡片，
/// 点击由上层滚动到该轮并展开折叠。只持有悬停态，不直接操作 Store。
struct AgentMessageOutlineRail: View {
    let turns: [AgentConversationTurn]
    let selectedTurnID: UUID?
    let onSelect: (AgentConversationTurn) -> Void

    @State private var hoveredTurnID: UUID?
    private let railWidth: CGFloat = 28
    private let activeWidth: CGFloat = 24
    private let waveSigma: Double = 1.55

    private var activeTurnID: UUID? { hoveredTurnID ?? selectedTurnID }

    private var activeIndex: Int? {
        guard let activeTurnID else { return nil }
        return turns.firstIndex(where: { $0.id == activeTurnID })
    }

    var body: some View {
        GeometryReader { geo in
            let count = turns.count
            let available = max(40, geo.size.height - 28)
            let spacing: CGFloat = count > 0
                ? min(14, max(4, available / CGFloat(count)))
                : 14
            let total = CGFloat(count) * spacing
            let startY = max(14, (geo.size.height - total) / 2)
            ZStack(alignment: .topLeading) {
                Color.clear
                VStack(spacing: 0) {
                    ForEach(Array(turns.enumerated()), id: \.element.id) { index, turn in
                        let active = activeTurnID == turn.id
                        let wave: Double = {
                            guard let activeIndex else { return 0 }
                            let d = Double(abs(activeIndex - index))
                            return exp(-(d * d) / (2 * waveSigma * waveSigma))
                        }()
                        let baseWidth: CGFloat = turn.userMessageID != nil ? 7 : 5
                        let width = active
                            ? activeWidth
                            : baseWidth + (activeWidth - baseWidth) * CGFloat(wave)
                        let height = active ? 3.5 : 2 + 1.6 * CGFloat(wave)
                        Button {
                            onSelect(turn)
                        } label: {
                            Capsule()
                                .fill(active
                                      ? AnyShapeStyle(Color.primary)
                                      : AnyShapeStyle(Color.secondary.opacity(0.32 + 0.55 * wave)))
                                .frame(width: width, height: height)
                                .frame(width: railWidth, height: spacing, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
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
                }
                .frame(width: railWidth, height: total, alignment: .topLeading)
                .offset(y: startY)
                if let active = turns.first(where: { $0.id == activeTurnID }),
                   let idx = turns.firstIndex(where: { $0.id == active.id }) {
                    let y = startY + CGFloat(idx) * spacing + spacing / 2
                    let cardY = max(6, min(geo.size.height - 116, y - 54))
                    AgentTurnPreviewCard(turn: active)
                        .frame(width: 300)
                        .offset(x: railWidth + 2, y: cardY)
                        .zIndex(20)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(.spring(response: 0.30, dampingFraction: 0.72), value: activeTurnID)
        }
        .frame(width: railWidth)
        .frame(maxHeight: .infinity)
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
