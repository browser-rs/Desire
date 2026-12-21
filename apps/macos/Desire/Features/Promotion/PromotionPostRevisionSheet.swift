import Foundation
import SwiftUI

/// 运营帖文案修订历史 Sheet（v0.9.43 P-15）：时间线、字段 diff 与确认恢复。
struct PromotionPostRevisionSheet: View {
    let postID: UUID
    @ObservedObject private var promotion = PromotionStore.shared
    @ObservedObject private var revisions = PromotionPostRevisionStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selectedRevisionID: UUID?
    @State private var pendingRestoreID: UUID?
    @State private var confirmingClear = false
    @State private var resultText: String?
    @State private var resultIsError = false

    init(postID: UUID) {
        self.postID = postID
    }

    private var post: PromotionPost? {
        promotion.post(id: postID)
    }

    private var entries: [PromotionPostRevisionCore.Snapshot] {
        revisions.entries(for: postID)
    }

    private var selectedEntry: PromotionPostRevisionCore.Snapshot? {
        if let selectedRevisionID,
           let found = entries.first(where: { $0.id == selectedRevisionID }) {
            return found
        }
        return entries.first
    }

    private var isEditable: Bool {
        guard let post else { return false }
        return PromotionPostRevisionCore.canRestore(post: post) == nil
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(format: String(localized: "Post Revisions · %@"),
                         post?.title ?? postID.uuidString),
            subtitle: postID.uuidString,
            width: 680,
            height: 560,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("promotion.post.revisions.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    currentLine
                    if revisions.loadWarning != nil {
                        Text(String(localized: "Revision history file was unreadable; starting with an empty history."))
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("promotion.post.revisions.warning")
                    }
                    if entries.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "clock").font(.system(size: 22)).foregroundStyle(.tertiary)
                            Text(post == nil
                                 ? String(localized: "Post not found.")
                                 : String(localized: "No revisions recorded for this post yet."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityIdentifier("promotion.post.revisions.empty")
                    } else {
                        HStack(alignment: .top, spacing: 12) {
                            timeline
                            Divider()
                            detailPane
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    if let resultText {
                        Text(resultText)
                            .font(.caption)
                            .foregroundStyle(resultIsError ? Color.red : Color.secondary)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("promotion.post.revisions.result")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Restore This Version…")) {
                        pendingRestoreID = selectedEntry?.id
                    }
                    .disabled(selectedEntry == nil || !isEditable)
                    .accessibilityIdentifier("promotion.post.revisions.restore")

                    Button(String(localized: "Clear History…")) {
                        confirmingClear = true
                    }
                    .disabled(entries.isEmpty)
                    .accessibilityIdentifier("promotion.post.revisions.clear")

                    Spacer()
                }
            }
        )
        .accessibilityIdentifier("promotion.post.revisions.sheet")
        .confirmationDialog(
            String(localized: "Restore this revision?"),
            isPresented: Binding(get: { pendingRestoreID != nil },
                                 set: { if !$0 { pendingRestoreID = nil } })
        ) {
            Button(String(localized: "Restore Version"), role: .destructive) {
                guard let id = pendingRestoreID else { return }
                restore(id)
            }
            .accessibilityIdentifier("promotion.post.revisions.confirm")
            Button(String(localized: "Cancel"), role: .cancel) { pendingRestoreID = nil }
        } message: {
            Text(String(localized: "Only editorial fields (title, body, planned schedule, variant label, evidence references) change. The current version is saved to history first; status, URL, publication time and metrics stay untouched."))
        }
        .confirmationDialog(
            String(localized: "Clear saved revisions for this post?"),
            isPresented: $confirmingClear
        ) {
            Button(String(localized: "Clear History"), role: .destructive) {
                clearHistory()
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This removes only locally saved revisions for this post. The post itself and publication records stay untouched."))
        }
    }

    @ViewBuilder
    private var currentLine: some View {
        if let post {
            HStack(spacing: 10) {
                Text(statusLabel(post.status))
                    .font(.system(size: 11, weight: .semibold))
                Text(String(format: String(localized: "Last updated %@"),
                            post.updatedAt.formatted(.dateTime.month().day().hour().minute())))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: String(localized: "%lld revision(s)"), Int64(entries.count)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                if !isEditable {
                    Text(String(localized: "Published posts are read-only."))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .accessibilityIdentifier("promotion.post.revisions.current")
        }
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Timeline"))
                .font(.system(size: 11, weight: .semibold))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(entries) { entry in
                        revisionRow(entry)
                    }
                }
                .padding(2)
            }
            .accessibilityIdentifier("promotion.post.revisions.list")
        }
        .frame(width: 228)
    }

