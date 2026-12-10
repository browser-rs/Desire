import AppKit
import SwiftUI
import WebKit

/// 钓鱼警告页（v0.8.92 件 5）：命中名单时替换错误页——不是静默拦截，把原因、来源、
/// 名单更新时间写明，三个动作由用户决定（决策稿 §4）。
struct SafeBrowsingWarningView: View {
    @ObservedObject var store = SafeBrowsingStore.shared
    let warning: PhishingWarning
    /// 返回：主窗口清 lastError 并后退/回新标签；网页应用窗口清警告并回起始页。
    let onLeave: () -> Void
    /// 继续访问（`store.proceed` 由本视图调用，调用方只负责加载/清理界面）。
    let onProceed: () -> Void

    /// 命中的源（去空），报告按钮一个源一个。
    private var sources: [SafeBrowsingStore.Source] {
        warning.source.components(separatedBy: " + ").compactMap { SafeBrowsingStore.Source.named($0) }
    }

    private var isLocalRule: Bool {
        warning.source == SafeBrowsingLocalRules.sourceName
    }

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 48))
                .foregroundStyle(.orange)

            Text("该站点疑似钓鱼")
                .font(.title2)

            Text(isLocalRule
                 ? "Desire 阻止了这次访问：这个地址与常见品牌的登录页高度相似，但它的注册域名不属于该品牌（本地高置信规则）。在输入账号、密码或付款信息之前请三思——如果你确定这是误判，可以继续访问。"
                 : "Desire 阻止了这次访问：这个站点出现在钓鱼名单中（来源：\(warning.source)，名单更新于 \(warning.listUpdated.formatted(date: .abbreviated, time: .shortened))）。在输入账号、密码或付款信息之前请三思——如果你确定这是误判，可以继续访问。")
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
                    Button("在 \(source.name) 核实") {
                        // 只打开名单源的官网：它的误报申诉要先进入某条记录的详情页，而名单里
                        // 只有注册域、没有记录 id——不编造更深的链接。
                        NSWorkspace.shared.open(source.homepage)
                    }
                    .buttonStyle(.bordered)
                }
            }

            Text(isLocalRule
                 ? "本地规则随 Desire 更新，只拦非常明确的品牌仿冒，可能仍有误判。可以在设置 → 隐私里关闭钓鱼防护。"
                 : "名单由 PhishTank 社区维护，免费使用、允许商业项目接入，可能有误判或滞后。可以在设置 → 隐私里关闭钓鱼防护。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func leave() {
        onLeave()
    }

    private func proceed() {
        onProceed()
    }
}
