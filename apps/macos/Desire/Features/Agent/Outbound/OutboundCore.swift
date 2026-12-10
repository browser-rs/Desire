import CryptoKit
import Foundation

/// 出站动作纯逻辑（v0.9.12 ②-1/③-1，Foundation-only）。
///
/// 出站永远不自动：`decide` 只会返回 `requireApproval` 或 `deny`，没有
/// `allow`。后台回合直接拒绝；黑名单/限频只额外拒绝。正文只用于审批卡，
/// 账本只存 contentHash。
nonisolated enum OutboundCore {
    enum Channel: String, Codable, Equatable, Sendable {
        case email
        case dppAction
    }

    enum Origin: Equatable, Sendable {
        case user
        case background
    }

    enum Status: String, Codable, Equatable, Sendable {
        case sent
        case denied
        case blocked
        case failed
        case unknown
    }

    struct Request: Codable, Equatable, Sendable {
        var channel: Channel
        var recipients: [String] = []
        var subject: String?
        /// 只用于审批卡/预览，最多 2000 字符；不写账本。
        var bodyPreview: String?
        var attachmentNames: [String] = []
        var host: String?
        var actionName: String?
        var pageURL: String?
        var contentHash: String = ""
    }

    struct Policy: Codable, Equatable, Sendable {
        /// 默认开：即使关闭限频，出站仍必须交互确认（decide 永远不返回 allow）。
        var enabled: Bool = true
        var emailHourlyLimit: Int = 20
        var emailDailyLimit: Int = 100
        var dppHourlyLimit: Int = 20
        var dppDailyLimit: Int = 100
        var blockedRecipients: [String] = []
        var blockedDomains: [String] = []
    }

    enum Decision: Equatable, Sendable {
        case notApplicable
        case requireApproval([String])
        case deny(String)
    }

    struct Record: Codable, Equatable, Identifiable, Sendable {
        var id: UUID = UUID()
        var createdAt: Date = Date()
        var channel: Channel
        var recipients: [String] = []
        var subject: String?
        var host: String?
        var actionName: String?
        var status: Status
        var contentHash: String = ""
        var errorCode: String?
    }

    // MARK: - 判定

    static func decide(_ request: Request, policy: Policy, records: [Record],
                       origin: Origin, now: Date = Date(),
                       calendar: Calendar = .current) -> Decision {
        guard origin == .user else {
            return .deny("Scheduled or background turns cannot send outbound actions; ask the user to approve interactively.")
        }
        let recipients = request.recipients.map(normalizedAddress)
        if let blocked = recipients.first(where: { address in
            isBlocked(address, policy: policy)
        }) {
            return .deny("Recipient '\(blocked)' is on your outbound block list.")
        }

        var reasons: [String] = []
        if recipients.isEmpty, request.channel == .email {
            reasons.append("No recipient was declared.")
        }
        if request.channel == .dppAction, let action = request.actionName {
            reasons.append("Page-declared \(action); destination is \(request.host ?? "unknown host").")
        }
        if let previous = records.first(where: {
            $0.status == .sent && !$0.contentHash.isEmpty
                && $0.contentHash == request.contentHash
                && abs($0.createdAt.timeIntervalSince(now)) <= 30
        }) {
            reasons.append("Duplicate send within 30s of \(previous.createdAt.formatted(date: .omitted, time: .shortened)); confirm this is intentional.")
        }

        if policy.enabled {
            let sent = records.filter {
                $0.status == .sent && $0.channel == request.channel
            }
            let hourAgo = now.addingTimeInterval(-3600)
            let dayStart = calendar.startOfDay(for: now)
            let hourlyCount = sent.filter { $0.createdAt >= hourAgo }.count
            let dailyCount = sent.filter { $0.createdAt >= dayStart }.count
            let (hourLimit, dayLimit) = limits(for: request.channel, policy: policy)
            if hourlyCount >= hourLimit {
                return .deny("Outbound rate limit reached: \(hourlyCount)/\(hourLimit) in the last hour for \(request.channel.rawValue).")
            }
            if dailyCount >= dayLimit {
                return .deny("Outbound daily limit reached: \(dailyCount)/\(dayLimit) for \(request.channel.rawValue).")
            }
        }
        return .requireApproval(reasons)
    }

    static func limits(for channel: Channel, policy: Policy) -> (hour: Int, day: Int) {
        switch channel {
        case .email: return (max(1, policy.emailHourlyLimit), max(1, policy.emailDailyLimit))
        case .dppAction: return (max(1, policy.dppHourlyLimit), max(1, policy.dppDailyLimit))
        }
    }

    static func normalizedAddress(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func isBlocked(_ address: String, policy: Policy) -> Bool {
        let value = normalizedAddress(address)
        guard !value.isEmpty else { return false }
        if policy.blockedRecipients.contains(where: { normalizedAddress($0) == value }) {
            return true
        }
        guard let domain = value.split(separator: "@").last.map(String.init) else { return false }
        return policy.blockedDomains.contains {
            let blocked = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return !blocked.isEmpty && (domain == blocked || domain.hasSuffix("." + blocked))
        }
    }

    static func contentHash(recipients: [String], subject: String?,
                            body: String?, actionName: String?, host: String?) -> String {
        let input = [
            recipients.map(normalizedAddress).sorted().joined(separator: ","),
            subject ?? "",
            body ?? "",
            actionName ?? "",
            host ?? "",
        ].joined(separator: "\u{1f}")
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 汇总/导出

    struct Summary: Equatable, Sendable {
        var sent: Int = 0
        var denied: Int = 0
        var blocked: Int = 0
        var failed: Int = 0
        var unknown: Int = 0
        var hourSent: Int = 0
        var daySent: Int = 0
    }

    static func summary(records: [Record], now: Date = Date(),
                        calendar: Calendar = .current) -> Summary {
        var out = Summary()
        let hourAgo = now.addingTimeInterval(-3600)
        let dayStart = calendar.startOfDay(for: now)
        for record in records {
            switch record.status {
            case .sent:
                out.sent += 1
                if record.createdAt >= hourAgo { out.hourSent += 1 }
                if record.createdAt >= dayStart { out.daySent += 1 }
            case .denied: out.denied += 1
            case .blocked: out.blocked += 1
            case .failed: out.failed += 1
            case .unknown: out.unknown += 1
            }
        }
        return out
    }

    static func csv(_ records: [Record]) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        var lines = ["createdAt,channel,recipients,subject,host,action,status,contentHash,errorCode"]
        for record in records {
            let fields = [
                formatter.string(from: record.createdAt),
                record.channel.rawValue,
                record.recipients.joined(separator: ";"),
                record.subject ?? "",
                record.host ?? "",
                record.actionName ?? "",
                record.status.rawValue,
                record.contentHash,
                record.errorCode ?? "",
            ]
            lines.append(fields.map(csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func csvField(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") else {
            return value
        }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: - DPP 预览

    /// 从 DPP action 的参数构造出站预览；敏感键只显示掩码。
    static func dppRequest(actionName: String, host: String?, pageURL: String?,
                           effects: String?, args: [String: Any]) -> Request {
        let sensitive = ["password", "passwd", "pass", "card", "cardnumber",
                         "cvv", "cvc", "otp", "token", "secret", "cookie"]
        var recipients: [String] = []
        var bodyParts: [String] = []
        var previewParts: [String] = []
        for key in args.keys.sorted() {
            let value = args[key]
            let text = String(describing: value ?? "")
            let lowered = key.lowercased()
            if sensitive.contains(where: { lowered.contains($0) }) {
                previewParts.append("\(key): ••••")
                continue
            }
            if ["to", "recipient", "email", "user"].contains(lowered),
               let address = value as? String {
                recipients.append(address)
                previewParts.append("\(key): \(address)")
                continue
            }
            if ["text", "body", "message", "content"].contains(lowered) {
                bodyParts.append(text)
            }
            if !text.isEmpty {
                previewParts.append("\(key): \(text.prefix(120))")
            }
        }
        let body = bodyParts.isEmpty ? nil : String(bodyParts.joined(separator: "\n").prefix(2000))
        return Request(
            channel: .dppAction,
            recipients: recipients,
            subject: actionName,
            bodyPreview: body,
            attachmentNames: [],
            host: host,
            actionName: actionName,
            pageURL: pageURL,
            contentHash: contentHash(recipients: recipients, subject: actionName,
                                     body: body, actionName: actionName, host: host))
    }
}