    private func revisionRow(_ entry: PromotionPostRevisionCore.Snapshot) -> some View {
        let selected = selectedEntry?.id == entry.id
        let current = isCurrent(entry)
        return Button {
            selectedRevisionID = entry.id
        } label: {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.capturedAt.formatted(.dateTime.month().day().hour().minute()))
                        .font(.system(size: 11, weight: .medium))
                    Text(entry.title.isEmpty ? "—" : entry.title)
                        .font(.system(size: 10.5))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(String(format: String(localized: "%@ · %lld bytes"),
                                entry.reason.rawValue, Int64(entry.bodyBytes)))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 2)
                if current {
                    Text(String(localized: "Current version"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tint)
                        .multilineTextAlignment(.trailing)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(selected ? Color.primary.opacity(0.10) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("promotion.post.revisions.row.\(entry.id.uuidString)")
    }

    @ViewBuilder
    private var detailPane: some View {
        if let post, let entry = selectedEntry {
            let diff = PromotionPostRevisionCore.diff(post: post, snapshot: entry)
            VStack(alignment: .leading, spacing: 7) {
                Text(String(localized: "Selected version"))
                    .font(.system(size: 11, weight: .semibold))
                Text("\(entry.capturedAt.formatted(.dateTime.month().day().hour().minute())) · \(entry.reason.rawValue)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                if diff.identical {
                    Text(String(localized: "No field changes vs current."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(String(format: String(localized: "Changed: %@"),
                                diff.changedFields.joined(separator: ", ")))
                        .font(.system(size: 10.5, weight: .medium))
                }
                Text(String(format: String(localized: "Evidence: +%lld / −%lld"),
                            Int64(diff.evidenceAdded), Int64(diff.evidenceRemoved)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(String(format: String(localized: "Body change: %@ characters"),
                            diff.bodyCharDelta >= 0
                                ? "+\(diff.bodyCharDelta)" : "\(diff.bodyCharDelta)"))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(String(format: String(localized: "Body: %lld characters"),
                            Int64(entry.body.count)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                Divider()
                Text(String(localized: "Title"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(entry.title.isEmpty ? "—" : truncated(entry.title, limit: 160))
                    .font(.system(size: 11.5, weight: .medium))
                    .textSelection(.enabled)
                Text(String(localized: "Body"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView {
                    Text(truncated(entry.body, limit: 700))
                        .font(.system(size: 10.5, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 150)
                if !isEditable {
                    Text(String(localized: "Published posts are read-only."))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            .accessibilityIdentifier("promotion.post.revisions.detail")
        } else {
            Text(String(localized: "Post not found."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("promotion.post.revisions.detail")
        }
    }

    private func statusLabel(_ status: PromotionPost.Status) -> String {
        switch status {
        case .idea: return String(localized: "Idea")
        case .draft: return String(localized: "Draft")
        case .published: return String(localized: "Published")
        }
    }

    private func isCurrent(_ entry: PromotionPostRevisionCore.Snapshot) -> Bool {
        guard let post else { return false }
        return entry.contentHash == PromotionPostRevisionCore.contentHash(
            title: post.title, body: post.body, plannedFor: post.plannedFor,
            variantLabel: post.variantLabel, evidenceRefs: post.evidenceRefs)
    }

    private func truncated(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit)) + "…"
    }

    private func restore(_ revisionID: UUID) {
        pendingRestoreID = nil
        resultText = nil
        let payload = PromotionPostRevisionService.restore(
            id: postID, revisionID: revisionID, confirm: true)
        if (payload["ok"] as? Bool) == true {
            let fields = payload["fields"] as? [String] ?? []
            if fields.isEmpty {
                resultText = String(localized: "Restored revision.")
            } else {
                resultText = String(format: String(localized: "Restored revision · %@"),
                                    fields.joined(separator: ", "))
            }
            resultIsError = false
            selectedRevisionID = nil
        } else {
            let code = payload["code"] as? String ?? "restore-failed"
            resultText = String(format: String(localized: "Restore failed: %@"), code)
            resultIsError = true
        }
    }

    private func clearHistory() {
        resultText = nil
        let payload = PromotionPostRevisionService.clear(id: postID, confirm: true)
        if (payload["ok"] as? Bool) == true {
            let removed = payload["removed"] as? Int ?? 0
            resultText = String(format: String(localized: "Cleared %lld revision(s)."),
                                Int64(removed))
            resultIsError = false
            selectedRevisionID = nil
        } else {
            let code = payload["code"] as? String ?? "write-failed"
            resultText = String(format: String(localized: "Clear failed: %@"), code)
            resultIsError = true
        }
    }
}

/// 离屏快照夹具（`promotionpostrevisions`）：固定帖子/版本/diff，不读取真实 Store。
struct PromotionPostRevisionFixtureView: View {
    private let post: PromotionPost
    private let entries: [PromotionPostRevisionCore.Snapshot]

    init() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let postID = UUID(uuidString: "11111111-2222-3333-4444-555555555555") ?? UUID()
        let older = PromotionPost(
            id: postID, platform: "X",
            title: "Release checklist · v0.9.43",
            body: "Fixed fixture body for the previous revision.",
            status: .draft,
            url: "https://example.com/post/release",
            plannedFor: now.addingTimeInterval(-86400),
            evidenceRefs: ["https://example.com/release"],
            createdAt: now.addingTimeInterval(-7200),
            updatedAt: now.addingTimeInterval(-3600))
        let current = PromotionPost(
            id: postID, platform: "X",
            title: "Release checklist · v0.9.43 (updated)",
            body: "Fixed fixture body for the current revision; adds a short checklist note and keeps the same status and metrics.",
            status: .draft,
            url: "https://example.com/post/release",
            plannedFor: now.addingTimeInterval(86400),
            evidenceRefs: ["https://example.com/release", "https://example.com/changelog"],
            createdAt: now.addingTimeInterval(-7200),
            updatedAt: now)
        var rows: [PromotionPostRevisionCore.Snapshot] = []
        if case .success(let row) = PromotionPostRevisionCore.snapshot(
            of: current, reason: .edit, now: now) {
            rows.append(row)
        }
        if case .success(let row) = PromotionPostRevisionCore.snapshot(
            of: older, reason: .create, now: now.addingTimeInterval(-7200)) {
            rows.append(row)
        }
        post = current
        entries = rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(format: String(localized: "Post Revisions · %@"), post.title))
                        .font(.headline)
                        .lineLimit(1)
                    Text(post.id.uuidString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            HStack(spacing: 10) {
                Text(String(localized: "Draft"))
                    .font(.system(size: 11, weight: .semibold))
                Text(String(format: String(localized: "Last updated %@"),
                            post.updatedAt.formatted(.dateTime.month().day().hour().minute())))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: String(localized: "%lld revision(s)"), Int64(entries.count)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "Timeline"))
                        .font(.system(size: 11, weight: .semibold))
                    ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                        let selected = index == entries.count - 1
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.capturedAt.formatted(.dateTime.month().day().hour().minute()))
                                .font(.system(size: 11, weight: .medium))
                            Text(entry.title)
                                .font(.system(size: 10.5))
                                .lineLimit(2)
                            Text(String(format: String(localized: "%@ · %lld bytes"),
                                        entry.reason.rawValue, Int64(entry.bodyBytes)))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                            if index == 0 {
                                Text(String(localized: "Current version"))
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.tint)
                            }
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(selected ? Color.primary.opacity(0.10) : Color.clear))
                        .accessibilityIdentifier("promotion.post.revisions.row.\(entry.id.uuidString)")
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: 228)
                .accessibilityIdentifier("promotion.post.revisions.list")
                Divider()
                detailFixture
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Text(String(format: String(localized: "Restored revision · %@"),
                        "title, body, plannedFor, variantLabel, evidenceRefs"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("promotion.post.revisions.result")
            HStack(spacing: 8) {
                Button(String(localized: "Restore This Version…")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("promotion.post.revisions.restore")
                Button(String(localized: "Clear History…")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("promotion.post.revisions.clear")
                Spacer()
            }
        }
        .padding(18)
        .frame(width: 680, height: 560)
        .accessibilityIdentifier("promotion.post.revisions.sheet")
    }

    @ViewBuilder
    private var detailFixture: some View {
        if let entry = entries.last {
            let diff = PromotionPostRevisionCore.diff(post: post, snapshot: entry)
            VStack(alignment: .leading, spacing: 7) {
                Text(String(localized: "Selected version"))
                    .font(.system(size: 11, weight: .semibold))
                Text("\(entry.capturedAt.formatted(.dateTime.month().day().hour().minute())) · \(entry.reason.rawValue)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                if diff.identical {
                    Text(String(localized: "No field changes vs current."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(String(format: String(localized: "Changed: %@"),
                                diff.changedFields.joined(separator: ", ")))
                        .font(.system(size: 10.5, weight: .medium))
                }
                Text(String(format: String(localized: "Evidence: +%lld / −%lld"),
                            Int64(diff.evidenceAdded), Int64(diff.evidenceRemoved)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(String(format: String(localized: "Body change: %@ characters"),
                            diff.bodyCharDelta >= 0
                                ? "+\(diff.bodyCharDelta)" : "\(diff.bodyCharDelta)"))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(String(format: String(localized: "Body: %lld characters"),
                            Int64(entry.body.count)))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                Divider()
                Text(String(localized: "Title"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(entry.title)
                    .font(.system(size: 11.5, weight: .medium))
                Text(String(localized: "Body"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(entry.body)
                    .font(.system(size: 10.5, design: .monospaced))
                    .lineLimit(6)
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            .accessibilityIdentifier("promotion.post.revisions.detail")
        }
    }
}
