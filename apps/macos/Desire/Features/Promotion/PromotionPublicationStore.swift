import Combine
import Foundation
import WebKit

@MainActor
final class PromotionPublicationStore: ObservableObject {
    static let shared = PromotionPublicationStore()
    @Published private(set) var attempts: [PromotionPublicationAttempt] = []
    @Published private(set) var isWorking = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastCadenceBlock: [String: Any]?
    private var journalUnavailable = false
    private let journal: PromotionPublicationJournal
    private static var journalURL: URL {
        StorageRoot.directory.appendingPathComponent("storage/promotion.publications.local.json")
    }

    private init() {
        journal = PromotionPublicationJournal(url: Self.journalURL)
        if FileManager.default.fileExists(atPath: Self.journalURL.path) {
            do {
                let data = try Data(contentsOf: Self.journalURL)
                attempts = try JSONDecoder().decode([PromotionPublicationAttempt].self, from: data)
                    .map(PromotionPublicationCore.reconcileAtLaunch)
            } catch {
                // Never treat a corrupt journal as an empty history: doing so could
                // permit duplicate external actions after a crash.
                journalUnavailable = true
                lastError = "Error: publication-journal-unreadable"
            }
        }
    }

    func attempt(_ id: UUID) -> PromotionPublicationAttempt? { attempts.first { $0.id == id } }

    private func fail(_ code: String) { lastError = "Error: " + code }

    private func persist() async -> Bool {
        do {
            let data = try JSONEncoder().encode(attempts)
            try await journal.write(data)
            return true
        } catch {
            journalUnavailable = true
            fail("publication-journal-write-failed")
            return false
        }
    }

    private func beginMutation() async -> Bool {
        guard !isWorking, !journalUnavailable else { fail("publication-unavailable-or-busy"); return false }
        isWorking = true
        guard await journal.acquire() else { isWorking = false; fail("publication-journal-locked"); return false }
        do {
            if let data = try await journal.read() {
                attempts = try JSONDecoder().decode([PromotionPublicationAttempt].self, from: data)
                    .map(PromotionPublicationCore.reconcileAtLaunch)
            } else if !attempts.isEmpty {
                throw PromotionPublicationJournal.Failure.unlocked
            }
            lastError = nil
            lastCadenceBlock = nil
            return true
        } catch {
            journalUnavailable = true
            await journal.release(); isWorking = false
            fail("publication-journal-unreadable-or-missing"); return false
        }
    }

    private func endMutation() {
        Task { @MainActor in
            await journal.release()
            isWorking = false
        }
    }

