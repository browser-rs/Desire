import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 出站政策与账本设置（v0.9.12 ②-1）。限频只拒绝，不自动发送；账本不存正文。
struct OutboundSettingsSection: View {
    @Environment(\.appAccent) private var appAccent
    @ObservedObject private var store = OutboundStore.shared

    @State private var emailHourly = ""
    @State private var emailDaily = ""
    @State private var dppHourly = ""
    @State private var dppDaily = ""
    @State private var blockedRecipients = ""
    @State private var blockedDomains = ""
    @State private var errorText: String?
    @State private var confirmClear = false
    @State private var exportMessage: String?

    var body: some View {
        SettingsSection(
            title: String(localized: "Outbound"),
            subtitle: String(localized: "Email and page-declared sends always ask for confirmation. Rate limits only block; they never auto-send. Mail.app is the only send transport."),
            icon: "paperplane"
        ) {
            VStack(spacing: 0) {
                SettingsRow(
                    String(localized: "Rate Limits"),
                    subtitle: String(localized: "Counts only successful sends, separately for email and page actions."),
                    systemImage: "gauge.with.dots.needle.bottom.50percent"
                ) {
                    Toggle("", isOn: Binding(
                        get: { store.policy.enabled },
                        set: { value in
                            var policy = store.policy
                            policy.enabled = value
                            store.updatePolicy(policy)
                        }))
                        .labelsHidden()
                        .tint(appAccent)
                        .accessibilityLabel(Text("Enable outbound rate limits"))
                }
                SettingsRowDivider()
                SettingsRow(String(localized: "Email per Hour"),
                            subtitle: String(localized: "Successful emails in the last hour."),
                            systemImage: "envelope") { field($emailHourly, "Email hourly limit") }
                SettingsRowDivider()
                SettingsRow(String(localized: "Email per Day"),
                            subtitle: String(localized: "Successful emails today."),
                            systemImage: "calendar") { field($emailDaily, "Email daily limit") }
                SettingsRowDivider()
                SettingsRow(String(localized: "Page Actions per Hour"),
                            subtitle: String(localized: "Successful DPP outbound actions in the last hour."),
                            systemImage: "hand.tap") { field($dppHourly, "Page action hourly limit") }
                SettingsRowDivider()
                SettingsRow(String(localized: "Page Actions per Day"),
                            subtitle: String(localized: "Successful DPP outbound actions today."),
                            systemImage: "calendar.badge.clock") { field($dppDaily, "Page action daily limit") }
                SettingsRowDivider()
                SettingsRow(String(localized: "Blocked Recipients"),
                            subtitle: String(localized: "Comma-separated email addresses. A match blocks the send."),
                            systemImage: "hand.raised") {
                    listField($blockedRecipients, label: "Blocked recipients")
                }
                SettingsRowDivider()
                SettingsRow(String(localized: "Blocked Domains"),
                            subtitle: String(localized: "Comma-separated domains; subdomains are covered."),
                            systemImage: "globe.badge.chevron.backward") {
                    listField($blockedDomains, label: "Blocked domains")
                }
                if let errorText {
                    Text(errorText)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                }
                HStack {
                    Spacer()
                    Button(String(localized: "Save Outbound Limits")) { saveDrafts() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(errorText != nil)
                }
                .padding(14)
            }
        }

        SettingsSection(
            title: String(localized: "Outbound History"),
            subtitle: String(localized: "Recipients, subjects and statuses are kept locally; message bodies are never stored."),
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
                    SettingsRow(String(localized: "No outbound records"),
                                subtitle: String(localized: "Sends and denials will appear here."),
                                systemImage: "tray") { EmptyView() }
                } else {
                    ForEach(Array(store.records.prefix(8))) { record in
                        SettingsRowDivider()
                        SettingsRow(record.subject?.isEmpty == false ? record.subject! : record.channel.rawValue,
                                    subtitle: recordSubtitle(record),
                                    systemImage: icon(record.status)) {
                            Text(record.status.rawValue)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(record.status == .sent ? .primary : .secondary)
                        }
                    }
                }
            }
        }
        .alert(String(localized: "Clear outbound history?"), isPresented: $confirmClear) {
            Button(String(localized: "Clear"), role: .destructive) { store.clear() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("This removes the local outbound ledger. It cannot recall anything already sent.")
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

    private func field(_ text: Binding<String>, _ label: String) -> some View {
        SettingsTextField(placeholder: "20", text: text, width: 72)
            .accessibilityLabel(Text(label))
    }

    private func listField(_ text: Binding<String>, label: String) -> some View {
        TextField(String(localized: "comma, separated"), text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 220)
            .accessibilityLabel(Text(label))
    }

    private func loadDrafts() {
        let policy = store.policy
        emailHourly = "\(policy.emailHourlyLimit)"
        emailDaily = "\(policy.emailDailyLimit)"
        dppHourly = "\(policy.dppHourlyLimit)"
        dppDaily = "\(policy.dppDailyLimit)"
        blockedRecipients = policy.blockedRecipients.joined(separator: ", ")
        blockedDomains = policy.blockedDomains.joined(separator: ", ")
        errorText = nil
    }

    private func saveDrafts() {
        errorText = nil
        func value(_ raw: String, label: String) -> Int? {
            guard let number = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
                  number > 0 else {
                errorText = String(localized: "\(label) must be a positive whole number.")
                return nil
            }
            return number
        }
        guard let eh = value(emailHourly, label: String(localized: "Email hourly limit")),
              let ed = value(emailDaily, label: String(localized: "Email daily limit")),
              let dh = value(dppHourly, label: String(localized: "Page action hourly limit")),
              let dd = value(dppDaily, label: String(localized: "Page action daily limit")) else {
            return
        }
        var policy = store.policy
        policy.emailHourlyLimit = eh
        policy.emailDailyLimit = ed
        policy.dppHourlyLimit = dh
        policy.dppDailyLimit = dd
        policy.blockedRecipients = list(blockedRecipients)
        policy.blockedDomains = list(blockedDomains)
        store.updatePolicy(policy)
        loadDrafts()
    }

    private func list(_ raw: String) -> [String] {
        raw.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
    }

    private func summaryText(_ summary: OutboundCore.Summary) -> String {
        "\(summary.sent) sent · \(summary.denied) denied · \(summary.blocked) blocked · \(summary.failed) failed · \(summary.unknown) unknown"
    }

    private func recordSubtitle(_ record: OutboundCore.Record) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        let recipients = record.recipients.prefix(3).joined(separator: ", ")
        return "\(formatter.string(from: record.createdAt)) · \(record.channel.rawValue) · \(recipients.isEmpty ? "recipient not declared" : recipients)"
    }

    private func icon(_ status: OutboundCore.Status) -> String {
        switch status {
        case .sent: return "paperplane.fill"
        case .denied: return "xmark.circle"
        case .blocked: return "hand.raised"
        case .failed: return "exclamationmark.triangle"
        case .unknown: return "questionmark.circle"
        }
    }

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "desire-outbound.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.exportCSV(to: url)
            exportMessage = String(localized: "Exported to \(url.path)")
        } catch {
            exportMessage = error.localizedDescription
        }
    }
}
