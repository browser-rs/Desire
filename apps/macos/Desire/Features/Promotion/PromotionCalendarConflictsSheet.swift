import SwiftUI

/// 运营日历冲突体检与批量改期 Sheet（v0.9.40 P-12）。
struct PromotionCalendarConflictsSheet: View {
    struct PreviewRow: Identifiable, Equatable {
        var proposal: PromotionCalendarConflictsCore.Proposal
        var id: UUID { proposal.postID }
    }

    struct FixtureData {
        var report: PromotionCalendarConflictsCore.Report
        var proposals: [PreviewRow]
        var unresolved: [PromotionCalendarConflictsCore.Unresolved]
        var titles: [UUID: String]
    }

    @ObservedObject private var store = PromotionStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent

    private let initialPostIDs: [UUID]?
    private let fixture: FixtureData?

    @State private var report: PromotionCalendarConflictsCore.Report
    @State private var proposals: [PreviewRow]
    @State private var unresolved: [PromotionCalendarConflictsCore.Unresolved]
    @State private var selectedProposalIDs: Set<UUID>
    @State private var loaded = false
    @State private var busy = false
    @State private var message: String?
    @State private var showApplyConfirm = false

    init(initialPostIDs: [UUID]? = nil) {
        self.initialPostIDs = initialPostIDs
        self.fixture = nil
        let initial = PromotionCalendarConflictService.report()
        _report = State(initialValue: initial)
        _proposals = State(initialValue: [])
        _unresolved = State(initialValue: [])
        _selectedProposalIDs = State(initialValue: [])
    }

    init(fixture: FixtureData) {
        self.initialPostIDs = nil
        self.fixture = fixture
        _report = State(initialValue: fixture.report)
        _proposals = State(initialValue: fixture.proposals)
        _unresolved = State(initialValue: fixture.unresolved)
        _selectedProposalIDs = State(initialValue: Set(fixture.proposals.map(\.id)))
        _loaded = State(initialValue: true)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: report.counts.warning > 0 ? "exclamationmark.triangle.fill" : "calendar.badge.checkmark",
            title: String(localized: "Calendar Conflicts"),
            accent: report.counts.warning > 0 ? .orange : .green,
            width: 660,
            height: 560,
            closeTitle: String(localized: "Close"),
            scrollsContent: false,
            actions: {
                Text(summaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("promotion.calendar.conflicts.summary")
                Button(String(localized: "Refresh")) {
                    refreshReport()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(busy)
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    if report.issues.isEmpty {
                        emptyState
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(report.issues) { issue in
                                    issueRow(issue)
                                }
                            }
                            .padding(2)
                        }
                        .frame(maxHeight: 250)
                        .accessibilityIdentifier("promotion.calendar.conflicts.list")
                    }
                    if !proposals.isEmpty || !unresolved.isEmpty {
                        proposalsSection
                    }
                    if let message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("promotion.calendar.conflicts.message")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Suggest Reschedule…")) {
                        suggest()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy || fixture != nil)
                    .accessibilityIdentifier("promotion.calendar.conflicts.suggest")
                    Spacer()
                    if !proposals.isEmpty {
                        Text(String(format: String(localized: "%lld selected"), Int64(selectedProposalIDs.count)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button(String(localized: "Apply Reschedule")) {
                        showApplyConfirm = true
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(busy || selectedProposalIDs.isEmpty)
                    .accessibilityIdentifier("promotion.calendar.conflicts.apply")
                    Button(String(localized: "Close")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
        )
        .accessibilityIdentifier("promotion.calendar.conflicts.sheet")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            refreshReport()
        }
        .alert(String(localized: "Apply these date changes?"), isPresented: $showApplyConfirm) {
            Button(String(localized: "Apply Reschedule"), role: .destructive) {
                applySelected()
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This only changes the planned dates of the selected drafts. Posts are not published and their status is unchanged."))
        }
    }

    private var summaryText: String {
        let base = String(format: String(localized: "%lld warning(s) · %lld info"),
                          Int64(report.counts.warning), Int64(report.counts.info))
        return report.truncated ? base + " · " + String(localized: "truncated") : base
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 22))
                .foregroundStyle(.green)
            Text(String(localized: "No calendar conflicts or overdue items."))
                .font(.system(size: 12, weight: .medium))
            Text(String(localized: "Checks run locally for draft collisions, campaign dates, runbook gaps and overdue drafts."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: 250)
    }

    private func issueRow(_ issue: PromotionCalendarConflictsCore.Issue) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: issue.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle")
                .font(.system(size: 10))
                .foregroundStyle(issue.severity == .warning ? Color.orange : Color.secondary)
                .frame(width: 14)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(issueTitle(issue.code))
                        .font(.system(size: 11, weight: .semibold))
                    if let date = issue.date {
                        Text(dayString(date))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    if let platform = issue.platform {
                        Text(platform)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                }
                let detail = issueDetail(issue)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            Text(issue.severity.rawValue)
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(issue.severity == .warning ? Color.orange : Color.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Capsule().fill((issue.severity == .warning ? Color.orange : Color.secondary).opacity(0.12)))
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
        .accessibilityIdentifier("promotion.calendar.conflicts.row.\(issue.id)")
    }

    private var proposalsSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(String(localized: "Suggested Reschedule"))
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text(String(localized: "Draft dates only — status and publication stay unchanged."))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(proposals) { row in
                        proposalRow(row)
                    }
                    ForEach(unresolved, id: \.postID) { item in
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 10))
                                .foregroundStyle(.orange)
                            Text(title(for: item.postID, fallback: item.title))
                                .font(.system(size: 10.5))
                            Spacer()
                            Text(String(localized: "No conflict-free date within the shift limit."))
                                .font(.system(size: 10))
                                .foregroundStyle(.orange)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .frame(maxHeight: 110)
            .accessibilityIdentifier("promotion.calendar.conflicts.proposals")
        }
    }