    func create(postID: UUID, accountID: UUID, categoryID: Int) async -> PromotionPublicationAttempt? {
        guard await beginMutation() else { return nil }
        defer { endMutation() }
        guard let post = PromotionStore.shared.post(id: postID), post.status == .draft,
              let account = PromotionStore.shared.accounts.first(where: { $0.id == accountID && $0.isActive }),
              PromotionSessionCore.samePlatform(post.platform, "Discourse"),
              PromotionSessionCore.samePlatform(account.platform, post.platform),
              let binding = PromotionAccountSessionStore.shared.session(for: accountID),
              ContainerStore.shared.container(for: binding.containerID) != nil,
              let origin = PromotionSessionCore.origin(binding.composerURL) else { fail("discourse-draft-account-required"); return nil }
        if let error = PromotionPublicationCore.validationError(title: post.title, body: post.body, categoryID: categoryID) {
            fail(error); return nil
        }
        let bindingHash = PromotionPublicationCore.bindingHash(binding)
        let hash = PromotionPublicationCore.contentHash(accountID: accountID, postID: postID,
            origin: origin, username: account.handle, title: post.title, body: post.body,
            categoryID: categoryID, bindingHash: bindingHash)
        var expireReviewAt: Int?
        if let previousIndex = attempts.lastIndex(where: { $0.accountID == accountID && $0.postID == postID && $0.contentHash == hash }) {
            let previous = attempts[previousIndex]
            if previous.state == .needsApproval,
               PromotionPublicationCore.approvalError(previous, reviewedHash: hash) == nil { return previous }
            if [.verified, .submitting, .outcomeUnknown, .pendingModeration].contains(previous.state) { return previous }
            // Explicitly creating a new review can refresh an expired/rejected
            // plan, but never reuses its approval or call ID. Apply the
            // invalidation only after every new gate passes (no partial write).
            if previous.state == .needsApproval { expireReviewAt = previousIndex }
        }
        guard !attempts.contains(where: {
            $0.postID == postID && $0.accountID == accountID && [.submitting, .outcomeUnknown, .pendingModeration].contains($0.state)
        }) else { fail("unresolved-publication-exists"); return nil }
        if let blocked = PromotionCadenceService.block(accountID: accountID) {
            lastError = "Error: \(blocked.code)"
            lastCadenceBlock = blocked.payload
            return nil
        }
        guard attempts.count < PromotionPublicationCore.maxAttempts else { fail("publication-journal-full"); return nil }
        if let index = expireReviewAt {
            attempts[index].state = .invalidated
            attempts[index].code = "review-expired"
        }
        let attempt = PromotionPublicationAttempt(accountID: accountID, postID: postID, origin: origin,
            username: account.handle, title: post.title, body: post.body, categoryID: categoryID,
            bindingHash: bindingHash, contentHash: hash)
        attempts.append(attempt)
        guard await persist() else { return nil }
        return attempt
    }

    private func snapshotIsCurrent(_ a: PromotionPublicationAttempt, requireDraft: Bool) -> Bool {
        guard let account = PromotionStore.shared.accounts.first(where: { $0.id == a.accountID && $0.isActive }),
              account.handle == a.username, PromotionSessionCore.samePlatform(account.platform, "Discourse"),
              let binding = PromotionAccountSessionStore.shared.session(for: a.accountID),
              ContainerStore.shared.container(for: binding.containerID) != nil,
              PromotionPublicationCore.bindingHash(binding) == a.bindingHash else { return false }
        if requireDraft {
            guard let post = PromotionStore.shared.post(id: a.postID), post.status == .draft,
                  post.title == a.title, post.body == a.body,
                  PromotionSessionCore.samePlatform(post.platform, account.platform) else { return false }
        }
        return true
    }

