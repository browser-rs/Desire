import SwiftUI

/// 钓鱼防护（Safe Browsing）设置分区（v0.8.92 件 5）：默认关，打开前就写明"会下载
/// 什么、不会发什么"；状态、立即更新、PhishTank app key、白名单都在这里。
struct SafeBrowsingSettingsSection: View {
    @ObservedObject var store = SafeBrowsingStore.shared

    var body: some View {
        SettingsSection(
            title: "Phishing Protection",
            subtitle: "Warn before you open a site that is on a phishing list.",
            icon: "exclamationmark.shield"
        ) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    SettingsToggleRow(
                        "Phishing Protection",
                        subtitle: "Match the sites you open against a phishing list stored on this Mac.",
                        systemImage: "exclamationmark.shield",
                        isOn: $store.enabled
                    )
                    Text("内置高置信规则默认开启：明显仿冒品牌登录页的地址会在打开前警告（例如把官方域名嵌进别人的注册域）。填入 app key 后，Desire 还会每 24 小时从 PhishTank 下载已知钓鱼站点名单；名单只在本机匹配——浏览时不向任何一方发送你访问的网址，名单超过 7 天没更新时自动停止用该名单拦截。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
                SettingsRowDivider()

                statusRow
                SettingsRowDivider()

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "key")
                            .foregroundStyle(.secondary)
                        Text("PhishTank app key")
                        Spacer()
                        TextField("留空 = 只用内置规则", text: $store.phishTankKey)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 220)
                            .font(.callout)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("名单来自 PhishTank（Cisco Talos 维护的社区钓鱼名单，免费，允许商业使用）。在 phishtank.org 免费注册并确认邮箱后，「API Information」页会显示你的 app key——填进来才有名单。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Link("phishtank.org", destination: SafeBrowsingStore.Source.phishTank.homepage)
                            .font(.caption)
                    }
                }
                .padding(.vertical, 2)
                SettingsRowDivider()

                whitelistRow
            }
        }
    }

    /// 状态 + 立即更新：未就绪 / 已过期都如实写出来（过期即停止拦截）。
    private var statusRow: some View {
        HStack(spacing: 8) {
            Image(systemName: statusSymbol)
                .foregroundStyle(store.state == .off ? .secondary : statusTint)
            Text(statusLine)
                .font(.callout)
            Spacer()
            if store.isUpdating {
                ProgressView()
                    .controlSize(.small)
            }
            Button("立即更新") {
                Task { await store.refresh() }
            }
            .disabled(!store.enabled || store.enabledSources.isEmpty || store.isUpdating)
        }
        .padding(.vertical, 8)
    }

    private var statusSymbol: String {
        switch store.state {
        case .off: "circle.slash"
        case .notReady: "hourglass"
        case .ready: "checkmark.circle"
        case .stale: "exclamationmark.triangle"
        }
    }

    private var statusTint: Color {
        switch store.state {
        case .off, .notReady: .secondary
        case .ready: .green
        case .stale: .orange
        }
    }

    private var statusLine: String {
        switch store.state {
        case .off:
            return "已关闭"
        case .notReady(let reason):
            return "未就绪：\(reason)（名单缺失时不拦任何站）"
        case .ready(let date):
            if store.enabledSources.isEmpty {
                return "已保护 · 内置高置信规则（未填 PhishTank key，只用本地规则）"
            }
            let count = store.enabledSources.reduce(0) { $0 + (store.snapshots[$1.rawValue]?.domains.count ?? 0) }
            return "已保护 · \(count) 个域名 · 名单更新于 \(date.formatted(date: .abbreviated, time: .shortened))"
        case .stale(let date):
            return "名单已过期（\(date.formatted(date: .abbreviated, time: .shortened))，超过 7 天未更新）——已停止拦截，点「立即更新」恢复"
        }
    }

    /// "继续访问"记下的站点（注册域，7 天后自动失效），可逐条删除。
    @ViewBuilder
    private var whitelistRow: some View {
        let active = store.whitelist.active(now: Date())
        if !active.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("已选择继续访问的站点（到期自动失效）")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                ForEach(active, id: \.domain) { entry in
                    HStack(spacing: 8) {
                        Text(entry.domain)
                            .font(.callout)
                        Spacer()
                        Text("至 \(entry.until.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("移除") { store.revokeWhitelist(entry.domain) }
                            .controlSize(.small)
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }
}

#Preview {
    SafeBrowsingSettingsSection()
        .frame(width: 560)
        .padding()
}
