import Foundation
import WebKit

/// 运营发布准备（v0.8.2）：打开渠道 composer，把草稿标题/正文填进去，然后
/// **停在发布前**——最终发布按钮永远由用户按（红线：任何公开发布/回复都必须
/// 人工批准）。发布完成后再用 `PromotionStore.markPublished` 记 URL。
///
/// 选择器是各平台常见结构的尽力而为版本；平台改版时给出"没找到输入框"的
/// 明确结果，而不是假装填好了。
@MainActor
enum PromotionPublishHelper {
    struct Result {
        let ok: Bool
        let message: String
        let tabURL: String
        let filledTitle: Bool
        let filledBody: Bool
        let jobID: UUID?
        var accountID: UUID? = nil
        var tabID: UUID? = nil
        var identityVerified = false
        var adapterMode = "compatibility"
        var code: String? = nil
        var bodyEditor = "native"
    }

    static func prepare(post: PromotionPost, accountID: UUID? = nil,
                        composerURLOverride: String? = nil) async -> Result {
        func rejected(_ code: String, tab: Tab? = nil, jobID: UUID? = nil) -> Result {
            let message = "Error: " + code
            if let jobID { JobStore.shared.finish(jobID, state: .failed, error: message) }
            return Result(ok: false, message: message, tabURL: tab?.browser.webView.url?.absoluteString ?? "",
                          filledTitle: false, filledBody: false, jobID: jobID,
                          accountID: accountID, tabID: tab?.id, code: code)
        }
        guard let accountID,
              let account = PromotionStore.shared.accounts.first(where: { $0.id == accountID && $0.isActive }) else {
            return rejected("account-required")
        }
        guard PromotionSessionCore.samePlatform(account.platform, post.platform) else {
            return rejected("account-platform-mismatch")
        }
        guard let binding = PromotionAccountSessionStore.shared.session(for: accountID) else {
            return rejected("account-session-unbound")
        }
        let target = composerURLOverride ?? binding.composerURL
        guard PromotionSessionCore.sameOrigin(target, binding.composerURL) else {
            return rejected("composer-origin-mismatch")
        }
        guard let tab = PromotionAccountSessionStore.shared.open(accountID: accountID, url: target) else {
            return rejected("account-container-or-window-unavailable")
        }
        let jobID = JobStore.shared.start(title: "Prepare publish: \(post.title)", kind: .publish,
            detail: "\(post.platform) · account \(accountID.uuidString)", source: "operations",
            externalID: post.id.uuidString)
        let webView = tab.browser.webView
        guard await waitReady(webView) else { return rejected("composer-load-timeout", tab: tab, jobID: jobID) }
        // Recheck the binding after awaiting navigation; removing/rebinding the
        // account while a page loads must not authorize a stale preparation.
        guard PromotionAccountSessionStore.shared.session(for: accountID) == binding,
              PromotionStore.shared.accounts.contains(where: { $0.id == accountID && $0.isActive }),
              let currentURL = webView.url,
              PromotionSessionCore.sameOrigin(currentURL.absoluteString, binding.composerURL) else {
            return rejected("account-session-changed", tab: tab, jobID: jobID)
        }
        let adapter = DPPAdapterStore.shared.adapter(for: currentURL)
        let enabledAdapter = adapter.flatMap { DPPAdapterStore.shared.isEnabled($0) ? $0 : nil }
        let composer = enabledAdapter?.protocolBody.views["opsComposer"]
        let editor = composer == nil ? "native" : (enabledAdapter?.protocolBody.context["opsBodyEditor"] ?? "native")
        guard ["native", "codemirror5"].contains(editor) else { return rejected("composer-editor-unsupported", tab: tab, jobID: jobID) }
        let titleRequired = composer == nil ? nil : enabledAdapter?.protocolBody.context["opsTitleRequired"]
        if let titleRequired, !["true", "false"].contains(titleRequired) { return rejected("composer-title-contract-invalid", tab: tab, jobID: jobID) }
        let script = fillScript(title: post.title, body: post.body,
            voice: PromotionChannel.preset(platform: post.platform)?.voice ?? .technical,
            binding: binding, composer: composer, bodyEditor: editor, titleRequired: titleRequired)
        let value = try? await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
        let data = ((value as? String) ?? "{}").data(using: .utf8) ?? Data()
        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard parsed["ok"] as? Bool == true else {
            return rejected(parsed["code"] as? String ?? "composer-script-failed", tab: tab, jobID: jobID)
        }
        guard PromotionAccountSessionStore.shared.session(for: accountID) == binding,
              PromotionStore.shared.accounts.contains(where: { $0.id == accountID && $0.isActive }),
              PromotionSessionCore.sameOrigin(webView.url?.absoluteString ?? "", binding.composerURL) else {
            return rejected("account-session-changed", tab: tab, jobID: jobID)
        }
        let message = String(localized: "Account identity checked and draft read back. Review the composer and publish manually; no public action was performed.")
        JobStore.shared.finish(jobID, state: .needsReview, receipt: message, artifactURL: currentURL.absoluteString)
        return Result(ok: true, message: message, tabURL: currentURL.absoluteString,
            filledTitle: parsed["title"] as? Bool ?? false, filledBody: parsed["body"] as? Bool ?? false,
            jobID: jobID, accountID: accountID, tabID: tab.id, identityVerified: true,
            adapterMode: composer == nil ? "compatibility" : (editor == "codemirror5" ? "dpp-codemirror5" : "dpp-composer"),
            bodyEditor: editor)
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

    private static func fillScript(title: String, body: String,
                                   voice: PromotionChannel.Voice, binding: PromotionAccountSession,
                                   composer: DesireProtocol.ProtocolView?, bodyEditor: String, titleRequired: String?) -> String {
        var titleSelectors: [String]
        var bodySelectors: [String]
        switch voice {
        case .x, .microblog:
            titleSelectors = []
            bodySelectors = [
                "div[contenteditable=\"true\"][data-testid=\"tweetTextarea_0\"]",
                "div[contenteditable=\"true\"]",
                "textarea",
            ]
        case .xiaohongshu:
            titleSelectors = [
                "input[placeholder*=\"标题\"]",
                "input[placeholder*=\"title\" i]",
                "input[name=\"title\"]",
            ]
            bodySelectors = [
                "div[contenteditable=\"true\"]",
                "textarea",
            ]
        case .hackerNews:
            titleSelectors = ["input[name=\"title\"]"]
            bodySelectors = ["textarea[name=\"text\"]", "textarea"]
        case .technical:
            titleSelectors = [
                "input[name=\"title\"]",
                "input[placeholder*=\"标题\"]",
                "input[placeholder*=\"title\" i]",
            ]
            bodySelectors = [
                "textarea[name=\"content\"]",
                "textarea",
                "div[contenteditable=\"true\"]",
            ]
        case .longform:
            titleSelectors = [
                "input[placeholder*=\"标题\"]",
                "input[name=\"title\"]",
                "input[placeholder*=\"title\" i]",
            ]
            bodySelectors = [
                "div[contenteditable=\"true\"]",
                "textarea",
            ]
        }
        let expectsTitle = titleRequired.map { $0 == "true" } ?? !titleSelectors.isEmpty
        if let composer {
            func selector(_ name: String) -> [String] {
                guard let field = composer.fields[name] else { return [] }
                let split = DesireProtocol.ProtocolView.splitFieldExpression(field.expression)
                guard split.attr == nil, !split.selector.isEmpty else { return [] }
                return [split.selector]
            }
            titleSelectors = selector("title")
            bodySelectors = selector("body")
        }
        let origin = PromotionSessionCore.origin(binding.composerURL) ?? ""
        return """
        return await (async function() {
          function result(code) { return JSON.stringify({ok:false, code:code}); }
          function visible(el) {
            if (!el.getClientRects().length) return false;
            for (var node = el; node && node.nodeType === 1; node = node.parentElement) {
              var style = getComputedStyle(node);
              if (style.visibility === 'hidden' || style.visibility === 'collapse' ||
                  style.display === 'none' || Number(style.opacity) === 0) return false;
            }
            return true;
          }
          function identityOK() {
            if (location.origin !== \(JSString.literal(origin))) return false;
            var nodes;
            try { nodes = document.querySelectorAll(\(JSString.literal(binding.identitySelector))); }
            catch (_) { return false; }
            if (nodes.length !== 1 || !visible(nodes[0])) return false;
            var attr = \(JSString.literal(binding.identityAttribute ?? ""));
            var text = attr ? nodes[0].getAttribute(attr) : nodes[0].textContent;
            return (text || '').trim() === \(JSString.literal(binding.expectedIdentity));
          }
          if (!identityOK()) return result('account-identity-mismatch');
          var scope = document;
          var scopeSelector = \(JSString.literal(composer?.item ?? ""));
          if (scopeSelector) {
            try {
              var scopes = document.querySelectorAll(scopeSelector);
              if (scopes.length !== 1) return result('composer-scope-ambiguous');
              scope = scopes[0];
            } catch (_) { return result('composer-selector-invalid'); }
          }
          function pick(selectors) {
            for (var sel of selectors) {
              try {
                var list = Array.from(scope.querySelectorAll(sel)).filter(function(e) {
                  return visible(e) && !e.disabled && !e.readOnly &&
                    !e.closest('.CodeMirror, .cm-editor, .monaco-editor') &&
                    (e.isContentEditable || e.tagName === 'TEXTAREA' ||
                      (e.tagName === 'INPUT' && ['text','search','url',''].includes(e.type)));
                });
                if (list.length > 1) return null;
                if (list.length === 1) return list[0];
              } catch (_) { return null; }
            }
            return null;
          }
          function pickCodeMirror(selectors) {
            for (var sel of selectors) {
              try {
                var list = Array.from(scope.querySelectorAll(sel)).filter(visible);
                if (list.length > 1) return null;
                if (list.length === 1) return list[0];
              } catch (_) { return null; }
            }
            return null;
          }
          var titleSels = \(jsArray(titleSelectors)), bodySels = \(jsArray(bodySelectors));
          var codeMirror = \(bodyEditor == "codemirror5" ? "true" : "false");
          var titleEl = pick(titleSels), bodyEl = codeMirror ? pickCodeMirror(bodySels) : pick(bodySels);
          var titleNeeded = \(expectsTitle ? "true" : "false");
          if ((titleNeeded && !titleEl) || !bodyEl || titleEl === bodyEl) return result('composer-fields-missing-or-ambiguous');
          var cm = codeMirror ? bodyEl.CodeMirror : null;
          if (codeMirror && (!cm || typeof cm.setValue !== 'function' || typeof cm.getValue !== 'function' || typeof cm.getOption !== 'function'))
            return result('composer-editor-unsupported');
          if (cm && cm.getOption('readOnly')) return result('composer-editor-read-only');
          function setValue(el, text) {
            if (!el) return;
            if (el.isContentEditable) el.innerText = text;
            else {
              var proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
              Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, text);
            }
            el.dispatchEvent(new Event('input', {bubbles:true}));
            el.dispatchEvent(new Event('change', {bubbles:true}));
          }
          var title = \(JSString.literal(title)), body = \(JSString.literal(body));
          if (titleNeeded) setValue(titleEl, title);
          if (!identityOK()) return result('account-identity-changed');
          if (cm) cm.setValue(body); else setValue(bodyEl, body);
          function read(el) { return el.isContentEditable ? el.innerText : el.value; }
          // Background-safe settling catches controlled editors that rewrite
          // input asynchronously; no rAF/foreground dependency.
          await new Promise(function(resolve) { setTimeout(resolve, 150); });
          if (!identityOK()) return result('account-identity-changed');
          if ((titleNeeded && (!titleEl.isConnected || pick(titleSels) !== titleEl)) || !bodyEl.isConnected ||
              (codeMirror ? pickCodeMirror(bodySels) : pick(bodySels)) !== bodyEl) return result('composer-target-changed');
          if (cm && (bodyEl.CodeMirror !== cm || cm.getOption('readOnly'))) return result('composer-target-changed');
          if ((titleNeeded && read(titleEl) !== title) || (cm ? cm.getValue() : read(bodyEl)) !== body) return result('composer-readback-mismatch');
          return JSON.stringify({ok:true, title:titleNeeded, body:true});
        })();
        """
    }

    private static func jsArray(_ values: [String]) -> String {
        "[" + values.map(JSString.literal).joined(separator: ", ") + "]"
    }
}