    /// Called only by the visible local review UI. No model tool can approve.
    /// The bridge exposes this path only in hermetic mode for loopback fixtures.
    func approveAndSubmit(_ id: UUID, reviewedHash: String) async {
        guard await beginMutation() else { return }
        defer { endMutation() }
        guard let index = attempts.firstIndex(where: { $0.id == id }) else { fail("attempt-missing"); return }
        var a = attempts[index]
        if let error = PromotionPublicationCore.approvalError(a, reviewedHash: reviewedHash) { fail(error); return }
        guard snapshotIsCurrent(a, requireDraft: true) else {
            a.state = .invalidated; a.code = "review-snapshot-changed"; a.updatedAt = Date()
            attempts[index] = a; _ = await persist(); fail("review-snapshot-changed"); return
        }
        if let blocked = PromotionCadenceService.block(accountID: a.accountID) {
            await invalidateForCadence(index: index, a, blocked: blocked)
            return
        }
        guard let manager = TabSessionCoordinator.shared.activeTabManager,
              let tab = PromotionAccountSessionStore.shared.open(accountID: a.accountID, url: a.origin + "/") else {
            fail("account-session-unavailable"); return
        }
        defer { if let i = manager.tabs.firstIndex(where: { $0.id == tab.id }) { manager.closeTab(at: i) } }
        let webView = tab.browser.webView
        guard await DiscourseSessionConnector.ready(webView, origin: a.origin),
              await DiscourseSessionConnector.probe(webView, attempt: a) else { fail("discourse-identity-unavailable"); return }
        guard snapshotIsCurrent(a, requireDraft: true),
              PromotionPublicationCore.approvalError(a, reviewedHash: reviewedHash) == nil else {
            a.state = .invalidated; a.code = "review-snapshot-changed-or-expired"
            attempts[index] = a; _ = await persist(); fail(a.code!); return
        }
        if let blocked = PromotionCadenceService.block(accountID: a.accountID) {
            await invalidateForCadence(index: index, a, blocked: blocked)
            return
        }
        let startedAt = Date()
        a.approvedUntil = startedAt.addingTimeInterval(PromotionPublicationCore.approvalSeconds)
        a.state = .submitting; a.updatedAt = startedAt; a.submittedAt = startedAt
        a.ledger = SideEffectLedgerCore.started(callID: a.id.uuidString,
            tool: "discourse-topic-publication", args: a.contentHash)
        a.jobID = JobStore.shared.start(title: String(localized: "Discourse publication"), kind: .publish,
            detail: "\(a.origin) · \(a.username)", source: "operations-publication", externalID: a.id.uuidString)
        attempts[index] = a
        // This write must finish before any non-GET request. No debounced save.
        guard await persist() else {
            if let job = a.jobID { JobStore.shared.finish(job, state: .failed, error: lastError) }
            return
        }
        // The asynchronous disk barrier is also a revocation boundary.
        guard snapshotIsCurrent(a, requireDraft: true), a.approvedUntil.map({ Date() <= $0 }) == true else {
            a.state = .invalidated; a.code = "review-snapshot-changed-before-send"
            if let e = a.ledger { a.ledger = SideEffectLedgerCore.failed(e) }
            attempts[index] = a; _ = await persist(); finishJob(a); return
        }
        let reply = await DiscourseSessionConnector.submit(webView, attempt: a)
        switch reply["kind"] as? String {
        case "submitted":
            a.remotePostID = reply["postID"] as? Int; a.remoteTopicID = reply["topicID"] as? Int
            a.state = .outcomeUnknown; a.code = "awaiting-object-readback"
            attempts[index] = a
            guard await persist() else { finishJob(a); return }
            a = await readback(a, webView: webView)
        case "moderation": a.state = .pendingModeration; a.code = "pending-moderation"
        case "rejected": a.state = .rejected; a.code = reply["code"] as? String ?? "request-rejected"
        default: a.state = .outcomeUnknown; a.code = reply["code"] as? String ?? "submit-result-unknown"
        }
        a.updatedAt = Date()
        if let e = a.ledger {
            a.ledger = a.state == .verified ? SideEffectLedgerCore.completed(e)
                : (a.state == .rejected ? SideEffectLedgerCore.failed(e)
                   : SideEffectLedgerCore.reconciledAtLaunch([e]).first)
        }
        attempts[index] = a
        guard await persist() else {
            a.state = .outcomeUnknown; a.code = "receipt-journal-write-failed"
            attempts[index] = a; finishJob(a); return
        }
        reflectVerifiedPost(a)
        finishJob(a)
    }

    /// 审批前节奏策略变严/配额耗尽：置 invalidated 并落盘，零页面打开、零 POST。
    private func invalidateForCadence(index: Int, _ attempt: PromotionPublicationAttempt,
                                      blocked: (code: String, payload: [String: Any])) async {
        var a = attempt
        a.state = .invalidated
        a.code = blocked.code
        a.updatedAt = Date()
        attempts[index] = a
        _ = await persist()
        lastCadenceBlock = blocked.payload
        lastError = "Error: \(blocked.code)"
    }