    private func proposalRow(_ row: PreviewRow) -> some View {
        let selected = selectedProposalIDs.contains(row.id)
        return Button {
            if selected { selectedProposalIDs.remove(row.id) } else { selectedProposalIDs.insert(row.id) }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 11))
                    .foregroundStyle(selected ? appAccent : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(title(for: row.proposal.postID, fallback: row.proposal.title))
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                        if !row.proposal.platform.isEmpty {
                            Text(row.proposal.platform)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Text(dateTransition(row.proposal))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let shifted = row.proposal.shiftedDays {
                    Text(shifted == 0 ? String(localized: "same day") : String(format: String(localized: "+%lld day(s)"), Int64(shifted)))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(selected ? appAccent.opacity(0.08) : Color.clear))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("promotion.calendar.conflicts.proposal.\(row.id.uuidString)")
    }


    // MARK: - Actions

    private func refreshReport() {
        if let fixture { report = fixture.report; return }
        guard fixture == nil else { return }
        report = PromotionCalendarConflictService.report()
    }

    private func suggest() {
        busy = true
        message = nil
        defer { busy = false }
        switch PromotionCalendarConflictService.preview(postIDs: initialPostIDs) {
        case .failure(let failure):
            message = PromotionCalendarConflictService.message(for: failure.rawValue)
        case .success(let result):
            proposals = result.proposals.map { PreviewRow(proposal: $0) }
            unresolved = result.unresolved
            selectedProposalIDs = Set(result.proposals.map(\.postID))
            if result.proposals.isEmpty && result.unresolved.isEmpty {
                message = String(localized: "No conflicts need rescheduling.")
            } else if result.proposals.isEmpty {
                message = PromotionCalendarConflictService.message(for: "no-slot")
            } else {
                message = String(format: String(localized: "Suggested %lld reschedule(s). Review and apply."),
                                 Int64(result.proposals.count))
            }
        }
    }

    private func applySelected() {
        guard !selectedProposalIDs.isEmpty else { return }
        busy = true
        message = nil
        defer { busy = false }
        let chosen: [(postID: UUID, date: Date)] = proposals
            .filter { selectedProposalIDs.contains($0.id) }
            .map { ($0.proposal.postID, $0.proposal.toDate) }
        switch PromotionCalendarConflictService.apply(proposals: chosen, confirm: true) {
        case .failure(let error):
            switch error {
            case .confirmRequired:
                message = PromotionCalendarConflictService.message(for: "confirm-required")
            case .failed(let code, _):
                message = PromotionCalendarConflictService.message(for: code)
            }
            refreshReport()
        case .success(let outcome):
            message = String(format: String(localized: "Updated %lld draft(s)."),
                             Int64(outcome.updates.count))
            proposals = []
            unresolved = []
            selectedProposalIDs = []
            refreshReport()
        }
    }

    // MARK: - Presentation helpers

    private func title(for postID: UUID, fallback: String) -> String {
        if let value = fixture?.titles[postID], !value.isEmpty { return value }
        if let post = store.posts.first(where: { $0.id == postID }), !post.title.isEmpty {
            return post.title
        }
        return fallback
    }

    private func issueTitle(_ code: PromotionCalendarConflictsCore.IssueCode) -> String {
        switch code {
        case .samePlatformDay: String(localized: "Same platform, same day")
        case .sameCampaignDay: String(localized: "Same campaign, same day")
        case .dailyDensity: String(localized: "Too many drafts on one day")
        case .campaignStartCollision: String(localized: "Campaigns start on the same day")
        case .runbookPublishUnscheduled: String(localized: "Publish runbook step has no draft scheduled")
        case .overdueDraft: String(localized: "Draft is overdue")
        case .overdueRunbook: String(localized: "Runbook step is overdue")
        case .unscheduledDraft: String(localized: "Draft has no planned date")
        }
    }

    private func issueDetail(_ issue: PromotionCalendarConflictsCore.Issue) -> String {
        var parts: [String] = []
        if !issue.postIDs.isEmpty {
            let names = issue.postIDs.map { title(for: $0, fallback: String($0.uuidString.prefix(8))) }
            parts.append(names.joined(separator: ", "))
        }
        if let campaignID = issue.campaignID,
           let campaign = store.campaigns.first(where: { $0.id == campaignID }) {
            parts.append(campaign.title)
        }
        if let count = issue.params["count"], count != "1", issue.postIDs.isEmpty {
            parts.append(String(format: String(localized: "%lld items"), Int64(Int(count) ?? 0)))
        }
        if issue.code == .runbookPublishUnscheduled, issue.platform == nil {
            parts.append(String(localized: "Any platform"))
        }
        return parts.joined(separator: " · ")
    }

    private func dayString(_ date: Date) -> String {
        PromotionCalendarConflictService.dayString(date)
    }

    private func dateTransition(_ proposal: PromotionCalendarConflictsCore.Proposal) -> String {
        let to = dayString(proposal.toDate)
        if let from = proposal.fromDate {
            return "\(dayString(from)) → \(to)"
        }
        return "— → \(to)"
    }
}

/// 离屏快照夹具（`promotioncalendarconflicts`）：固定冲突/建议数据在 init 备好。
struct PromotionCalendarConflictsFixtureView: View {
    private let fixture: PromotionCalendarConflictsSheet.FixtureData

