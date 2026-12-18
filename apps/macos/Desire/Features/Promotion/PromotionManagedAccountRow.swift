import Foundation
import SwiftUI

struct PromotionManagedAccountRow: View {
    struct Actions {
        let edit: () -> Void
        let session: () -> Void
        let cadence: () -> Void
        let verify: () -> Void
        let toggleActive: () -> Void
        let unbind: () -> Void
        let remove: () -> Void
        let history: () -> Void
    }
    let account: PromotionAccount
    let binding: PromotionAccountSession?
    let containerAvailable: Bool
    let observation: PromotionIdentityObservation?
    let checking: Bool
    var historyCount: Int = 0
    var latestChangeKind: PromotionIdentityHistoryCore.ChangeKind? = nil
    let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(account.platform + " · " + account.handle).font(.headline).textSelection(.enabled)
                Text(account.isActive ? String(localized: "Account enabled") : String(localized: "Account paused"))
                    .font(.caption).foregroundStyle(account.isActive ? .primary : .secondary)
                Spacer()
                Button("Edit", action: actions.edit)
                Button(account.isActive ? String(localized: "Pause Account") : String(localized: "Resume Account"), action: actions.toggleActive)
                    .accessibilityIdentifier("ops.account.toggle.\(account.id.uuidString)")
                Button("Delete", role: .destructive, action: actions.remove)
            }
            HStack {
                Text(account.domain.label)
                if binding == nil { Text("Session not configured") }
                else if !containerAvailable { Text("Account container unavailable") }
                else { Text("Dedicated session configured") }
                Spacer()
                if checking { ProgressView().controlSize(.small) }
            }.font(.caption).foregroundStyle(.secondary)
            if let observation {
                HStack {
                    Text(observation.identityMatched ? String(localized: "Identity matched at check time") : String(localized: "Identity check failed"))
                    Text(observation.checkedAt, format: .dateTime.month().day().hour().minute())
                    if let latestChangeKind, Self.warningKinds.contains(latestChangeKind) {
                        Text(Self.changeTitle(latestChangeKind))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("ops.account.identityChange.\(account.id.uuidString)")
                    }
                }.font(.caption)
                Text(observation.source + " · " + observation.code).font(.caption2).foregroundStyle(.secondary)
            } else { Text("Identity not checked for this binding").font(.caption).foregroundStyle(.secondary) }
            if !account.note.isEmpty { Text(account.note).font(.caption).lineLimit(2).foregroundStyle(.secondary) }
            if let raw = account.url, let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                Link(raw, destination: url).font(.caption).lineLimit(1)
            }
            HStack {
                Button("Account Browser Session", action: actions.session)
                Button(String(localized: "Publishing Cadence…"), action: actions.cadence)
                    .accessibilityIdentifier("promotion.cadence.open")
                Button("Check Account Identity", action: actions.verify)
                    .disabled(!account.isActive || binding == nil || !containerAvailable || checking)
                Button(historyCount > 0 ? String(format: String(localized: "Identity History (%lld)"), historyCount) : String(localized: "Show Identity History"),
                       action: actions.history)
                    .accessibilityIdentifier("ops.account.identityHistory.\(account.id.uuidString)")
                Button("Unbind Session", action: actions.unbind).disabled(binding == nil)
                Spacer()
                Text("\(account.snapshots.count) " + String(localized: "snapshots")).font(.caption).foregroundStyle(.secondary)
            }.controlSize(.small)
        }.padding(12).background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
            .accessibilityIdentifier("ops.account.row.\(account.id.uuidString)")
    }

    private static let warningKinds: Set<PromotionIdentityHistoryCore.ChangeKind> = [
        .bindingChanged, .identityMismatch, .stableIDChanged, .unavailable
    ]

    private static func changeTitle(_ kind: PromotionIdentityHistoryCore.ChangeKind) -> String {
        switch kind {
        case .bindingChanged: return String(localized: "Binding changed")
        case .identityMismatch: return String(localized: "Identity changed")
        case .stableIDChanged: return String(localized: "Stable ID changed")
        case .unavailable: return String(localized: "Check unavailable")
        case .first, .unchanged, .recovered: return ""
        }
    }
}
