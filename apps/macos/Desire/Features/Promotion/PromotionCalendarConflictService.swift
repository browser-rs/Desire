import Foundation

/// 运营日历冲突体检与批量改期服务（v0.9.40 P-12）。
@MainActor
enum PromotionCalendarConflictService {
    struct ApplyOutcome {
        var updates: [(postID: UUID, date: Date)]
        var before: PromotionCalendarConflictsCore.Counts
        var after: PromotionCalendarConflictsCore.Counts
    }

    enum ApplyError: Error, Equatable {
        case confirmRequired
        case failed(code: String, remainingIssueIDs: [String])
    }

    private static var store: PromotionStore { PromotionStore.shared }

    static func report(now: Date = Date()) -> PromotionCalendarConflictsCore.Report {
        PromotionCalendarConflictsCore.report(
            posts: store.posts, campaigns: store.campaigns, now: now, calendar: .current)
    }

    static func preview(postIDs: [UUID]?, maxShiftDays: Int = PromotionCalendarConflictsCore.defaultMaxShiftDays,
                        now: Date = Date())
        -> Result<PromotionCalendarConflictsCore.SuggestResult, PromotionCalendarConflictsCore.SuggestFailure> {
        guard PromotionCalendarConflictsCore.maxShiftDaysRange.contains(maxShiftDays) else {
            return .failure(.invalidInput)
        }
        let targetIDs: [UUID]
        if let postIDs {
            guard !postIDs.isEmpty else { return .failure(.invalidInput) }
            targetIDs = postIDs
        } else {
            let report = report(now: now)
            let autoCodes: Set<PromotionCalendarConflictsCore.IssueCode> = [
                .samePlatformDay, .sameCampaignDay, .dailyDensity, .overdueDraft,
            ]
            var seen = Set<UUID>()
            var ids: [UUID] = []
            for issue in report.issues where issue.severity == .warning && autoCodes.contains(issue.code) {
                for id in issue.postIDs where seen.insert(id).inserted {
                    ids.append(id)
                }
            }
            guard !ids.isEmpty else {
                return .success(.init(proposals: [], unresolved: []))
            }
            targetIDs = ids
        }
        return PromotionCalendarConflictsCore.suggestReschedule(
            posts: store.posts, campaigns: store.campaigns, postIDs: targetIDs,
            now: now, maxShiftDays: maxShiftDays, calendar: .current)
    }

    static func apply(proposals: [(postID: UUID, date: Date)], confirm: Bool,
                      now: Date = Date()) -> Result<ApplyOutcome, ApplyError> {
        guard confirm else { return .failure(.confirmRequired) }
        let before = report(now: now).counts
        switch PromotionCalendarConflictsCore.applyReschedule(
            posts: store.posts, campaigns: store.campaigns,
            proposals: proposals, now: now, calendar: .current) {
        case .failure(let failure):
            switch failure {
            case .invalidInput:
                return .failure(.failed(code: "invalid-input", remainingIssueIDs: []))
            case .postNotFound:
                return .failure(.failed(code: "post-not-found", remainingIssueIDs: []))
            case .notDraft:
                return .failure(.failed(code: "not-draft", remainingIssueIDs: []))
            case .duplicatePost:
                return .failure(.failed(code: "duplicate-post", remainingIssueIDs: []))
            case .pastDate:
                return .failure(.failed(code: "past-date", remainingIssueIDs: []))
            case .conflictRemaining(let ids):
                return .failure(.failed(code: "conflict-remaining", remainingIssueIDs: ids))
            }
        case .success(let updatedPosts):
            let normalized = proposals.map { item -> (UUID, Date) in
                let day = Calendar.current.startOfDay(for: item.date)
                return (item.postID, day)
            }
            let changes = Dictionary(normalized, uniquingKeysWith: { first, _ in first })
            var updates: [(postID: UUID, date: Date)] = []
            for item in proposals {
                guard let post = updatedPosts.first(where: { $0.id == item.postID }),
                      let date = post.plannedFor else { continue }
                updates.append((item.postID, date))
            }
            _ = store.applyCalendarReschedule(changes, now: now)
            let after = report(now: now).counts
            return .success(ApplyOutcome(updates: updates, before: before, after: after))
        }
    }

    // MARK: - Bridge payloads

    static func message(for code: String) -> String {
        switch code {
        case "invalid-input": return String(localized: "The calendar request is invalid.")
        case "confirm-required": return String(localized: "Confirmation is required to apply reschedule changes.")
        case "post-not-found": return String(localized: "A selected draft no longer exists.")
        case "not-draft": return String(localized: "Only draft posts can be rescheduled here.")
        case "duplicate-post": return String(localized: "Each post can appear only once.")
        case "past-date": return String(localized: "The new date cannot be earlier than today.")
        case "conflict-remaining": return String(localized: "The proposed dates still have scheduling conflicts.")
        case "no-slot": return String(localized: "No conflict-free date was found within the shift limit.")
        case "write-failed": return String(localized: "Could not save the rescheduled drafts.")
        default: return code
        }
    }