    init() {
        let calendar = Calendar(identifier: .gregorian)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let day1 = calendar.startOfDay(for: base)
        let day2 = calendar.date(byAdding: .day, value: 2, to: day1)!
        let postA = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        let postB = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
        let postC = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
        let campaignID = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
        let stepID = UUID(uuidString: "55555555-5555-4555-8555-555555555555")!
        let warning1 = PromotionCalendarConflictsCore.Issue(
            id: "same-platform-day:\(postA.uuidString)+\(postB.uuidString)",
            code: .samePlatformDay, severity: .warning, date: day1,
            platform: "掘金", campaignID: nil,
            postIDs: [postA, postB], stepIDs: [],
            messageKey: PromotionCalendarConflictsCore.messageKey(.samePlatformDay),
            params: ["count": "2"])
        let warning2 = PromotionCalendarConflictsCore.Issue(
            id: "runbook-publish-unscheduled:\(campaignID.uuidString)+\(stepID.uuidString)",
            code: .runbookPublishUnscheduled, severity: .warning, date: day2,
            platform: "小红书", campaignID: campaignID,
            postIDs: [], stepIDs: [stepID],
            messageKey: PromotionCalendarConflictsCore.messageKey(.runbookPublishUnscheduled),
            params: ["count": "1"])
        let warning3 = PromotionCalendarConflictsCore.Issue(
            id: "daily-density:\(postA.uuidString)+\(postB.uuidString)",
            code: .dailyDensity, severity: .warning, date: day1,
            platform: nil, campaignID: nil,
            postIDs: [postA, postB], stepIDs: [],
            messageKey: PromotionCalendarConflictsCore.messageKey(.dailyDensity),
            params: ["count": "5", "limit": "5"])
        let info = PromotionCalendarConflictsCore.Issue(
            id: "unscheduled-draft:\(postC.uuidString)",
            code: .unscheduledDraft, severity: .info, date: nil,
            platform: "X", campaignID: nil,
            postIDs: [postC], stepIDs: [],
            messageKey: PromotionCalendarConflictsCore.messageKey(.unscheduledDraft),
            params: [:])
        let report = PromotionCalendarConflictsCore.Report(
            generatedAt: base, issues: [warning1, warning2, warning3, info],
            counts: .init(warning: 3, info: 1), truncated: false)
        let day3 = calendar.date(byAdding: .day, value: 1, to: day1)!
        let proposal1 = PromotionCalendarConflictsCore.Proposal(
            postID: postA, title: "v0.9.40 发布预告", platform: "掘金",
            fromDate: day1, toDate: day3, shiftedDays: 1)
        let proposal2 = PromotionCalendarConflictsCore.Proposal(
            postID: postB, title: "v0.9.40 发布复盘", platform: "掘金",
            fromDate: day1, toDate: day3, shiftedDays: 1)
        fixture = PromotionCalendarConflictsSheet.FixtureData(
            report: report,
            proposals: [.init(proposal: proposal1), .init(proposal: proposal2)],
            unresolved: [],
            titles: [postA: "v0.9.40 发布预告", postB: "v0.9.40 发布复盘",
                     postC: "未排期草稿"])
    }

    var body: some View {
        PromotionCalendarConflictsSheet(fixture: fixture)
    }
}
