import Foundation
import SwiftUI

/// 同步失败的可见行（v0.9.34 B-05）：设置页与离屏快照共用同一套渲染。
struct SyncFailureRowItem: Identifiable {
    var id: String { domain.rawValue }
    var domain: SyncDomain
    var displayName: String
    var record: SyncFailureRecord
}

enum SyncFailureCopy {
    static func kindTitle(_ kind: SyncFailureCore.FailureKind) -> String {
        switch kind {
        case .offline: String(localized: "Offline")
        case .timeout: String(localized: "Timed out")
        case .auth: String(localized: "Sign-in expired")
        case .rateLimited: String(localized: "Rate limited")
        case .serverTransient: String(localized: "Server temporarily unavailable")
        case .rejected: String(localized: "Rejected by server")
        case .schema: String(localized: "Incompatible response")
        case .decrypt: String(localized: "Key unavailable")
        case .serverUpdateRequired: String(localized: "Server update required")
        case .conflict: String(localized: "Conflict needs a choice")
        case .legacyUnknown: String(localized: "Sync failed")
        }
    }

    static func nextStep(_ record: SyncFailureRecord) -> String {
        switch record.action {
        case .retry:
            String(localized: "Nothing was lost on this Mac. Retry when ready.")
        case .signIn:
            String(localized: "Sign in again to resume syncing. Your data and key are safe.")
        case .reauthorize:
            String(localized: "Re-authorize sync in Settings so the key can be read again.")
        case .updateServer:
            String(localized: "This sync server needs an update before it can handle this data.")
        case .resolveConflict:
            String(localized: "Choose Use Local or Use Remote in the conflict below.")
        case .checkConnection:
            String(localized: "Check this Mac's network connection; local changes are kept.")
        case .wait:
            String(localized: "The server asked us to slow down. Retry after the wait.")
        case .none:
            String(localized: "No automatic action is available.")
        }
    }

    static func actionTitle(_ action: SyncFailureCore.Action) -> String {
        switch action {
        case .retry: String(localized: "Retry")
        case .signIn: String(localized: "Sign In…")
        case .reauthorize: String(localized: "Re-authorize")
        case .updateServer: String(localized: "Details")
        case .resolveConflict: String(localized: "Resolve…")
        case .checkConnection: String(localized: "Check Connection")
        case .wait: String(localized: "Retry Now")
        case .none: String(localized: "Dismiss")
        }
    }
}

/// 失败列表：行由调用方提供固定数据（快照）或实时 store 记录（设置页）。
struct SyncFailureListView: View {
    let items: [SyncFailureRowItem]
    var onAction: ((SyncDomain, SyncFailureCore.Action) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { SettingsRowDivider() }
                row(item)
            }
        }
    }

    @ViewBuilder
    private func row(_ item: SyncFailureRowItem) -> some View {
        let record = item.record
        let pending = pendingSummary(record)
        SettingsRow(
            "\(item.displayName) · \(SyncFailureCopy.kindTitle(record.kind))",
            subtitle: SyncFailureCopy.nextStep(record) + pending,
            systemImage: "exclamationmark.triangle.fill"
        ) {
            HStack(spacing: 6) {
                if let onAction, record.canRetryNow || record.action == .reauthorize
                    || record.action == .signIn || record.action == .resolveConflict {
                    SettingsCapsuleButton(
                        SyncFailureCopy.actionTitle(record.action),
                        style: .secondary
                    ) {
                        onAction(item.domain, record.action)
                    }
                    .accessibilityIdentifier("sync.domain.\(item.domain.rawValue).retry")
                }
            }
        }
        if !record.rawMessage.isEmpty {
            Text(record.rawMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("sync.failure.raw.\(item.domain.rawValue)")
        }
    }

    private func pendingSummary(_ record: SyncFailureRecord) -> String {
        var parts: [String] = []
        if record.attempts > 1 {
            parts.append(String(localized: "tried \(record.attempts) times"))
        }
        if let next = record.nextRetryAt, record.retryable {
            parts.append(String(localized: "next auto retry \(next.formatted(date: .omitted, time: .shortened))"))
        }
        if record.pendingDirty {
            parts.append(String(localized: "local changes waiting"))
        }
        if record.pendingDeletes > 0 {
            parts.append(String(localized: "\(record.pendingDeletes) pending delete"))
        }
        guard !parts.isEmpty else { return "" }
        return " · " + parts.joined(separator: " · ")
    }
}

