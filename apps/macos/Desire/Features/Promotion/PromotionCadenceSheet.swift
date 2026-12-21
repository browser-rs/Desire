import SwiftUI

/// 运营发布节奏护栏 Sheet（v0.9.41 P-13）：本机账号策略编辑 + 用量/下一次可发预览。
struct PromotionCadenceSheet: View {
    let account: PromotionAccount
    @ObservedObject private var store = PromotionCadenceStore.shared
    @ObservedObject private var publications = PromotionPublicationStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var enabled: Bool
    @State private var max24Text: String
    @State private var max7Text: String
    @State private var intervalText: String
    @State private var error: String?
    @State private var message: String?
    @State private var confirmingReset = false

    init(account: PromotionAccount) {
        self.account = account
        let policy = PromotionCadenceStore.shared.policy(for: account.id)
        _enabled = State(initialValue: policy != nil)
        _max24Text = State(initialValue: String(policy?.maxPer24Hours ?? 5))
        _max7Text = State(initialValue: String(policy?.maxPer7Days ?? 20))
        _intervalText = State(initialValue: String(policy?.minIntervalMinutes ?? 30))
    }

    private var status: PromotionCadenceService.AccountStatus {
        PromotionCadenceService.status(accountID: account.id)
    }

    var body: some View {
        let current = status
        DesireSheetScaffold(
            icon: "speedometer",
            title: String(localized: "Publishing Cadence"),
            subtitle: "\(account.platform) · \(account.handle)",
            width: 640,
            height: 500,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Local guard only — not a platform rate limit. It does not change platform limits or publish posts."))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(String(localized: "Limit publishing rhythm"), isOn: $enabled)
                                .accessibilityIdentifier("promotion.cadence.enabled")
                            HStack(alignment: .top, spacing: 16) {
                                cadenceField(String(localized: "Max in past 24 hours"), text: $max24Text,
                                             id: "promotion.cadence.max24")
                                cadenceField(String(localized: "Max in past 7 days"), text: $max7Text,
                                             id: "promotion.cadence.max7")
                                cadenceField(String(localized: "Minimum interval (minutes)"), text: $intervalText,
                                             id: "promotion.cadence.interval")
                            }
                            .disabled(!enabled)
                        }
                    }
                    statusCard(current)
                    if let error {
                        DesireSheetNotice(kind: .error, message: error)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("promotion.cadence.error")
                    } else if let message {
                        DesireSheetNotice(kind: .info, message: message)
                            .accessibilityIdentifier("promotion.cadence.message")
                    }
                    Text(String(localized: "Local policy only. Does not publish posts or change platform limits."))
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            },
            footer: {
                HStack(spacing: 8) {
                    if store.configUnreadable {
                        Button(String(localized: "Reset Cadence Configuration")) { confirmingReset = true }
                            .buttonStyle(.bordered).controlSize(.small)
                            .accessibilityIdentifier("promotion.cadence.reset")
                    }
                    Spacer()
                    Button(String(localized: "Clear Limit")) { clear() }
                        .buttonStyle(.bordered).controlSize(.small)
                        .disabled(store.configUnreadable)
                        .accessibilityIdentifier("promotion.cadence.clear")
                    Button(String(localized: "Save")) { save() }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                        .disabled(store.configUnreadable)
                        .accessibilityIdentifier("promotion.cadence.save")
                }
            }
        )
        .accessibilityIdentifier("promotion.cadence.sheet")
        .alert(String(localized: "Reset cadence configuration?"), isPresented: $confirmingReset) {
            Button(String(localized: "Reset"), role: .destructive) { resetConfig() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This clears the unreadable local cadence policy for every account. It does not change accounts, sessions or published posts."))
        }
    }

    private func cadenceField(_ label: String, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            TextField("", text: text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 112)
                .accessibilityIdentifier(id)
        }
    }

    private func statusCard(_ current: PromotionCadenceService.AccountStatus) -> some View {
        let ev = current.evaluation
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: ev.allowed ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(ev.allowed ? Color.green : Color.orange)
                Text(ev.allowed ? String(localized: "Allowed") : String(localized: "Blocked"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ev.allowed ? Color.green : Color.orange)
                if let code = ev.blockedBy.first {
                    Text(code).font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if current.configUnreadable {
                    Text(String(localized: "Cadence configuration unreadable"))
                        .font(.caption2).foregroundStyle(.orange)
                }
            }
            if let policy = current.policy {
                Text(String(format: String(localized: "Used %lld / %lld in 24h · %lld / %lld in 7d"),
                            Int64(ev.used24h), Int64(policy.maxPer24Hours),
                            Int64(ev.used7d), Int64(policy.maxPer7Days)))
                    .font(.system(size: 11, design: .monospaced))
            } else if !current.configUnreadable {
                Text(String(format: String(localized: "Used %lld in 24h · %lld in 7d"),
                            Int64(ev.used24h), Int64(ev.used7d)))
                    .font(.system(size: 11, design: .monospaced))
                Text(String(localized: "No local cadence limit configured."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !ev.blockedBy.isEmpty {
                Text(PromotionCadenceService.message(for: ev.blockedBy.first ?? ""))
                    .font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let last = ev.lastSubmittedAt {
                HStack(spacing: 6) {
                    Text(String(localized: "Last submitted")).font(.caption).foregroundStyle(.secondary)
                    Text(last, format: .dateTime.month().day().hour().minute())
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let next = ev.nextAllowedAt {
                HStack(spacing: 6) {
                    Text(String(localized: "Next allowed")).font(.caption).foregroundStyle(.secondary)
                    Text(next, format: .dateTime.month().day().hour().minute())
                        .font(.caption.weight(.semibold))
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
        .accessibilityIdentifier("promotion.cadence.status")
    }

    private func integer(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Int(trimmed) else { return nil }
        return value
    }

    private func save() {
        error = nil
        message = nil
        if !enabled {
            clear()
            return
        }
        guard let max24 = integer(max24Text), let max7 = integer(max7Text),
              let interval = integer(intervalText) else {
            error = String(localized: "Enter whole numbers for cadence limits.")
            return
        }
        let result = PromotionCadenceService.set(accountID: account.id, maxPer24Hours: max24,
                                                 maxPer7Days: max7, minIntervalMinutes: interval)
        if result["ok"] as? Bool == true {
            message = String(localized: "Cadence limit saved.")
        } else {
            error = result["message"] as? String ?? String(localized: "Could not save cadence limit.")
        }
    }

    private func clear() {
        error = nil
        message = nil
        let result = PromotionCadenceService.clear(accountID: account.id)
        if result["ok"] as? Bool == true {
            enabled = false
            max24Text = "5"
            max7Text = "20"
            intervalText = "30"
            message = String(localized: "Cadence limit cleared.")
        } else {
            error = result["message"] as? String ?? String(localized: "Could not clear cadence limit.")
        }
    }

    private func resetConfig() {
        error = nil
        message = nil
        let result = PromotionCadenceService.resetConfig(confirm: true, accountID: account.id)
        if result["ok"] as? Bool == true {
            enabled = false
            max24Text = "5"
            max7Text = "20"
            intervalText = "30"
            message = String(localized: "Reset completed.")
        } else {
            error = result["message"] as? String ?? String(localized: "Could not reset cadence configuration.")
        }
    }
}

/// 离屏快照夹具（`promotioncadence`）：固定策略 5/20/30 与用量，数据在 init 备好，不访问 Store。
struct PromotionCadenceFixtureView: View {
    private let policy: PromotionCadenceCore.Policy
    private let allowed: PromotionCadenceCore.Evaluation
    private let blocked: PromotionCadenceCore.Evaluation

    init() {
        let anchor = Date(timeIntervalSince1970: 1_800_000_000)
        let calendar = Calendar.current
        let next = calendar.date(bySettingHour: 3, minute: 10, second: 0, of: anchor) ?? anchor
        let last = anchor.addingTimeInterval(-4 * 3600)
        policy = PromotionCadenceCore.Policy(maxPer24Hours: 5, maxPer7Days: 20,
                                             minIntervalMinutes: 30, updatedAt: anchor)
        allowed = PromotionCadenceCore.Evaluation(
            allowed: true, blockedBy: [], used24h: 2, used7d: 7,
            remaining24h: 3, remaining7d: 13, lastSubmittedAt: last, nextAllowedAt: nil)
        blocked = PromotionCadenceCore.Evaluation(
            allowed: false, blockedBy: ["cadence-daily-limit"], used24h: 5, used7d: 7,
            remaining24h: 0, remaining7d: 13, lastSubmittedAt: next.addingTimeInterval(-30 * 60),
            nextAllowedAt: next)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "speedometer").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Publishing Cadence")).font(.headline)
                    Text(String(localized: "Publishing Cadence · Local preview"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("5 / 20 / 30").font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Text(String(localized: "Local guard only — not a platform rate limit. It does not change platform limits or publish posts."))
                .font(.caption).foregroundStyle(.secondary)
            card(title: String(localized: "Allowed state"), evaluation: allowed)
            card(title: String(localized: "Blocked state"), evaluation: blocked)
            Text(String(localized: "Local policy only. Does not publish posts or change platform limits."))
                .font(.caption2).foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("promotion.cadence.fixture")
    }

    private func card(title: String, evaluation ev: PromotionCadenceCore.Evaluation) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Image(systemName: ev.allowed ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(ev.allowed ? Color.green : Color.orange)
                Text(ev.allowed ? String(localized: "Allowed") : String(localized: "Blocked"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ev.allowed ? Color.green : Color.orange)
                if let code = ev.blockedBy.first {
                    Text(code).font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            Text(String(format: String(localized: "Used %lld / %lld in 24h · %lld / %lld in 7d"),
                        Int64(ev.used24h), Int64(policy.maxPer24Hours),
                        Int64(ev.used7d), Int64(policy.maxPer7Days)))
                .font(.system(size: 11, design: .monospaced))
            Text(String(format: String(localized: "Policy %lld/24h · %lld/7d · %lld min interval"),
                        Int64(policy.maxPer24Hours), Int64(policy.maxPer7Days),
                        Int64(policy.minIntervalMinutes)))
                .font(.caption).foregroundStyle(.secondary)
            if !ev.blockedBy.isEmpty {
                Text(PromotionCadenceService.message(for: ev.blockedBy.first ?? ""))
                    .font(.caption).foregroundStyle(.orange)
            }
            if let last = ev.lastSubmittedAt {
                HStack(spacing: 6) {
                    Text(String(localized: "Last submitted")).font(.caption).foregroundStyle(.secondary)
                    Text(last, format: .dateTime.month().day().hour().minute())
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let next = ev.nextAllowedAt {
                HStack(spacing: 6) {
                    Text(String(localized: "Next allowed")).font(.caption).foregroundStyle(.secondary)
                    Text(next, format: .dateTime.month().day().hour().minute())
                        .font(.caption.weight(.semibold))
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
    }
}
