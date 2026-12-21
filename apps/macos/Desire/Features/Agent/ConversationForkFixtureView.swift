import SwiftUI

/// v0.9.46 A-18 离屏夹具：固定父子/三兄弟谱系 + 分支徽标 + 谱系条。
struct ConversationForkFixtureView: View {
    @Environment(\.appAccent) private var appAccent
    private let parentID = UUID(uuidString: "A0000000-0000-4000-8000-000000000001")!
    private let branch1 = UUID(uuidString: "A0000000-0000-4000-8000-000000000002")!
    private let branch2 = UUID(uuidString: "A0000000-0000-4000-8000-000000000003")!
    private let branch3 = UUID(uuidString: "A0000000-0000-4000-8000-000000000004")!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var summary: ConversationForkCore.LineageSummary {
        let siblings = [
            ConversationForkCore.SiblingRef(id: branch1, title: "Fork: 发布流程讨论", createdAt: now.addingTimeInterval(-3600), forkedAt: now.addingTimeInterval(-3600)),
            ConversationForkCore.SiblingRef(id: branch2, title: "Fork: 发布流程讨论（文案方向）", createdAt: now.addingTimeInterval(-1800), forkedAt: now.addingTimeInterval(-1800)),
            ConversationForkCore.SiblingRef(id: branch3, title: "Fork: 发布流程讨论（渠道试验）", createdAt: now.addingTimeInterval(-900), forkedAt: now.addingTimeInterval(-900)),
        ]
        return ConversationForkCore.LineageSummary(
            currentID: branch2,
            parent: .init(id: parentID, title: "发布流程讨论"),
            parentMissing: false,
            rootID: parentID,
            depth: 1,
            truncated: false,
            hasCycle: false,
            siblingIndex: 1,
            siblingCount: 3,
            siblings: siblings,
            childrenCount: 0,
            isFork: true)
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(String(localized: "Agent"))
                    .font(.system(size: 12, weight: .semibold))
                Text(String(localized: "Conversations"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 6) {
                    row(title: "发布流程讨论", subtitle: String(localized: "Root conversation"), branch: false, current: false)
                    row(title: "Fork: 发布流程讨论", subtitle: String(format: String(localized: "From: %@"), "发布流程讨论"), branch: true, current: false)
                    row(title: "Fork: 发布流程讨论（文案方向）", subtitle: String(format: String(localized: "From: %@"), "发布流程讨论"), branch: true, current: true)
                    row(title: "Fork: 发布流程讨论（渠道试验）", subtitle: String(format: String(localized: "From: %@"), "发布流程讨论"), branch: true, current: false)
                    row(title: "Fork: 已删除会话分支", subtitle: String(localized: "Source conversation unavailable"), branch: true, current: false)
                }
                Spacer()
                Text(String(localized: "Context menu: Go to Parent · Previous Sibling · Next Sibling"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(width: 300, alignment: .topLeading)
            .background(Color(nsColor: .controlBackgroundColor))
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                ConversationLineageBar(summary: summary, onSelect: { _ in })
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: "Fork: 发布流程讨论（文案方向）")
                        .font(.system(size: 15, weight: .semibold))
                    ForEach(0..<3, id: \.self) { index in
                        Text(verbatim: index == 0
                             ? "User: 帮我把发布文案拆成三版，先从温和版开始。"
                             : (index == 1 ? "Assistant: 已给出温和版与对比版两个方向。"
                                : "System: Forked — history above is a copy; new turns continue here."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
                    }
                    Spacer()
                }
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func row(title: String, subtitle: String, branch: Bool, current: Bool) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: current ? "bubble.left.fill" : "bubble.left")
                .font(.system(size: 11))
                .foregroundStyle(current ? appAccent : Color.secondary)
                .frame(width: 14)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 11.5, weight: current ? .semibold : .medium))
                        .lineLimit(1)
                    if branch {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.system(size: 9))
                            .foregroundStyle(appAccent)
                            .accessibilityIdentifier("agent.conversation.forkBadge")
                    }
                }
                Text(subtitle)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 5)
            .fill(current ? appAccent.opacity(0.10) : Color.clear))
    }
}
