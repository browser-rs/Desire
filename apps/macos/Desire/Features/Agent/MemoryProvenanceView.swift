import SwiftUI

/// 事实来源/档案/站点/激活说明（v0.9.33 A-02）。纯渲染，供记忆行与快照共用。
struct MemoryProvenanceSummaryView: View {
    let factID: UUID
    let origin: MemoryProvenanceCore.Origin
    let sourceTitle: String?
    let sourceConversationID: UUID?
    let conversationAvailable: Bool
    let profileName: String
    let scope: String
    let activation: MemoryProvenanceCore.Activation
    let onOpenConversation: (() -> Void)?

    private var scopeLabel: String {
        let lowered = scope.lowercased()
        if lowered.isEmpty || lowered == "global" {
            return String(localized: "Global")
        }
        return String(localized: "Only on \(scope)")
    }

    private var originLine: String {
        switch origin {
        case .user:
            return String(localized: "Added by you")
        case .agentTool:
            return String(localized: "Saved by Agent tool")
        case .feedback:
            return String(localized: "Feedback lesson")
        case .importData:
            return String(localized: "Imported")
        case .conversation:
            if let sourceTitle, !sourceTitle.isEmpty {
                return String(localized: "From conversation “\(sourceTitle)”")
            }
            return String(localized: "From a conversation")
        case .unknown:
            return String(localized: "Source not recorded")
        }
    }

    private var activationNote: String? {
        switch activation {
        case .active, .unknown:
            return nil
        case .otherProfile:
            return String(localized: "Only available in another profile.")
        case .otherSite:
            return String(localized: "Not injected on the current site.")
        case .siteDisabled:
            return String(localized: "Site memory is disabled for this host.")
        case .pendingReview:
            return String(localized: "Waiting for review — not injected yet.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(originLine)
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
                .lineLimit(2)
            if sourceConversationID != nil {
                if conversationAvailable, let onOpenConversation {
                    Button(String(localized: "Open Conversation")) {
                        onOpenConversation()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 9.5))
                    .accessibilityIdentifier("memory.source.open.\(factID.uuidString)")
                } else if !conversationAvailable {
                    Text(String(localized: "Source conversation unavailable"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
            }
            Text(String(format: String(localized: "Profile: %@ · %@"),
                        profileName, scopeLabel))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            if let activationNote {
                Text(activationNote)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.orange.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memory.provenance.\(factID.uuidString)")
    }
}
