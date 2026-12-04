import AppKit
import SwiftUI
import WebKit

/// 钓鱼警告页（v0.8.92 件 5）：命中名单时替换错误页——不是静默拦截，把原因、来源、
/// 名单更新时间写明，三个动作由用户决定（决策稿 §4）。
struct SafeBrowsingWarningView: View {
    @ObservedObject var store = SafeBrowsingStore.shared
    let warning: PhishingWarning
    let tab: Tab

    /// 命中的源（去空），报告按钮一个源一个。
    private var sources: [SafeBrowsingStore.Source] {
        warning.source.components(separatedBy: " + ").compactMap { SafeBrowsingStore.Source.named($0) }
    }

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 48))
                .foregroundStyle(.orange)

            Text("该站点疑似钓鱼")
                .font(.title2)

            Text("Desire 阻止了这次访问：这个站点出现在钓鱼名单中（来源：\(warning.source)，名单更新于 \(warning.listUpdated.formatted(date: .abbreviated, time: .shortened))）。在输入账号、密码或付款信息之前请三思——如果你确定这是误判，可以继续访问。")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(6)
                .frame(maxWidth: 520)
                .padding(.horizontal, 24)

            Text(warning.url.absoluteString)
                .font(.callout)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .frame(maxWidth: 480)

            HStack(spacing: 12) {
                Button("返回") { leave() }
                    .buttonStyle(.borderedProminent)

                Button("继续访问（7 天内不再提醒）") { proceed() }
                    .buttonStyle(.bordered)

                ForEach(sources, id: \.rawValue) { source in
                    Button(source.reportEmail == nil ? "在 \(source.name) 核实" : "报告误判") {
                        report(to: source)
                    }
                    .buttonStyle(.bordered)
                }
            }

            Text("名单由社区维护，可能有误判或滞后。可以在设置 → 隐私里关闭钓鱼防护。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// 返回上一页；没有上一页（新标签页直接输入网址）就回新标签页。
    private func leave() {
        tab.browser.lastError = nil
        if tab.browser.webView.canGoBack {
            tab.browser.webView.goBack()
        } else if let url = URL(string: "desire://newtab") {
            tab.browser.webView.load(URLRequest(url: url))
        }
    }

    private func proceed() {
        store.proceed(with: warning)
        tab.browser.lastError = nil
        tab.urlString = warning.url.absoluteString
        tab.browser.webView.load(URLRequest(url: warning.url))
    }

    /// 有反馈邮箱的源：预填"误报 + 域名"的邮件；没有的打开该源官网让用户自己核实。
    private func report(to source: SafeBrowsingStore.Source) {
        if let email = source.reportEmail,
           let subject = "False positive report: \(warning.domain)"
               .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "mailto:\(email)?subject=\(subject)") {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(source.homepage)
        }
    }
}
