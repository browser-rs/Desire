import Foundation

/// 出站政策/账本桥（v0.9.12 ②-1）。没有直接发送端点——发送只能走 Agent 审批。
extension AutomationServer {
    static func outboundPayload() -> [String: Any] {
        let store = OutboundStore.shared
        let summary = OutboundCore.summary(records: store.records)
        return [
            "ok": true,
            "policy": outboundPolicyDict(store.policy),
            "summary": [
                "sent": summary.sent, "denied": summary.denied,
                "blocked": summary.blocked, "failed": summary.failed,
                "unknown": summary.unknown,
                "hourSent": summary.hourSent, "daySent": summary.daySent,
            ],
            "records": store.records.map(outboundRecordDict),
        ]
    }

    static func updateOutboundPolicy(_ body: [String: Any]) -> [String: Any] {
        var policy = OutboundStore.shared.policy
        if let enabled = body["enabled"] as? Bool { policy.enabled = enabled }
        if let value = body["emailHourlyLimit"] as? Int { policy.emailHourlyLimit = value }
        if let value = body["emailDailyLimit"] as? Int { policy.emailDailyLimit = value }
        if let value = body["dppHourlyLimit"] as? Int { policy.dppHourlyLimit = value }
        if let value = body["dppDailyLimit"] as? Int { policy.dppDailyLimit = value }
        if let values = body["blockedRecipients"] as? [String] {
            policy.blockedRecipients = values
        }
        if let values = body["blockedDomains"] as? [String] {
            policy.blockedDomains = values
        }
        OutboundStore.shared.updatePolicy(policy)
        return ["ok": true, "policy": outboundPolicyDict(policy)]
    }

    static func checkOutbound(_ body: [String: Any]) -> [String: Any] {
        let channel: OutboundCore.Channel =
            (body["channel"] as? String)?.lowercased() == "dppAction" ? .dppAction : .email
        let recipients: [String]
        if let list = body["recipients"] as? [String] {
            recipients = list
        } else if let raw = body["to"] as? String {
            recipients = (try? ComposeEmailCore.parseAddresses(raw)) ?? []
        } else {
            recipients = []
        }
        let subject = body["subject"] as? String
        let bodyText = body["body"] as? String
        let host = body["host"] as? String
        let action = body["actionName"] as? String
        let request = OutboundCore.Request(
            channel: channel,
            recipients: recipients,
            subject: subject,
            bodyPreview: bodyText.map { String($0.prefix(2000)) },
            attachmentNames: [],
            host: host,
            actionName: action,
            pageURL: body["pageURL"] as? String,
            contentHash: OutboundCore.contentHash(
                recipients: recipients, subject: subject, body: bodyText,
                actionName: action, host: host))
        let origin: OutboundCore.Origin =
            (body["origin"] as? String)?.lowercased() == "background" ? .background : .user
        let decision = OutboundCore.decide(
            request, policy: OutboundStore.shared.policy,
            records: OutboundStore.shared.records, origin: origin)
        switch decision {
        case .notApplicable:
            return ["ok": true, "decision": "notApplicable"]
        case .deny(let reason):
            return ["ok": true, "decision": "deny", "reason": reason]
        case .requireApproval(let reasons):
            return ["ok": true, "decision": "requireApproval", "reasons": reasons]
        }
    }

    static func clearOutbound(_ body: [String: Any]) -> [String: Any] {
        guard body["confirm"] as? Bool == true else {
            return ["ok": false, "error": "confirm:true is required"]
        }
        OutboundStore.shared.clear()
        return ["ok": true]
    }

    static func outboundPolicyDict(_ policy: OutboundCore.Policy) -> [String: Any] {
        [
            "enabled": policy.enabled,
            "emailHourlyLimit": policy.emailHourlyLimit,
            "emailDailyLimit": policy.emailDailyLimit,
            "dppHourlyLimit": policy.dppHourlyLimit,
            "dppDailyLimit": policy.dppDailyLimit,
            "blockedRecipients": policy.blockedRecipients,
            "blockedDomains": policy.blockedDomains,
        ]
    }

    static func outboundRequestDict(_ request: OutboundCore.Request) -> [String: Any] {
        [
            "channel": request.channel.rawValue,
            "recipients": request.recipients,
            "subject": request.subject ?? NSNull(),
            "bodyPreview": request.bodyPreview ?? NSNull(),
            "attachmentNames": request.attachmentNames,
            "host": request.host ?? NSNull(),
            "actionName": request.actionName ?? NSNull(),
            "pageURL": request.pageURL ?? NSNull(),
            "contentHash": request.contentHash,
        ]
    }

    static func outboundRecordDict(_ record: OutboundCore.Record) -> [String: Any] {
        [
            "id": record.id.uuidString,
            "createdAt": ISO8601DateFormatter().string(from: record.createdAt),
            "channel": record.channel.rawValue,
            "recipients": record.recipients,
            "subject": record.subject ?? NSNull(),
            "host": record.host ?? NSNull(),
            "actionName": record.actionName ?? NSNull(),
            "status": record.status.rawValue,
            "contentHash": record.contentHash,
            "errorCode": record.errorCode ?? NSNull(),
        ]
    }
}