    /// Read-only reconciliation. Never repeats POST, even when the original
    /// response was lost. A user may supply a candidate post ID to inspect.
    func reconcile(_ id: UUID, candidatePostID: Int? = nil) async {
        guard await beginMutation() else { return }
        defer { endMutation() }
        guard let index = attempts.firstIndex(where: { $0.id == id }) else { fail("attempt-missing"); return }
        var a = attempts[index]
        guard [.outcomeUnknown, .pendingModeration].contains(a.state), snapshotIsCurrent(a, requireDraft: false),
              let postID = a.remotePostID ?? candidatePostID, postID > 0, postID <= Int(Int32.max) else {
            fail("reconciliation-needs-valid-object-and-session"); return
        }
        guard let manager = TabSessionCoordinator.shared.activeTabManager,
              let tab = PromotionAccountSessionStore.shared.open(accountID: a.accountID, url: a.origin + "/") else {
            fail("account-session-unavailable"); return
        }
        defer { if let i = manager.tabs.firstIndex(where: { $0.id == tab.id }) { manager.closeTab(at: i) } }
        guard await DiscourseSessionConnector.ready(tab.browser.webView, origin: a.origin) else { fail("session-load-timeout"); return }
        let originalPostID = a.remotePostID, originalTopicID = a.remoteTopicID
        a.remotePostID = postID
        a = await readback(a, webView: tab.browser.webView)
        if a.state != .verified {
            // A wrong user-supplied candidate must not poison the journal's
            // immutable server references or prevent a later correct lookup.
            a.remotePostID = originalPostID; a.remoteTopicID = originalTopicID
        }
        a.updatedAt = Date()
        if a.state == .verified, let e = a.ledger { a.ledger = SideEffectLedgerCore.completed(e) }
        attempts[index] = a
        guard await persist() else { return }
        reflectVerifiedPost(a); finishJob(a)
    }

    private func readback(_ initial: PromotionPublicationAttempt, webView: WKWebView) async -> PromotionPublicationAttempt {
        var a = initial
        // A request already sent cannot be recalled, but a revoked account
        // context must not authorize a new verified receipt after an await.
        guard snapshotIsCurrent(a, requireDraft: false) else {
            a.state = .outcomeUnknown; a.code = "receipt-context-changed"; a.verifiedURL = nil
            return a
        }
        guard let postID = a.remotePostID else { return a }
        let reply = await DiscourseSessionConnector.readback(webView, attempt: a, postID: postID)
        guard snapshotIsCurrent(a, requireDraft: false) else {
            a.state = .outcomeUnknown; a.code = "receipt-context-changed"; a.verifiedURL = nil
            return a
        }
        guard reply["ok"] as? Bool == true, let post = reply["post"] as? [String: Any],
              let topic = reply["topic"] as? [String: Any] else {
            a.state = .outcomeUnknown; a.code = "object-or-public-readback-unavailable"; return a
        }
        if a.remoteTopicID == nil { a.remoteTopicID = post["topic_id"] as? Int }
        if let error = PromotionPublicationCore.receiptError(a, post: post, topic: topic) {
            a.state = .outcomeUnknown; a.code = error; return a
        }
        a.state = .verified; a.code = nil
        a.verifiedURL = a.origin + "/t/\(a.remoteTopicID!)"
        return a
    }

    private func reflectVerifiedPost(_ a: PromotionPublicationAttempt) {
        guard a.state == .verified, let post = PromotionStore.shared.post(id: a.postID), post.status == .draft,
              PromotionSessionCore.samePlatform(post.platform, "Discourse"),
              post.title == a.title, post.body == a.body else { return }
        _ = PromotionStore.shared.markPublished(a.postID, url: a.verifiedURL)
    }

    private func finishJob(_ a: PromotionPublicationAttempt) {
        guard let job = a.jobID else { return }
        let state: JobRecord.State = a.state == .verified ? .done
            : ([.rejected, .invalidated].contains(a.state) ? .failed : .needsReview)
        JobStore.shared.finish(job, state: state, receipt: a.state.rawValue,
            artifactURL: a.verifiedURL, error: a.code.map { "Error: " + $0 })
    }
}
