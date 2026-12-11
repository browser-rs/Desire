import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 消费政策与账本设置（v0.9.11 ②-1）。
/// 限额只对本应用内经 DPP checkout 的 place-order 生效；不拦截用户手动下单，
/// 也不提供“限额内自动购买”。
struct PurchasesSettingsSection: View {
    @Environment(\.appAccent) private var appAccent
    @ObservedObject private var store = PurchaseStore.shared

    @State private var currencyDraft = ""
    @State private var perPurchase = ""
    @State private var daily = ""
    @State private var monthly = ""
    @State private var blocked = ""
    @State private var trusted = ""
    @State private var errorText: String?
    @State private var confirmClear = false
    @State private var exportMessage: String?
    @State private var ordinaryAllowDraft = ""

    var body: some View {
        SettingsSection(
            title: String(localized: "Purchases"),
            subtitle: String(localized: "Limits apply only to DPP checkout place-order inside Desire; every order still asks for confirmation. Card numbers and payment passwords are never read or stored."),
            icon: "cart"
        ) {
            VStack(spacing: 0) {
                SettingsRow(
                    String(localized: "Purchase Limits"),
                    subtitle: String(localized: "When enabled, an order above a limit is blocked. Amounts come from the page's declared order summary."),
                    systemImage: "shield.lefthalf.filled"
                ) {
                    Toggle("", isOn: Binding(
                        get: { store.policy.enabled },
                        set: { enabled in
                            var policy = store.policy
                            policy.enabled = enabled
                            store.updatePolicy(policy)
                        }))
                        .labelsHidden()
                        .tint(appAccent)
                        .accessibilityLabel(Text("Enable purchase limits"))
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Limit Currency"),
                    subtitle: String(localized: "Three-letter ISO code. Orders in another currency are not converted and do not use these limits."),
                    systemImage: "colon.currency.dollar"
                ) {
                    SettingsTextField(placeholder: "USD", text: $currencyDraft, width: 86)
                        .accessibilityLabel(Text("Limit currency"))
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Per-purchase Limit"),
                    subtitle: String(localized: "Leave empty for no limit."),
                    systemImage: "1.circle"
                ) {
                    limitField($perPurchase, label: "Per-purchase limit")
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Daily Limit"),
                    subtitle: String(localized: "Sum of completed purchases today in the limit currency."),
                    systemImage: "calendar"
                ) {
                    limitField($daily, label: "Daily limit")
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Monthly Limit"),
                    subtitle: String(localized: "Sum of completed purchases this month in the limit currency."),
                    systemImage: "calendar.badge.clock"
                ) {
                    limitField($monthly, label: "Monthly limit")
                }
                SettingsRowDivider()
                merchantRow(
                    title: String(localized: "Blocked Merchants"),
                    subtitle: String(localized: "Comma-separated names or fragments. A match blocks the order."),
                    text: $blocked, icon: "hand.raised")
                SettingsRowDivider()
                merchantRow(
                    title: String(localized: "Trusted Merchants"),
                    subtitle: String(localized: "Removes the unknown-merchant note. It never auto-approves an order."),
                    text: $trusted, icon: "checkmark.seal")
                if let errorText {
                    Text(errorText)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                }
                HStack {
                    Spacer()
                    Button(String(localized: "Save Limits")) { saveDrafts() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(errorText != nil)
                }
                .padding(14)
            }
        }

        SettingsSection(
            title: String(localized: "Ordinary Checkout"),
            subtitle: String(localized: "On pages that are not DPP checkout, a pay/buy/place-order button with a visible total still asks for confirmation; the amount and merchant are read from the page on a best-effort basis. Card numbers and passwords are never read."),
            icon: "creditcard"
        ) {
            VStack(spacing: 0) {
                SettingsRow(
                    String(localized: "Protect Ordinary Checkout Pages"),
                    subtitle: String(localized: "The guard never guesses: if no labeled total is found, the click proceeds through the normal approval."),
                    systemImage: "checkmark.shield"
                ) {
                    Toggle("", isOn: Binding(
                        get: { OrdinaryCheckoutSettings.enabled },
                        set: { OrdinaryCheckoutSettings.setEnabled($0) }))
                        .labelsHidden()
                        .tint(appAccent)
                        .accessibilityLabel(Text("Protect ordinary checkout pages"))
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Skip These Sites"),
                    subtitle: String(localized: "Comma-separated hosts (subdomains included). Skipped sites still use the normal click approval."),
                    systemImage: "list.bullet"
                ) {
                    HStack(spacing: 8) {
                        SettingsTextField(placeholder: "shop.example.com",
                                          text: $ordinaryAllowDraft, width: 210)
                            .accessibilityLabel(Text("Ordinary checkout allow list"))
                        Button(String(localized: "Save")) {
                            OrdinaryCheckoutSettings.setAllowHosts(
                                ordinaryAllowDraft.split(separator: ",").map(String.init))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .onAppear {
                ordinaryAllowDraft = OrdinaryCheckoutSettings.allowHosts.joined(separator: ", ")
            }
        }

        SettingsSection(
            title: String(localized: "Purchase History"),
            subtitle: String(localized: "Completed, denied and failed orders. Unknown amounts are counted but never treated as zero."),
            icon: "list.bullet.rectangle"
        ) {
            VStack(spacing: 0) {
                let summary = store.summary
                SettingsRow(
                    String(localized: "This Month"),
                    subtitle: summaryText(summary),
                    systemImage: "chart.bar"
                ) {
                    HStack(spacing: 8) {
                        Button(String(localized: "Export CSV…")) { exportCSV() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(store.records.isEmpty)
                        Button(String(localized: "Clear"), role: .destructive) {
                            confirmClear = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(store.records.isEmpty)
                    }
                }
                if store.records.isEmpty {
                    SettingsRow(String(localized: "No purchases recorded"),
                                subtitle: String(localized: "Orders will appear here after a place-order confirmation."),
                                systemImage: "tray") {
                        EmptyView()
                    }
                } else {
                    ForEach(Array(store.records.prefix(8))) { record in
                        SettingsRowDivider()
                        SettingsRow(
                            record.merchant,
                            subtitle: recordSubtitle(record),
                            systemImage: record.status == .completed ? "checkmark.circle"
                                : (record.status == .denied ? "xmark.circle" : "exclamationmark.triangle")
                        ) {
                            Text(amountText(record))
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(record.status == .completed ? .primary : .secondary)
                        }
                    }
                }
            }
        }
        .alert(String(localized: "Clear purchase history?"), isPresented: $confirmClear) {
            Button(String(localized: "Clear"), role: .destructive) { store.clear() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("This removes the local ledger. It does not affect any order on the website.")
        }
        .alert(String(localized: "Export"), isPresented: Binding(
            get: { exportMessage != nil },
            set: { if !$0 { exportMessage = nil } })) {
            Button(String(localized: "OK"), role: .cancel) { exportMessage = nil }
        } message: {
            Text(exportMessage ?? "")
        }
        .onAppear(perform: loadDrafts)
    }

    private func limitField(_ text: Binding<String>, label: String) -> some View {
        SettingsTextField(placeholder: String(localized: "No limit"), text: text, width: 110)
            .accessibilityLabel(Text(label))
    }

    private func merchantRow(title: String, subtitle: String,
                             text: Binding<String>, icon: String) -> some View {
        SettingsRow(title, subtitle: subtitle, systemImage: icon) {
            TextField(String(localized: "comma, separated"), text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 220)
                .accessibilityLabel(Text(title))
        }
    }

    private func loadDrafts() {
        currencyDraft = store.policy.currency
        perPurchase = text(store.policy.perPurchaseLimit)
        daily = text(store.policy.dailyLimit)
        monthly = text(store.policy.monthlyLimit)
        blocked = store.policy.blockedMerchants.joined(separator: ", ")
        trusted = store.policy.trustedMerchants.joined(separator: ", ")
        errorText = nil
    }

    private func text(_ value: Decimal?) -> String {
        guard let value else { return "" }
        return "\(value)"
    }

    private func parseLimit(_ raw: String, label: String) -> Decimal? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        guard let value = PurchaseCore.parseAmountString(trimmed) else {
            errorText = String(localized: "\(label) is not a valid amount.")
            return nil
        }
        return value
    }

    private func saveDrafts() {
        errorText = nil
        let per = parseLimit(perPurchase, label: String(localized: "Per-purchase limit"))
        if errorText != nil { return }
        let day = parseLimit(daily, label: String(localized: "Daily limit"))
        if errorText != nil { return }
        let month = parseLimit(monthly, label: String(localized: "Monthly limit"))
        if errorText != nil { return }
        guard let currency = PurchaseCore.normalizeCurrency(currencyDraft) else {
            errorText = String(localized: "Limit currency must be a three-letter ISO code.")
            return
        }
        var policy = store.policy
        policy.currency = currency
        policy.perPurchaseLimit = per
        policy.dailyLimit = day
        policy.monthlyLimit = month
        policy.blockedMerchants = list(blocked)
        policy.trustedMerchants = list(trusted)
        store.updatePolicy(policy)
        loadDrafts()
    }

    private func list(_ raw: String) -> [String] {
        raw.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
    }

    private func summaryText(_ summary: PurchaseCore.Summary) -> String {
        let currency = store.policy.currency
        var parts = [
            "\(PurchaseCore.formatted(summary.monthTotal, currency: currency)) · \(summary.monthCount) " +
                String(localized: "completed"),
        ]
        if summary.monthUnknownAmountCount > 0 {
            parts.append(String(localized: "\(summary.monthUnknownAmountCount) with unknown amount (not counted)"))
        }
        if summary.monthOtherCurrencyCount > 0 {
            parts.append(String(localized: "\(summary.monthOtherCurrencyCount) in another currency (not merged)"))
        }
        return parts.joined(separator: " · ")
    }

    private func recordSubtitle(_ record: PurchaseCore.Record) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        let status: String
        switch record.status {
        case .completed: status = String(localized: "completed")
        case .denied: status = String(localized: "denied")
        case .failed: status = String(localized: "failed")
        }
        return "\(formatter.string(from: record.createdAt)) · \(status) · \(record.host)"
    }

    private func amountText(_ record: PurchaseCore.Record) -> String {
        guard let amount = record.amount, let currency = record.currency else {
            return String(localized: "Unknown")
        }
        return PurchaseCore.formatted(amount, currency: currency)
    }

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "desire-purchases.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.exportCSV(to: url)
            exportMessage = String(localized: "Exported to \(url.path)")
        } catch {
            exportMessage = error.localizedDescription
        }
    }
}
