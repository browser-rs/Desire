import Foundation

extension AutomationServer {
    /// POST /conversations/fork (v0.9.46 A-18): write a fork with forkOrigin; does not switch live sessions.
    static func conversationFork(_ body: [String: Any]) -> [String: Any] {
        func fail(_ code: String) -> [String: Any] {
            ["ok": false, "code": code, "error": "Error: \(code)"]
        }
        guard let rawConversation = Self.string(body, "conversationID"),
              let conversationID = UUID(uuidString: rawConversation),
              let rawMessage = Self.string(body, "messageID"),
              let messageID = UUID(uuidString: rawMessage) else {
            return fail("invalid-input")
        }
        let store = AgentScheduler.shared.deliveryTarget?.conversationStore
            ?? AppState.live?.conversationStore ?? ConversationStore()
        guard let source = store.conversation(for: conversationID) else {
            return fail("not-found")
        }
        switch ConversationForkCore.makeBranch(source: source, messageID: messageID) {
        case .success(let branch):
            store.save(branch)
            return [
                "ok": true,
                "id": branch.id.uuidString,
                "title": branch.title,
                "parentConversationID": conversationID.uuidString,
                "parentMessageID": messageID.uuidString,
                "createdAt": ISO.string(from: branch.createdAt),
                "updatedAt": ISO.string(from: branch.updatedAt),
            ]
        case .failure(let failure):
            return fail(failure.rawValue)
        }
    }

    /// GET /conversations/lineage?id= (v0.9.46 A-18): read-only lineage summary.
    static func conversationLineage(_ query: [String: String]) -> [String: Any] {
        func failure(_ code: String) -> [String: Any] {
            ["ok": false, "code": code, "error": "Error: \(code)"]
        }
        guard let raw = query["id"], let id = UUID(uuidString: raw) else {
            return failure("invalid-input")
        }
        let store = AgentScheduler.shared.deliveryTarget?.conversationStore
            ?? AppState.live?.conversationStore ?? ConversationStore()
        guard let summary = ConversationForkCore.summary(for: id, in: store.conversations) else {
            return failure("not-found")
        }
        var out: [String: Any] = [
            "ok": true,
            "id": summary.currentID.uuidString,
            "isFork": summary.isFork,
            "parentMissing": summary.parentMissing,
            "rootID": summary.rootID.uuidString,
            "depth": summary.depth,
            "truncated": summary.truncated,
            "hasCycle": summary.hasCycle,
            "siblingCount": summary.siblingCount,
            "childrenCount": summary.childrenCount,
            "siblings": summary.siblings.map {
                ["id": $0.id.uuidString, "title": $0.title,
                 "isCurrent": $0.id == id] as [String: Any]
            },
            "path": ConversationForkCore.pathToRoot(id: id, in: store.conversations)
                .map(\.uuidString),
        ]
        if let parent = summary.parent {
            out["parent"] = ["id": parent.id.uuidString, "title": parent.title,
                             "available": true]
        } else {
            out["parent"] = NSNull()
        }
        if let index = summary.siblingIndex {
            out["siblingIndex"] = index
        } else {
            out["siblingIndex"] = NSNull()
        }
        if let origin = store.conversations.first(where: { $0.id == id })?.forkOrigin {
            var originDict: [String: Any] = [
                "parentConversationID": origin.parentConversationID.uuidString,
                "forkedAt": ISO.string(from: origin.forkedAt),
            ]
            if let parentMessageID = origin.parentMessageID {
                originDict["parentMessageID"] = parentMessageID.uuidString
            } else {
                originDict["parentMessageID"] = NSNull()
            }
            out["forkOrigin"] = originDict
        }
        return out
    }
}