    static func failurePayload(_ code: String, extra: [String: Any] = [:]) -> [String: Any] {
        var out: [String: Any] = [
            "ok": false, "code": code, "error": "Error: \(code)",
            "message": message(for: code),
        ]
        for (key, value) in extra { out[key] = value }
        return out
    }

    static func countsJSON(_ counts: PromotionCalendarConflictsCore.Counts) -> [String: Any] {
        ["warning": counts.warning, "info": counts.info, "total": counts.total]
    }

    static func dayString(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func issueJSON(_ issue: PromotionCalendarConflictsCore.Issue,
                          calendar: Calendar = .current) -> [String: Any] {
        var row: [String: Any] = [
            "id": issue.id,
            "code": issue.code.rawValue,
            "severity": issue.severity.rawValue,
            "postIDs": issue.postIDs.map(\.uuidString),
            "stepIDs": issue.stepIDs.map(\.uuidString),
            "messageKey": issue.messageKey,
            "params": issue.params,
        ]
        if let date = issue.date {
            row["date"] = date.timeIntervalSince1970
            row["dateISO"] = dayString(date, calendar: calendar)
        }
        if let platform = issue.platform { row["platform"] = platform }
        if let campaignID = issue.campaignID { row["campaignID"] = campaignID.uuidString }
        return row
    }

    static func reportPayload(now: Date = Date()) -> [String: Any] {
        let calendar = Calendar.current
        let report = report(now: now)
        return [
            "ok": true,
            "generatedAt": report.generatedAt.timeIntervalSince1970,
            "generatedAtISO": ISO8601DateFormatter().string(from: report.generatedAt),
            "counts": countsJSON(report.counts),
            "issues": report.issues.map { issueJSON($0, calendar: calendar) },
            "truncated": report.truncated,
        ]
    }

    static func previewPayload(postIDs: [UUID]?, maxShiftDays: Int) -> [String: Any] {
        switch preview(postIDs: postIDs, maxShiftDays: maxShiftDays) {
        case .failure(let failure):
            return failurePayload(failure.rawValue)
        case .success(let result):
            let calendar = Calendar.current
            let proposals: [[String: Any]] = result.proposals.map { proposal in
                var row: [String: Any] = [
                    "postID": proposal.postID.uuidString,
                    "title": proposal.title,
                    "platform": proposal.platform,
                    "toDate": proposal.toDate.timeIntervalSince1970,
                    "toDateISO": dayString(proposal.toDate, calendar: calendar),
                ]
                if let from = proposal.fromDate {
                    row["fromDate"] = from.timeIntervalSince1970
                    row["fromDateISO"] = dayString(from, calendar: calendar)
                } else {
                    row["fromDate"] = NSNull()
                    row["fromDateISO"] = NSNull()
                }
                if let shifted = proposal.shiftedDays {
                    row["shiftedDays"] = shifted
                } else {
                    row["shiftedDays"] = NSNull()
                }
                return row
            }
            let unresolved: [[String: Any]] = result.unresolved.map { item in
                [
                    "postID": item.postID.uuidString,
                    "title": item.title,
                    "code": item.code,
                ]
            }
            let before = report().counts
            return [
                "ok": true,
                "proposals": proposals,
                "unresolved": unresolved,
                "maxShiftDays": maxShiftDays,
                "beforeCounts": countsJSON(before),
            ]
        }
    }

    static func applyPayload(proposals: [(postID: UUID, date: Date)], confirm: Bool) -> [String: Any] {
        switch apply(proposals: proposals, confirm: confirm) {
        case .failure(let error):
            switch error {
            case .confirmRequired:
                return failurePayload("confirm-required")
            case .failed(let code, let remaining):
                var extra: [String: Any] = [:]
                if !remaining.isEmpty { extra["remainingIssueIDs"] = remaining }
                return failurePayload(code, extra: extra)
            }
        case .success(let outcome):
            let calendar = Calendar.current
            let updated: [[String: Any]] = outcome.updates.map { item in
                [
                    "postID": item.postID.uuidString,
                    "plannedFor": dayString(item.date, calendar: calendar),
                ]
            }
            return [
                "ok": true,
                "count": updated.count,
                "updated": updated,
                "conflictsBefore": countsJSON(outcome.before),
                "conflictsAfter": countsJSON(outcome.after),
            ]
        }
    }
}
