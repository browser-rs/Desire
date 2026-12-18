import SwiftUI

/// 账号身份观测历史 Sheet（v0.9.39 P-11）：只读时间线 + 清理；不授权。
struct PromotionIdentityHistorySheet: View {
    let account: PromotionAccount
    private let injectedEntries: [PromotionIdentityHistoryCore.Entry]?
    private let injectedBindingHash: String?
    @ObservedObject private var store = PromotionIdentityHistoryStore.shared
    @ObservedObject private var sessions = PromotionAccountSessionStore.shared
    @State private var confirmingClear = false
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    init(account: PromotionAccount,
         entries: [PromotionIdentityHistoryCore.Entry]? = nil,
         currentBindingHash: String? = nil) {
        self.account = account
        self.injectedEntries = entries
        self.injectedBindingHash = currentBindingHash
    }

    private var entries: [PromotionIdentityHistoryCore.Entry] {
        injectedEntries ?? store.entries(for: account.id)
    }

    private var currentBindingHash: String? {
        if let injectedBindingHash { return injectedBindingHash }
        return sessions.session(for: account.id).map(PromotionPublicationCore.bindingHash)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Identity History"))
                        .font(.headline)
                    Text("\(account.platform) · \(account.handle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            HStack(spacing: 6) {
                Image(systemName: currentBindingHash == nil ? "link.badge.plus" : "link")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text(currentBindingHash == nil
                     ? String(localized: "No session binding configured")
                     : String(format: String(localized: "Current binding %@"), String(currentBindingHash?.prefix(8) ?? "")))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: String(localized: "%lld observation(s)"), entries.count))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            if store.loadWarning != nil, injectedEntries == nil {
                Text(String(localized: "History file was unreadable; a new history will be created on the next check."))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if entries.isEmpty {
                Text(String(localized: "No identity checks recorded for this account yet."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(entries) { entry in
                            row(entry)
                                .accessibilityIdentifier("ops.identityHistory.row.\(entry.id.uuidString)")
                        }
                    }
                    .padding(2)
                }
                .accessibilityIdentifier("ops.identityHistory.list")
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("ops.identityHistory.message")
            }
            HStack {
                Text(String(localized: "History is local metadata only and never authorizes publishing or preparation."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if !entries.isEmpty, injectedEntries == nil {
                    Button(String(localized: "Clear History…"), role: .destructive) {
                        confirmingClear = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("ops.identityHistory.clear")
                }
            }
        }
        .padding(16)
        .frame(width: 640, height: 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("ops.identityHistory.sheet")
        .alert(String(localized: "Clear identity history?"), isPresented: $confirmingClear) {
            Button(String(localized: "Clear"), role: .destructive) {
                let removed = store.clear(accountID: account.id)
                message = String(format: String(localized: "Removed %lld history entry(s)"), removed)
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This only removes local observation metadata for this account. It does not change the account binding or browser cookies."))
        }
    }

    @ViewBuilder
    private func row(_ entry: PromotionIdentityHistoryCore.Entry) -> some View {
        let current = currentBindingHash == entry.bindingHash
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: entry.identityMatched ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(entry.identityMatched ? Color.green : Color.orange)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.checkedAt, format: .dateTime.year().month().day().hour().minute().second())
                        .font(.system(size: 10.5, design: .monospaced))
                    Text(changeTitle(entry.changeKind))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(changeColor(entry.changeKind))
                    if !current {
                        Text(String(localized: "previous binding"))
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                Text("\(entry.source) · \(entry.code)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                if let stableID = entry.stableID, !stableID.isEmpty {
                    Text(String(format: String(localized: "Stable ID: %@"), stableID))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                } else if !entry.identityMatched {
                    Text(String(localized: "Identity check did not match at this time"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
    }

    private func changeTitle(_ kind: PromotionIdentityHistoryCore.ChangeKind) -> String {
        switch kind {
        case .first: return String(localized: "First check")
        case .unchanged: return String(localized: "Unchanged")
        case .recovered: return String(localized: "Recovered")
        case .stableIDChanged: return String(localized: "Stable ID changed")
        case .identityMismatch: return String(localized: "Identity changed")
        case .bindingChanged: return String(localized: "Binding changed")
        case .unavailable: return String(localized: "Check unavailable")
        }
    }

    private func changeColor(_ kind: PromotionIdentityHistoryCore.ChangeKind) -> Color {
        switch kind {
        case .identityMismatch, .stableIDChanged: return .orange
        case .bindingChanged: return .secondary
        case .unavailable: return .secondary
        case .first, .unchanged, .recovered: return .secondary
        }
    }
}

/// 离屏快照夹具（`operationsidentityhistory`）：固定 4 条观测在 init 备好。
struct PromotionIdentityHistoryFixtureView: View {
    private let account: PromotionAccount
    private let entries: [PromotionIdentityHistoryCore.Entry]

    init() {
        let accountID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        account = PromotionAccount(id: accountID, platform: "Discourse", handle: "demo")
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        entries = [
            .init(id: UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1")!,
                  accountID: accountID, bindingHash: "currenthash-9f3a", origin: "https://forum.example",
                  checkedAt: base, identityMatched: true, source: "discourse-session-and-visible-dom",
                  stableID: "11", code: "session-and-dom-matched", changeKind: .unchanged),
            .init(id: UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2")!,
                  accountID: accountID, bindingHash: "currenthash-9f3a", origin: "https://forum.example",
                  checkedAt: base.addingTimeInterval(-3600), identityMatched: true, source: "discourse-session-and-visible-dom",
                  stableID: "11", code: "session-and-dom-matched", changeKind: .stableIDChanged),
            .init(id: UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3")!,
                  accountID: accountID, bindingHash: "oldhash-1234", origin: "https://forum.example",
                  checkedAt: base.addingTimeInterval(-7200), identityMatched: false, source: "none",
                  stableID: nil, code: "visible-identity-mismatch", changeKind: .bindingChanged),
            .init(id: UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa4")!,
                  accountID: accountID, bindingHash: "oldhash-1234", origin: "https://forum.example",
                  checkedAt: base.addingTimeInterval(-10800), identityMatched: true, source: "discourse-session-and-visible-dom",
                  stableID: "11", code: "session-and-dom-matched", changeKind: .first),
        ]
    }

    var body: some View {
        PromotionIdentityHistorySheet(account: account, entries: entries,
                                      currentBindingHash: "currenthash-9f3a")
    }
}
