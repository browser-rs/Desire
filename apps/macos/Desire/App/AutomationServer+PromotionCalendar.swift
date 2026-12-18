import Foundation

extension AutomationServer {
    static func promotionCalendarConflictsPayload() -> [String: Any] {
        PromotionCalendarConflictService.reportPayload()
    }

    static func promotionCalendarReschedulePreviewPayload(_ body: [String: Any]) -> [String: Any] {
        var postIDs: [UUID]?
        if let raw = body["postIDs"] {
            guard let list = raw as? [Any] else {
                return PromotionCalendarConflictService.failurePayload("invalid-input")
            }
            var ids: [UUID] = []
            for item in list {
                guard let text = item as? String,
                      let id = UUID(uuidString: text) else {
                    return PromotionCalendarConflictService.failurePayload("invalid-input")
                }
                ids.append(id)
            }
            postIDs = ids
        }
        let maxShift: Int
        if let raw = body["maxShiftDays"] {
            if let number = raw as? NSNumber {
                maxShift = number.intValue
            } else if let text = raw as? String, let value = Int(text) {
                maxShift = value
            } else {
                return PromotionCalendarConflictService.failurePayload("invalid-input")
            }
        } else {
            maxShift = PromotionCalendarConflictsCore.defaultMaxShiftDays
        }
        return PromotionCalendarConflictService.previewPayload(
            postIDs: postIDs, maxShiftDays: maxShift)
    }

    static func promotionCalendarRescheduleApplyPayload(_ body: [String: Any]) -> [String: Any] {
        guard (body["confirm"] as? Bool) == true else {
            return PromotionCalendarConflictService.failurePayload("confirm-required")
        }
        guard let raw = body["proposals"] as? [[String: Any]], !raw.isEmpty else {
            return PromotionCalendarConflictService.failurePayload("invalid-input")
        }
        var proposals: [(postID: UUID, date: Date)] = []
        for item in raw {
            guard let idText = Self.string(item, "postID"),
                  let id = UUID(uuidString: idText),
                  let dateText = Self.string(item, "plannedFor"),
                  let date = Self.promotionDate(dateText) else {
                return PromotionCalendarConflictService.failurePayload("invalid-input")
            }
            let day = Calendar.current.startOfDay(for: date)
            proposals.append((id, day))
        }
        return PromotionCalendarConflictService.applyPayload(
            proposals: proposals, confirm: true)
    }
}
