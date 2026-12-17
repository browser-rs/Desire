import Foundation
import WebKit

/// 回复台执行体（v0.8.3 / v0.9.35 A-07+P-03）：打开互动 URL → 优先用 DPP
/// `opsReply` 声明的选择器填入回复 → **停在发送前**。绝不点提交；用户自己
/// 检查并发送后，在面板点 Mark replied。
///
/// A-07：必须在显式账号上下文容器里打开目标页，await 后复核绑定/账号/同源。
/// 安全：只读取适配包声明的 fill 选择器，不执行适配包的其他动作；没有适配
/// 时退回复用安全选择器；DPP 选择器与 fallback 都要求唯一可见可编辑目标。
@MainActor
enum PromotionReplyHelper {
    struct Result {
        let ok: Bool
        let message: String
        let tabURL: String
        let filled: Bool
        let selector: String?
        let source: String // "dpp" | "fallback" | "none"
        var code: String? = nil
        var contextMode: String? = nil
        var contextReceipt: AccountExecutionContextCore.Context? = nil
    }

    static func prepare(interaction: PromotionInteraction, accountID: UUID,
                        text: String) async -> Result {
        let reply = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else {
            return Result(ok: false, message: String(localized: "Reply text is empty."),
                          tabURL: "", filled: false, selector: nil, source: "none",
                          code: "reply-empty")
        }
        let rawURL = (interaction.url ?? interaction.postURL ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawURL.isEmpty else {
            return Result(ok: false, message: String(localized: "No reply URL recorded for this interaction."),
                          tabURL: rawURL, filled: false, selector: nil, source: "none",
                          code: "missing-target-url")
        }
        guard let url = URL(string: rawURL), url.scheme == "http" || url.scheme == "https" else {
            return Result(ok: false, message: String(localized: "No reply URL recorded for this interaction."),
                          tabURL: rawURL, filled: false, selector: nil, source: "none",
                          code: "invalid-target-url")
        }
        if let boundAccount = interaction.accountID, boundAccount != accountID {
            return Result(ok: false,
                          message: String(localized: "This interaction belongs to a different operations account."),
                          tabURL: rawURL, filled: false, selector: nil, source: "none",
                          code: "account-mismatch")
        }
        let opened = AccountExecutionContextService.openScopedTab(
            accountID: accountID, url: url.absoluteString, reason: "reply-fill", makeActive: true)
        let scoped: AccountExecutionContextService.ScopedTab
        switch opened {
        case .failure(let failure):
            return Result(ok: false, message: failure.message, tabURL: rawURL,
                          filled: false, selector: nil, source: "none",
                          code: failure.code, contextMode: nil, contextReceipt: nil)
        case .success(let value):
            scoped = value
        }
        let tab = scoped.tab
        let webView = tab.browser.webView
        guard await waitReady(webView) else {
            return Result(ok: false, message: String(localized: "Reply page did not finish loading — paste the reply manually."),
                          tabURL: rawURL, filled: false, selector: nil, source: "none",
                          code: "page-unavailable", contextMode: scoped.context.mode.rawValue,
                          contextReceipt: scoped.context)
        }
        if let failure = AccountExecutionContextService.validateTab(scoped.context, tab: tab) {
            scoped.close()
            return Result(ok: false, message: failure.message, tabURL: rawURL,
                          filled: false, selector: nil, source: "none",
                          code: failure.code, contextMode: scoped.context.mode.rawValue,
                          contextReceipt: scoped.context)
        }
        // 等 DPP 解析（didFinish 后异步）——最多 3s；没有协议就退回通用选择器。
        for _ in 0..<12 where !tab.browser.pageProtocolChecked {
            try? await Task.sleep(for: .milliseconds(250))
        }
        if let failure = AccountExecutionContextService.validateTab(scoped.context, tab: tab) {
            scoped.close()
            return Result(ok: false, message: failure.message, tabURL: rawURL,
                          filled: false, selector: nil, source: "none",
                          code: failure.code, contextMode: scoped.context.mode.rawValue,
                          contextReceipt: scoped.context)
        }
        let dppSelector = PromotionReplyDesk.dppReplySelector(from: tab.browser.effectiveProtocol)
        var selectors: [String] = []
        if let dppSelector { selectors.append(dppSelector) }
        selectors.append(contentsOf: fallbackSelectors)

        let value = try? await webView.evaluateJavaScript(fillScript(text: reply, selectors: selectors))
        if let failure = AccountExecutionContextService.validateTab(scoped.context, tab: tab) {
            scoped.close()
            return Result(ok: false, message: failure.message, tabURL: rawURL,
                          filled: false, selector: nil, source: "none",
                          code: failure.code, contextMode: scoped.context.mode.rawValue,
                          contextReceipt: scoped.context)
        }
        let raw = (value as? String) ?? ""
        let data = raw.data(using: .utf8) ?? Data()
        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let filled = parsed?["ok"] as? Bool ?? false
        let usedSelector = parsed?["selector"] as? String
        let failureCode = parsed?["code"] as? String
        let source = filled ? ((dppSelector != nil && usedSelector == dppSelector) ? "dpp" : "fallback") : "none"
        if filled {
            let detail = source == "dpp"
                ? String(localized: "Filled the reply using the site's DPP opsReply selector.")
                : String(localized: "Filled the reply using a generic reply box.")
            return Result(ok: true,
                          message: "\(detail) \(String(localized: "Review it and press Send yourself; then Mark replied."))",
                          tabURL: rawURL, filled: true, selector: usedSelector, source: source,
                          code: source == "dpp" ? "dpp-fill" : "fallback-fill",
                          contextMode: scoped.context.mode.rawValue, contextReceipt: scoped.context)
        }
        let code = failureCode ?? "target-missing"
        let message: String
        switch code {
        case "target-ambiguous":
            message = String(localized: "More than one visible reply box matched — refusing to guess. Click the reply box yourself.")
        default:
            message = String(localized: "Opened the page but could not find a reply box — the site likely changed. Paste the reply manually.")
        }
        return Result(ok: false, message: message, tabURL: rawURL,
                      filled: false, selector: parsed?["selector"] as? String, source: "none",
                      code: code, contextMode: scoped.context.mode.rawValue,
                      contextReceipt: scoped.context)
    }

    private static let fallbackSelectors = [
        "textarea[placeholder*='回复']",
        "textarea[placeholder*='reply' i]",
        "div[contenteditable='true'][data-testid*='reply' i]",
        ".comment-input [contenteditable]",
        ".reply-input",
        "textarea",
        "div[contenteditable='true']",
    ]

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

    private static func fillScript(text: String, selectors: [String]) -> String {
        let textJSON = JSString.literal(text)
        let selectorsJSON: String = {
            guard let data = try? JSONSerialization.data(withJSONObject: selectors),
                  let json = String(data: data, encoding: .utf8) else { return "[]" }
            return json
        }()
        return """
        (function(){
          var text = \(textJSON);
          var sels = \(selectorsJSON);
          function editable(el) {
            return el && (el.tagName === 'TEXTAREA' || el.tagName === 'INPUT' || el.isContentEditable === true);
          }
          function setValue(el) {
            try { el.scrollIntoView({ block: 'center' }); } catch (e) {}
            try { el.focus(); } catch (e) {}
            if (el.isContentEditable) {
              el.textContent = text;
              try {
                el.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: text }));
              } catch (e) {
                el.dispatchEvent(new Event('input', { bubbles: true }));
              }
            } else {
              var proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
              var setter = Object.getOwnPropertyDescriptor(proto, 'value').set;
              setter.call(el, text);
              el.dispatchEvent(new Event('input', { bubbles: true }));
              el.dispatchEvent(new Event('change', { bubbles: true }));
            }
          }
          var ambiguous = null;
          for (var i = 0; i < sels.length; i++) {
            var nodes;
            try { nodes = document.querySelectorAll(sels[i]); } catch (e) { continue; }
            var visible = [];
            for (var j = 0; j < nodes.length; j++) {
              var node = nodes[j];
              if (!editable(node)) continue;
              var r = node.getBoundingClientRect();
              if (r.width < 1 || r.height < 1) continue;
              var cs = getComputedStyle(node);
              if (cs.display === 'none' || cs.visibility === 'hidden' || cs.visibility === 'collapse' || Number(cs.opacity) === 0) continue;
              visible.push(node);
            }
            if (visible.length === 0) continue;
            if (visible.length > 1) {
              ambiguous = { ok: false, code: 'target-ambiguous', selector: sels[i], count: visible.length };
              break;
            }
            try {
              setValue(visible[0]);
              return JSON.stringify({ ok: true, selector: sels[i], count: 1 });
            } catch (e) {}
          }
          if (ambiguous) return JSON.stringify(ambiguous);
          return JSON.stringify({ ok: false, code: 'target-missing' });
        })()
        """
    }
}
