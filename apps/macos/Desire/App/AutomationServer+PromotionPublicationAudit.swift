import Foundation

extension AutomationServer {
    private static func auditFailure(_ error: PromotionPublicationAuditCore.AuditError) -> [String: Any] {
        ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)"]
    }

    static func promotionPublicationAuditPreview(_ query: [String: String]) -> [String: Any] {
        var from: Date?
        var to: Date?
        if let raw = query["from"], !raw.isEmpty {
            guard let value = Double(raw), value.isFinite else {
                return auditFailure(.invalidInput)
            }
            from = Date(timeIntervalSince1970: value)
        }
        if let raw = query["to"], !raw.isEmpty {
            guard let value = Double(raw), value.isFinite else {
                return auditFailure(.invalidInput)
            }
            to = Date(timeIntervalSince1970: value)
        }
        var accountID: UUID?
        if let raw = query["accountID"], !raw.isEmpty {
            guard let id = UUID(uuidString: raw) else { return auditFailure(.invalidInput) }
            accountID = id
        }
        return PromotionPublicationAuditService.previewPayload(
            attempts: PromotionPublicationStore.shared.attempts,
            from: from, to: to, accountID: accountID)
    }

    static func promotionPublicationAuditExport(_ body: [String: Any]) -> [String: Any] {
        guard let directory = string(body, "directory"), !directory.isEmpty else {
            return auditFailure(.invalidInput)
        }
        func date(_ key: String) -> Date? {
            guard let number = body[key] as? NSNumber else { return nil }
            return Date(timeIntervalSince1970: number.doubleValue)
        }
        var accountID: UUID?
        if let raw = string(body, "accountID"), !raw.isEmpty {
            guard let id = UUID(uuidString: raw) else { return auditFailure(.invalidInput) }
            accountID = id
        }
        if body["from"] != nil && body["from"] is NSNull == false && date("from") == nil {
            return auditFailure(.invalidInput)
        }
        if body["to"] != nil && body["to"] is NSNull == false && date("to") == nil {
            return auditFailure(.invalidInput)
        }
        switch PromotionPublicationAuditService.export(
            attempts: PromotionPublicationStore.shared.attempts,
            directory: directory, from: date("from"), to: date("to"), accountID: accountID) {
        case .failure(let error): return auditFailure(error)
        case .success(let receipt): return receipt.bridgeJSON
        }
    }

    static func promotionPublicationAuditVerify(_ body: [String: Any]) -> [String: Any] {
        guard let path = string(body, "path"), !path.isEmpty else {
            return auditFailure(.invalidInput)
        }
        return PromotionPublicationAuditService.verifyPayload(path: path)
    }
}
