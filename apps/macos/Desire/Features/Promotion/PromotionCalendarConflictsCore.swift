import Foundation

/// 运营日历冲突体检与批量改期纯逻辑（v0.9.40 P-12，Foundation-only，进 harness）。
///
/// 只读报告 + 改期建议/应用计算：不读写盘、不发网络、不改发布状态。
nonisolated enum PromotionCalendarConflictsCore {
    static let maxIssues = 200
    static let dailyDraftLimit = 5
    static let defaultMaxShiftDays = 14
    static let maxShiftDaysRange = 1...30
    static let maxReschedulePosts = 100

    enum Severity: String, Codable, Equatable, Sendable {
        case warning
        case info

        fileprivate var rank: Int { self == .warning ? 0 : 1 }
    }

    enum IssueCode: String, Codable, Equatable, Sendable {
        case samePlatformDay = "same-platform-day"
        case sameCampaignDay = "same-campaign-day"
        case dailyDensity = "daily-density"
        case campaignStartCollision = "campaign-start-collision"
        case runbookPublishUnscheduled = "runbook-publish-unscheduled"
        case overdueDraft = "overdue-draft"
        case overdueRunbook = "overdue-runbook"
        case unscheduledDraft = "unscheduled-draft"
    }

    struct Issue: Identifiable, Equatable, Sendable {
        var id: String
        var code: IssueCode
        var severity: Severity
        var date: Date?
        var platform: String?
        var campaignID: UUID?
        var postIDs: [UUID]
        var stepIDs: [UUID]
        var messageKey: String
        var params: [String: String]
    }

    struct Counts: Equatable, Sendable {
        var warning: Int = 0
        var info: Int = 0
        var total: Int { warning + info }
    }

    struct RuleConfig: Equatable, Sendable {
        var dailyDraftLimit: Int = PromotionCalendarConflictsCore.dailyDraftLimit
        var maxIssues: Int = PromotionCalendarConflictsCore.maxIssues
    }

    struct Report: Equatable, Sendable {
        var generatedAt: Date
        var issues: [Issue]
        var counts: Counts
        var truncated: Bool
    }

    struct Proposal: Identifiable, Equatable, Sendable {
        var postID: UUID
        var title: String
        var platform: String
        var fromDate: Date?
        var toDate: Date
        var shiftedDays: Int?
        var id: UUID { postID }
    }

    struct Unresolved: Equatable, Sendable {
        var postID: UUID
        var title: String
        var code: String
    }

    struct SuggestResult: Equatable, Sendable {
        var proposals: [Proposal]
        var unresolved: [Unresolved]
    }

    enum SuggestFailure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case postNotFound = "post-not-found"
        case notDraft = "not-draft"
    }

    enum ApplyFailure: Error, Equatable, Sendable {
        case invalidInput
        case postNotFound(UUID)
        case notDraft(UUID)
        case duplicatePost(UUID)
        case pastDate(UUID)
        case conflictRemaining([String])

        var code: String {
            switch self {
            case .invalidInput: "invalid-input"
            case .postNotFound: "post-not-found"
            case .notDraft: "not-draft"
            case .duplicatePost: "duplicate-post"
            case .pastDate: "past-date"
            case .conflictRemaining: "conflict-remaining"
            }
        }
    }

    // MARK: - Report

    static func report(posts: [PromotionPost], campaigns: [PromotionCampaign],
                       now: Date = Date(), calendar: Calendar = .current,
                       config: RuleConfig = .init()) -> Report {
        let today = calendar.startOfDay(for: now)
        let drafts = posts.filter { $0.status == .draft }
        var all: [Issue] = []

        // 1-3：草稿排期类冲突（同一套实现供 apply 复验）。
        all.append(contentsOf: schedulingIssues(
            posts: posts, campaigns: campaigns, calendar: calendar,
            dailyLimit: config.dailyDraftLimit))

        // 4. 战役开始日撞车
        var startsByDay: [Date: [PromotionCampaign]] = [:]
        for campaign in campaigns where campaign.status.isOpen {
            guard let start = campaign.startsAt else { continue }
            startsByDay[calendar.startOfDay(for: start), default: []].append(campaign)
        }
        for (day, list) in startsByDay where list.count >= 2 {
            let sorted = list.sorted { $0.id.uuidString < $1.id.uuidString }
            let ids = sorted.map(\.id.uuidString)
            all.append(Issue(
                id: issueID(.campaignStartCollision, tokens: ids),
                code: .campaignStartCollision, severity: .warning, date: day,
                platform: nil, campaignID: sorted.first?.id,
                postIDs: [], stepIDs: [],
                messageKey: messageKey(.campaignStartCollision),
                params: ["campaignIDs": ids.joined(separator: ","),
                         "count": "\(sorted.count)"]))
        }

        // 5-7：Runbook / 过期检查
        for campaign in campaigns where campaign.status.isOpen {
            guard let start = campaign.startsAt else { continue }
            for step in campaign.runbook ?? [] {
                let complete = PromotionRunbook.isComplete(
                    step, campaignID: campaign.id, posts: posts)
                let stepDate = PromotionRunbook.date(for: step, start: start, calendar: calendar)
                let stepDay = calendar.startOfDay(for: stepDate)
                let platform = step.platform.trimmingCharacters(in: .whitespacesAndNewlines)
                if step.kind == .publish, !complete, stepDay >= today {
                    let covered = drafts.contains { draft in
                        guard draft.campaignID == campaign.id,
                              let planned = draft.plannedFor,
                              calendar.startOfDay(for: planned) == stepDay else { return false }
                        if platform.isEmpty { return true }
                        return normalizedPlatform(draft.platform) == normalizedPlatform(platform)
                    }
                    if !covered {
                        all.append(Issue(
                            id: issueID(.runbookPublishUnscheduled,
                                        tokens: [campaign.id.uuidString, step.id.uuidString]),
                            code: .runbookPublishUnscheduled, severity: .warning,
                            date: stepDay, platform: platform.isEmpty ? nil : platform,
                            campaignID: campaign.id, postIDs: [], stepIDs: [step.id],
                            messageKey: messageKey(.runbookPublishUnscheduled),
                            params: ["count": "1"]))
                    }
                }
                if !complete, stepDay < today {
                    all.append(Issue(
                        id: issueID(.overdueRunbook,
                                    tokens: [campaign.id.uuidString, step.id.uuidString]),
                        code: .overdueRunbook, severity: .warning,
                        date: stepDay, platform: platform.isEmpty ? nil : platform,
                        campaignID: campaign.id, postIDs: [], stepIDs: [step.id],
                        messageKey: messageKey(.overdueRunbook),
                        params: ["count": "1"]))
                }
            }
        }

        for post in drafts {
            guard let planned = post.plannedFor else {
                all.append(Issue(
                    id: issueID(.unscheduledDraft, tokens: [post.id.uuidString]),
                    code: .unscheduledDraft, severity: .info, date: nil,
                    platform: trimmedPlatform(post.platform), campaignID: post.campaignID,
                    postIDs: [post.id], stepIDs: [],
                    messageKey: messageKey(.unscheduledDraft),
                    params: [:]))
                continue
            }
            let day = calendar.startOfDay(for: planned)
            if day < today {
                all.append(Issue(
                    id: issueID(.overdueDraft, tokens: [post.id.uuidString]),
                    code: .overdueDraft, severity: .warning, date: day,
                    platform: trimmedPlatform(post.platform), campaignID: post.campaignID,
                    postIDs: [post.id], stepIDs: [],
                    messageKey: messageKey(.overdueDraft),
                    params: ["count": "1"]))
            }
        }

        let sorted = sortIssues(all)
        let truncated = sorted.count > config.maxIssues
        let issues = truncated ? Array(sorted.prefix(config.maxIssues)) : sorted
        var counts = Counts()
        for issue in issues {
            if issue.severity == .warning { counts.warning += 1 } else { counts.info += 1 }
        }
        return Report(generatedAt: now, issues: issues, counts: counts, truncated: truncated)
    }

    /// 只含同平台同日 / 同战役同日 / 单日密度三类草稿排期冲突（供 apply 复验）。
    static func schedulingIssues(posts: [PromotionPost], campaigns: [PromotionCampaign],
                                 calendar: Calendar = .current,
                                 dailyLimit: Int = dailyDraftLimit) -> [Issue] {
        let drafts = posts.filter { $0.status == .draft && $0.plannedFor != nil }
        var out: [Issue] = []

        struct PlatformDayKey: Hashable { let day: Date; let platform: String }
        var byPlatformDay: [PlatformDayKey: [PromotionPost]] = [:]
        for post in drafts {
            guard let planned = post.plannedFor else { continue }
            let key = PlatformDayKey(day: calendar.startOfDay(for: planned),
                                     platform: normalizedPlatform(post.platform))
            byPlatformDay[key, default: []].append(post)
        }
        for (key, list) in byPlatformDay where list.count >= 2 {
            let sortedPosts = sortPosts(list)
            let ids = sortedPosts.map(\.id.uuidString)
            out.append(Issue(
                id: issueID(.samePlatformDay, tokens: ids),
                code: .samePlatformDay, severity: .warning, date: key.day,
                platform: trimmedPlatform(sortedPosts.first?.platform ?? ""),
                campaignID: nil, postIDs: sortedPosts.map(\.id), stepIDs: [],
                messageKey: messageKey(.samePlatformDay),
                params: ["count": "\(sortedPosts.count)"]))
        }

        struct CampaignDayKey: Hashable { let day: Date; let campaignID: UUID }
        var byCampaignDay: [CampaignDayKey: [PromotionPost]] = [:]
        for post in drafts {
            guard let planned = post.plannedFor, let campaignID = post.campaignID else { continue }
            let key = CampaignDayKey(day: calendar.startOfDay(for: planned), campaignID: campaignID)
            byCampaignDay[key, default: []].append(post)
        }
        for (key, list) in byCampaignDay where list.count >= 2 {
            let sortedPosts = sortPosts(list)
            let ids = sortedPosts.map(\.id.uuidString)
            out.append(Issue(
                id: issueID(.sameCampaignDay, tokens: [key.campaignID.uuidString] + ids),
                code: .sameCampaignDay, severity: .warning, date: key.day,
                platform: nil, campaignID: key.campaignID,
                postIDs: sortedPosts.map(\.id), stepIDs: [],
                messageKey: messageKey(.sameCampaignDay),
                params: ["count": "\(sortedPosts.count)"]))
        }

        var byDay: [Date: [PromotionPost]] = [:]
        for post in drafts {
            guard let planned = post.plannedFor else { continue }
            byDay[calendar.startOfDay(for: planned), default: []].append(post)
        }
        for (day, list) in byDay where list.count >= dailyLimit {
            let sortedPosts = sortPosts(list)
            let ids = sortedPosts.map(\.id.uuidString)
            out.append(Issue(
                id: issueID(.dailyDensity, tokens: ids),
                code: .dailyDensity, severity: .warning, date: day,
                platform: nil, campaignID: nil,
                postIDs: sortedPosts.map(\.id), stepIDs: [],
                messageKey: messageKey(.dailyDensity),
                params: ["count": "\(sortedPosts.count)",
                         "limit": "\(dailyLimit)"]))
        }
        return out
    }

    // MARK: - Suggest reschedule

    static func suggestReschedule(posts: [PromotionPost], campaigns: [PromotionCampaign],
                                  postIDs: [UUID], now: Date = Date(),
                                  maxShiftDays: Int = defaultMaxShiftDays,
                                  calendar: Calendar = .current) -> Result<SuggestResult, SuggestFailure> {
        guard !postIDs.isEmpty, postIDs.count <= maxReschedulePosts,
              Set(postIDs).count == postIDs.count,
              maxShiftDaysRange.contains(maxShiftDays) else {
            return .failure(.invalidInput)
        }
        for id in postIDs {
            guard let post = posts.first(where: { $0.id == id }) else {
                return .failure(.postNotFound)
            }
            guard post.status == .draft else { return .failure(.notDraft) }
        }

        let today = calendar.startOfDay(for: now)
        let orderedIDs = postIDs.sorted { lhs, rhs in
            let lp = posts.first { $0.id == lhs }?.plannedFor ?? now
            let rp = posts.first { $0.id == rhs }?.plannedFor ?? now
            if lp != rp { return lp < rp }
            return lhs.uuidString < rhs.uuidString
        }
        var working = posts
        var proposals: [Proposal] = []
        var unresolved: [Unresolved] = []

        for id in orderedIDs {
            guard let index = working.firstIndex(where: { $0.id == id }) else { continue }
            let post = working[index]
            let original = post.plannedFor
            let originalDay = original.map { calendar.startOfDay(for: $0) }
            let base = max(originalDay ?? today, today)
            var chosen: Date?
            for shift in 0...maxShiftDays {
                guard let candidate = calendar.date(byAdding: .day, value: shift, to: base) else { continue }
                let candidateDay = calendar.startOfDay(for: candidate)
                working[index].plannedFor = candidateDay
                if !hasDraftConflict(at: index, in: working, calendar: calendar) {
                    chosen = candidateDay
                    break
                }
            }
            if let chosen {
                let shifted: Int?
                if let originalDay {
                    shifted = calendar.dateComponents([.day], from: originalDay, to: chosen).day
                } else {
                    shifted = nil
                }
                proposals.append(Proposal(
                    postID: post.id, title: post.title, platform: post.platform,
                    fromDate: originalDay, toDate: chosen, shiftedDays: shifted))
            } else {
                working[index].plannedFor = original
                unresolved.append(Unresolved(postID: post.id, title: post.title, code: "no-slot"))
            }
        }
        return .success(SuggestResult(proposals: proposals, unresolved: unresolved))
    }

    /// 把某草稿放到当前位置后，是否触发同平台同日 / 同战役同日 / 单日密度。
    private static func hasDraftConflict(at index: Int, in posts: [PromotionPost],
                                         calendar: Calendar) -> Bool {
        let post = posts[index]
        guard let planned = post.plannedFor else { return false }
        let day = calendar.startOfDay(for: planned)
        let platform = normalizedPlatform(post.platform)
        var sameDayCount = 0
        for (i, other) in posts.enumerated() where other.status == .draft {
            guard let otherPlanned = other.plannedFor,
                  calendar.startOfDay(for: otherPlanned) == day else { continue }
            sameDayCount += 1
            if i == index { continue }
            if normalizedPlatform(other.platform) == platform { return true }
            if let campaignID = post.campaignID, other.campaignID == campaignID { return true }
        }
        return sameDayCount >= dailyDraftLimit
    }

    // MARK: - Apply reschedule

    static func applyReschedule(posts: [PromotionPost], campaigns: [PromotionCampaign],
                                proposals: [(postID: UUID, date: Date)],
                                now: Date = Date(), calendar: Calendar = .current)
        -> Result<[PromotionPost], ApplyFailure> {
        guard !proposals.isEmpty, proposals.count <= maxReschedulePosts else {
            return .failure(.invalidInput)
        }
        let today = calendar.startOfDay(for: now)
        var seen = Set<UUID>()
        var targetDays: [UUID: Date] = [:]
        for item in proposals {
            guard seen.insert(item.postID).inserted else {
                return .failure(.duplicatePost(item.postID))
            }
            guard let post = posts.first(where: { $0.id == item.postID }) else {
                return .failure(.postNotFound(item.postID))
            }
            guard post.status == .draft else {
                return .failure(.notDraft(item.postID))
            }
            let day = calendar.startOfDay(for: item.date)
            guard day >= today else { return .failure(.pastDate(item.postID)) }
            targetDays[item.postID] = day
        }

        var working = posts
        for i in working.indices {
            guard let day = targetDays[working[i].id], working[i].status == .draft else { continue }
            working[i].plannedFor = day
        }

        let selected = Set(targetDays.keys)
        let remaining = schedulingIssues(posts: working, campaigns: campaigns, calendar: calendar)
            .filter { issue in issue.postIDs.contains { selected.contains($0) } }
            .map(\.id)
            .sorted()
        if !remaining.isEmpty {
            return .failure(.conflictRemaining(remaining))
        }
        return .success(working)
    }

    // MARK: - Helpers

    static func messageKey(_ code: IssueCode) -> String {
        "calendar.issue.\(code.rawValue)"
    }

    static func normalizedPlatform(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func trimmedPlatform(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func issueID(_ code: IssueCode, tokens: [String]) -> String {
        code.rawValue + ":" + tokens.sorted().joined(separator: "+")
    }

    private static func sortPosts(_ posts: [PromotionPost]) -> [PromotionPost] {
        posts.sorted { lhs, rhs in
            let ld = lhs.plannedFor ?? .distantFuture
            let rd = rhs.plannedFor ?? .distantFuture
            if ld != rd { return ld < rd }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private static func sortIssues(_ issues: [Issue]) -> [Issue] {
        issues.sorted { lhs, rhs in
            if lhs.severity.rank != rhs.severity.rank {
                return lhs.severity.rank < rhs.severity.rank
            }
            switch (lhs.date, rhs.date) {
            case (let l?, let r?) where l != r: return l < r
            case (nil, _?): return false
            case (_?, nil): return true
            default: break
            }
            if lhs.code.rawValue != rhs.code.rawValue {
                return lhs.code.rawValue < rhs.code.rawValue
            }
            return lhs.id < rhs.id
        }
    }
}
