import SwiftUI

/// 离屏快照夹具（v0.9.35 P-03）：固定互动上下文/阻塞/回复证据在 init 备好。
struct PromotionReplyFixtureView: View {
    let rows: [PromotionReplyDesk.Row]

    init() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let accountID = UUID(uuidString: "66666666-6666-4666-8666-666666666666")!
        let snapshot = InteractionEvidenceCore.AccountSnapshot(
            accountID: accountID, exists: true, active: true, bound: true, platform: "X")
        let snippet = PromotionInteraction(
            kind: .mention, platform: "X", author: "", text: "Search snippet mentions Desire",
            url: "https://example.com/hit/1",
            createdAt: now.addingTimeInterval(-600), updatedAt: now.addingTimeInterval(-600),
            accountID: accountID, sourceLabel: "DuckDuckGo", evidenceKind: "search-snippet")
        let thread = PromotionInteraction(
            kind: .comment, platform: "X", author: "Mia", text: "How do I use DPP opsReply safely?",
            url: "https://example.com/thread/1#comment-2",
            createdAt: now.addingTimeInterval(-1200), updatedAt: now.addingTimeInterval(-1200),
            accountID: accountID, threadURL: "https://example.com/thread/1",
            platformObjectID: "comment-2", authorHandle: "mia",
            evidenceKind: "thread-bound",
            replyEvidence: .init(kind: .dppFill, at: now, accountID: accountID,
                                 selector: "#dpp-reply", uniqueTarget: true, source: "dpp"))
        let replied = PromotionInteraction(
            kind: .comment, platform: "X", author: "Leo", text: "Marked manually",
            url: "https://example.com/thread/2#comment-1", status: .replied,
            reply: "Thanks!", createdAt: now.addingTimeInterval(-7200),
            updatedAt: now, repliedAt: now,
            accountID: accountID, evidenceKind: "thread-bound",
            replyEvidence: .init(kind: .manualMark, at: now, accountID: accountID, source: "user"))
        rows = PromotionReplyDesk.rows(interactions: [snippet, thread, replied], now: now, accountLookup: { _ in snapshot })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Inbox")).font(.headline)
            Text(String(localized: "Replied means marked by user/agent; there is no platform verification receipt."))
                .font(.caption).foregroundStyle(.secondary)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                let item = row.interaction
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.platform).font(.system(size: 10)).foregroundStyle(.secondary)
                        Text(item.author.isEmpty ? String(localized: "Author unknown (search snippet)") : item.author)
                            .font(.system(size: 11, weight: .semibold))
                        Text(row.context.level.rawValue)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.secondary)
                        if let evidence = row.evidence {
                            Text(evidence.kind.rawValue + " · not platform-verified")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(item.status.rawValue).font(.system(size: 9, weight: .medium))
                    }
                    Text(item.text).font(.system(size: 10.5))
                    if !row.blockers.isEmpty {
                        Text(row.blockers.joined(separator: " · "))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.red)
                    }
                    if !row.warnings.isEmpty {
                        Text(row.warnings.joined(separator: " · "))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.orange)
                    }
                }
                .padding(7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("ops.reply.fixture")
    }
}
