import Foundation

/// 触发决策日志纯逻辑（v0.9.46 W-18，Foundation-only）。
///
/// 只存脱敏摘要：固定 outcome/reasonCode + 安全 detail（调用方只传计数/固定短语）
/// + 目标名（截断）+ 可选 runID；绝不存请求体、header、签名、token、条件值或 prompt。
nonisolated enum TriggerDecisionLogCore {
    static let maxEntries = 200
    static let targetNameMax = 120
    static let detailMax = 160
    static let reasonCodeMax = 64

    enum Surface {
        static let task = "task"
        static let workflow = "workflow"
    }

    enum Source {
        static let folder = "folder"
        static let feed = "feed"
        static let deeplink = "deeplink"
        static let webhook = "webhook"
        static let schedule = "schedule"
        static let manual = "manual"
        static let unknown = "unknown"
    }

    enum Outcome {
        static let fired = "fired"
        static let queued = "queued"
        static let accepted = "accepted"
        static let throttled = "throttled"
        static let filtered = "filtered"
        static let conditionsUnmet = "conditions-unmet"
        static let signatureInvalid = "signature-invalid"
        static let signatureMissing = "signature-missing"
        static let timestampInvalid = "timestamp-invalid"
        static let replayDetected = "replay-detected"
        static let credentialsUnavailable = "credentials-unavailable"
        static let disabled = "disabled"
        static let busy = "busy"
        static let invalid = "invalid"
        static let ignored = "ignored"
    }

    struct Entry: Codable, Equatable, Sendable {
        let id: UUID
        let at: Date
        let surface: String
        let targetID: UUID
        let targetName: String
        let source: String
        let outcome: String
        let reasonCode: String?
        let detail: String?
        let runID: UUID?

        init(id: UUID = UUID(), at: Date = Date(), surface: String,
             targetID: UUID, targetName: String, source: String,
             outcome: String, reasonCode: String? = nil,
             detail: String? = nil, runID: UUID? = nil) {
            self.id = id
            self.at = at
            self.surface = surface
            self.targetID = targetID
            self.targetName = TriggerDecisionLogCore.sanitizedName(targetName)
            self.source = source
            self.outcome = outcome
            self.reasonCode = TriggerDecisionLogCore.sanitizedReasonCode(reasonCode)
            self.detail = TriggerDecisionLogCore.safeDetail(detail)
            self.runID = runID
        }
    }

    static func sanitizedName(_ raw: String) -> String {
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return String(collapsed.prefix(targetNameMax))
    }

    static func sanitizedReasonCode(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        guard !cleaned.isEmpty else { return nil }
        return String(cleaned.prefix(reasonCodeMax))
    }

    /// 安全 detail：去掉控制字符/换行/制表，折叠空白，截断到 160；空返回 nil。
    static func safeDetail(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var out = ""
        for scalar in raw.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                if scalar.value == 0x09 || scalar.value == 0x0A || scalar.value == 0x0D {
                    out.append(" ")
                }
                continue
            }
            out.unicodeScalars.append(scalar)
            if out.count >= detailMax * 2 { break }
        }
        let collapsed = out
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return String(collapsed.prefix(detailMax))
    }

    /// 新条目放最前；同 id 不重复；超上限丢最旧。
    static func append(_ entry: Entry, to entries: inout [Entry],
                       max: Int = maxEntries) {
        let cap = Swift.max(1, max)
        entries.removeAll { $0.id == entry.id }
        entries.insert(entry, at: 0)
        if entries.count > cap {
            entries.removeLast(entries.count - cap)
        }
    }

    static func filtered(_ entries: [Entry], surface: String? = nil,
                         targetID: UUID? = nil, limit: Int = 50) -> [Entry] {
        let cap = min(maxEntries, max(1, limit))
        return Array(entries.filter { entry in
            if let surface, !surface.isEmpty, entry.surface != surface { return false }
            if let targetID, entry.targetID != targetID { return false }
            return true
        }.prefix(cap))
    }

    static func summary(_ entries: [Entry]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for entry in entries {
            counts[entry.outcome, default: 0] += 1
        }
        return counts
    }
}