/// 设置页实时区块：只在有失败时出现；动作全部走既有 store 方法。
struct SyncFailuresSection: View {
    @ObservedObject var store: SyncStore
    var onOpenConflicts: () -> Void

    private var items: [SyncFailureRowItem] {
        SyncDomain.allCases.compactMap { domain in
            guard store.isEnabled(domain), let record = store.currentFailure(domain) else { return nil }
            return SyncFailureRowItem(domain: domain, displayName: domain.displayName, record: record)
        }
    }

    var body: some View {
        if !items.isEmpty {
            SettingsSection(
                title: String(localized: "Sync Needs Attention"),
                subtitle: String(localized: "\(items.count) domain(s) need attention. Local changes are kept."),
                icon: "exclamationmark.triangle"
            ) {
                SyncFailureListView(items: items, onAction: handle)
                    .accessibilityIdentifier("sync.failures.summary")
            }
        }
    }

    private func handle(_ domain: SyncDomain, _ action: SyncFailureCore.Action) {
        switch action {
        case .retry, .checkConnection, .wait:
            Task { await store.retry(domain: domain) }
        case .signIn:
            store.logout()
        case .reauthorize:
            Task { await store.migrateSyncSecrets() }
        case .resolveConflict:
            onOpenConflicts()
        case .updateServer, .none:
            break
        }
    }
}

/// 离屏快照 fixture：固定 5 种失败，数据在 init 备好，不访问 store/网络。
struct SyncFailureFixtureView: View {
    private let items: [SyncFailureRowItem]

    init() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func record(_ kind: SyncFailureCore.FailureKind, _ action: SyncFailureCore.Action,
                    _ message: String, attempts: Int = 1,
                    retryable: Bool = false, canRetry: Bool = false,
                    pendingDirty: Bool = false, deletes: Int = 0,
                    next: Date? = nil) -> SyncFailureRecord {
            SyncFailureRecord(kind: kind, rawMessage: message, at: now,
                              retryable: retryable, canRetryNow: canRetry,
                              action: action, attempts: attempts, nextRetryAt: next,
                              pendingDirty: pendingDirty, pendingDeletes: deletes)
        }
        items = [
            SyncFailureRowItem(domain: .bookmarks, displayName: SyncDomain.bookmarks.displayName,
                               record: record(.offline, .checkConnection,
                                              "The Internet connection appears to be offline.",
                                              attempts: 2, retryable: true, canRetry: true,
                                              pendingDirty: true, deletes: 1,
                                              next: now.addingTimeInterval(30))),
            SyncFailureRowItem(domain: .history, displayName: SyncDomain.history.displayName,
                               record: record(.auth, .signIn,
                                              "Sync session expired — please sign in again.",
                                              canRetry: false)),
            SyncFailureRowItem(domain: .readingList, displayName: SyncDomain.readingList.displayName,
                               record: record(.serverUpdateRequired, .updateServer,
                                              "Server update required", canRetry: false)),
            SyncFailureRowItem(domain: .agentMemory, displayName: SyncDomain.agentMemory.displayName,
                               record: record(.conflict, .resolveConflict,
                                              "A conflict needs a choice.", canRetry: false)),
            SyncFailureRowItem(domain: .whiteboard, displayName: SyncDomain.whiteboard.displayName,
                               record: record(.decrypt, .reauthorize,
                                              "Sync key is unavailable.", canRetry: false)),
        ]
    }

    var body: some View {
        SettingsContainer {
            SyncFailureListView(items: items, onAction: { _, _ in })
                .accessibilityIdentifier("sync.failures.summary")
        }
        .frame(width: 560, height: 520)
    }
}
