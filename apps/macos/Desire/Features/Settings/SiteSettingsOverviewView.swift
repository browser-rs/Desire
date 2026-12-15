import SwiftUI

/// 站点设置总览（v0.9.25 ①-1）：跨四个 Store 列出所有带覆盖的站点，支持搜索、
/// 单站清除与全部清除（只清覆盖，不动 Cookie/站点数据/书签/历史）。
struct SiteSettingsOverviewView: View {
    @ObservedObject var siteSettingsStore: SiteSettingsStore
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject private var agentPrefs = SiteAgentPreferenceStore.shared
    @ObservedObject private var memory = AgentMemoryStore.shared

    @State private var query = ""
    @State private var pendingClearHost: String?
    @State private var confirmClearAll = false
    @State private var note: String?

    private var model: SiteSettingsOverviewModel {
        SiteSettingsOverviewModel(siteSettings: siteSettingsStore, permissions: permissionStore)
    }

    var body: some View {
        let rows = model.rows(query: query)
        let total = model.rows(query: "").count
        SettingsContainer {
            SettingsSection(
                title: String(localized: "Sites"),
                subtitle: String(localized: "Per-site overrides from browsing settings, Agent preferences, permissions and site memory. Clearing removes overrides only — cookies, storage, bookmarks and history stay."),
                icon: "globe"
            ) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField(String(localized: "Search sites or overrides…"), text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .accessibilityIdentifier("sites.search")
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(String(localized: "\(rows.count) of \(total) site(s)"))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                SettingsRowDivider()

                if rows.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "globe")
                            .font(.system(size: 22))
                            .foregroundStyle(.tertiary)
                        Text(query.isEmpty
                             ? String(localized: "No site overrides yet")
                             : String(localized: "No matching sites"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 26)
                } else {
                    ForEach(Array(rows.enumerated()), id: \.element.host) { index, row in
                        rowView(row)
                        if index < rows.count - 1 { SettingsRowDivider() }
                    }
                }
                SettingsRowDivider()
                HStack {
                    if let note {
                        Text(note)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(String(localized: "Clear All Site Settings…")) {
                        confirmClearAll = true
                    }
                    .disabled(total == 0)
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
        .alert(String(localized: "Clear Site Settings"), isPresented: Binding(
            get: { pendingClearHost != nil },
            set: { if !$0 { pendingClearHost = nil } }
        )) {
            Button(String(localized: "Clear"), role: .destructive) {
                if let host = pendingClearHost {
                    model.clear(host: host)
                    note = String(localized: "Cleared overrides for \(host).")
                }
                pendingClearHost = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingClearHost = nil }
        } message: {
            Text(String(localized: "Remove all overrides for \(pendingClearHost ?? "")? Cookies, storage, bookmarks and history are not touched."))
        }
        .alert(String(localized: "Clear All Site Settings"), isPresented: $confirmClearAll) {
            Button(String(localized: "Clear All"), role: .destructive) {
                model.clearAll()
                note = String(localized: "Cleared overrides for all sites.")
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Remove every per-site override (browsing, Agent preferences, permissions, site memory)? Cookies, storage, bookmarks and history are not touched."))
        }
    }

    private func rowView(_ row: SiteSettingsOverviewCore.Row) -> some View {
        let tokens = row.overrides + row.agentFlags + (row.siteMemoryDisabled ? ["site-memory-off"] : []) + row.permissions
        return SettingsRow(row.host, systemImage: "globe") {
            HStack(spacing: 8) {
                Text(tokens.prefix(4).joined(separator: " · ") + (tokens.count > 4 ? " +\(tokens.count - 4)" : ""))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .help(tokens.joined(separator: "\n"))
                Spacer(minLength: 4)
                Button(String(localized: "Clear")) {
                    pendingClearHost = row.host
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.red.opacity(0.85))
                .accessibilityIdentifier("sites.clear.\(row.host)")
            }
        }
    }
}
