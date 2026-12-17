import Foundation
import WebKit

/// 账号健康检查执行体（v0.8.3）：在**后台标签**打开渠道 composer，等页面
/// 加载后只读检查适配包声明的登录信号/账号视图/composer 是否存在，然后关掉
/// 标签。不读 Keychain、不发布、不提交任何表单。
@MainActor
enum PromotionAccountHealthChecker {
    static func check(channel: PromotionChannel, accountID: UUID,
                      adapter: DPPAdapter?) async -> PromotionAccountHealth.Assessment {
        let enabled = adapter.map { DPPAdapterStore.shared.isEnabled($0) } ?? false
        let declared = PromotionAccountHealth.declaredState(adapter: adapter, enabled: enabled)
        guard declared.state == .unknown, let adapter else { return declared }
        guard let raw = channel.composerURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty, let url = URL(string: raw) else {
            return PromotionAccountHealth.Assessment(
                state: .unknown, detail: "No composer URL configured for this channel.",
                checkedAt: Date())
        }
        let opened = AccountExecutionContextService.openScopedTab(
            accountID: accountID, url: url.absoluteString, reason: "account-health")
        switch opened {
        case .failure(let failure):
            return PromotionAccountHealth.Assessment(
                state: .contextInvalid, detail: failure.message, checkedAt: Date(),
                context: nil, code: failure.code)
        case .success(let scoped):
            defer { scoped.close() }
            let webView = scoped.tab.browser.webView
            guard await waitReady(webView) else {
                return PromotionAccountHealth.Assessment(
                    state: .unknown, detail: "The check page did not finish loading.",
                    checkedAt: Date(), context: scoped.context, code: "check-page-unavailable")
            }
            if let failure = AccountExecutionContextService.validateTab(scoped.context, tab: scoped.tab) {
                return PromotionAccountHealth.Assessment(
                    state: .contextInvalid, detail: failure.message, checkedAt: Date(),
                    context: scoped.context, code: failure.code)
            }
            let proto = adapter.protocolBody
            let login = proto.signals["opsLoginRequired"]
            let account = proto.views["opsAccount"]?.item
            let composer = proto.views["opsComposer"]?.item
            guard login != nil || account != nil || composer != nil else {
                return PromotionAccountHealth.Assessment(
                    state: .noSignal,
                    detail: "The adapter declares no login signal or account/composer view.",
                    checkedAt: Date(), context: scoped.context)
            }
            let value = try? await webView.evaluateJavaScript(
                statusScript(login: login, account: account, composer: composer))
            if let failure = AccountExecutionContextService.validateTab(scoped.context, tab: scoped.tab) {
                return PromotionAccountHealth.Assessment(
                    state: .contextInvalid, detail: failure.message, checkedAt: Date(),
                    context: scoped.context, code: failure.code)
            }
            let rawValue = (value as? String) ?? "{}"
            let data = rawValue.data(using: .utf8) ?? Data()
            let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let assessment = PromotionAccountHealth.evaluate(
                loginMatched: parsed?["login"] as? Bool ?? false,
                accountItems: parsed?["account"] as? Int ?? 0,
                composerFound: parsed?["composer"] as? Bool ?? false)
            return PromotionAccountHealth.Assessment(
                state: assessment.state, detail: assessment.detail, checkedAt: Date(),
                context: scoped.context)
        }
    }

    private static func waitReady(_ webView: WKWebView,
                                  timeout: TimeInterval = 20) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        try? await Task.sleep(for: .milliseconds(300))
        while Date() < end {
            let ready = (try? await webView.evaluateJavaScript("document.readyState")) as? String
            if !webView.isLoading, ready == "complete" { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    private static func statusScript(login: String?, account: String?, composer: String?) -> String {
        func literal(_ value: String?) -> String {
            value.map(JSString.literal) ?? "null"
        }
        return """
        (function(){
          var login = \(literal(login));
          var account = \(literal(account));
          var composer = \(literal(composer));
          function visible(sel) {
            var el = document.querySelector(sel);
            if (!el) return false;
            var r = el.getBoundingClientRect();
            var cs = getComputedStyle(el);
            return r.width > 0 && r.height > 0 && cs.display !== 'none' && cs.visibility !== 'hidden';
          }
          return JSON.stringify({
            login: login ? visible(login) : false,
            account: account ? document.querySelectorAll(account).length : 0,
            composer: composer ? !!document.querySelector(composer) : false
          });
        })()
        """
    }
}
