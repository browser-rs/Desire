import Foundation
import WebKit

/// DPP 动作撤销执行（v0.9.11 ⑧-1）：只跑适配包声明的 `undo` 本地步骤。
/// 校验在 `DPPActionUndoCore`；这里不碰导航/上传/MCP，也不自动重试。
extension BrowserToolProvider {
    func performPageUndo(_ args: [String: Any]) async -> String {
        guard let tab = surface?.tabManager?.selectedTab else { return Self.fail("No active tab") }
        guard !tab.isSuspended else {
            return Self.fail("The tab holding this DPP page is suspended — switchTab to it first")
        }
        guard let proto = tab.browser.effectiveProtocol,
              let record = tab.browser.lastDPPAction else {
            return Self.fail("No DPP action to undo on this page")
        }
        let wanted = (args["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard wanted == nil || wanted == record.actionName else {
            return Self.fail("The last action was '\(record.actionName)', not '\(wanted ?? "")'")
        }
        guard let action = proto.actions.first(where: { $0.name == record.actionName }) else {
            return Self.fail("Action '\(record.actionName)' is no longer declared on this page")
        }
        let webView = tab.browser.webView
        let currentHost = webView.url?.host ?? ""
        let currentURL = webView.url?.absoluteString ?? ""
        guard DPPActionUndoCore.canUndo(record, action: action,
                                        currentHost: currentHost, currentURL: currentURL) else {
            return Self.fail("This action cannot be undone: no declared undo, the page changed, or it is outbound/dangerous")
        }
        guard let steps = DPPActionUndoCore.steps(from: action) else {
            return Self.fail("Action '\(record.actionName)' has no valid undo steps")
        }
        let actionArgs = (try? JSONSerialization.jsonObject(
            with: Data(record.argsJSON.utf8)) as? [String: Any]) ?? [:]
        func fill(_ text: String) -> String {
            var out = text
            for (key, value) in actionArgs {
                out = out.replacingOccurrences(of: "{\(key)}", with: String(describing: value))
            }
            return out
        }
        func run(_ js: String) async throws {
            _ = try await webView.callAsyncJavaScript(
                js, arguments: [:], in: nil, contentWorld: WebView.agentToolWorld)
        }
        var executed: [String] = []
        for (index, step) in steps.enumerated() {
            for (rawOp, operand) in step {
                let op = rawOp.lowercased()
                var selector = ""
                var value = ""
                if let dict = operand as? [String: Any] {
                    selector = fill(dict.keys.first ?? "")
                    value = fill(String(describing: dict.values.first ?? ""))
                } else if let text = operand as? String {
                    value = fill(text)
                }
                do {
                    switch op {
                    case "fill":
                        let sel = JSString.literal(selector)
                        let val = JSString.literal(value)
                        try await run("""
                        var el = __desireQueryAll(\(sel))[0];
                        if (!el) throw new Error('element not found: ' + \(JSString.literal(selector)));
                        if (el.isContentEditable) {
                          el.focus();
                          document.execCommand('selectAll', false, null);
                          document.execCommand('insertText', false, \(val));
                        } else {
                          el.value = \(val);
                          el.dispatchEvent(new Event('input', {bubbles: true}));
                          el.dispatchEvent(new Event('change', {bubbles: true}));
                        } 'ok'
                        """)
                        executed.append("filled \(selector)")
                    case "select":
                        let sel = JSString.literal(selector)
                        let val = JSString.literal(value)
                        try await run("""
                        var el = __desireQueryAll(\(sel))[0];
                        if (!el) throw new Error('element not found: ' + \(JSString.literal(selector)));
                        el.value = \(val);
                        el.dispatchEvent(new Event('change', {bubbles: true})); 'ok'
                        """)
                        executed.append("selected \(value)")
                    case "click":
                        let target = value.isEmpty ? selector : value
                        let sel = JSString.literal(target)
                        try await run("""
                        var el = __desireQueryAll(\(sel))[0];
                        if (!el) throw new Error('element not found: ' + \(JSString.literal(target)));
                        el.click(); 'ok'
                        """)
                        executed.append("clicked \(target)")
                    case "waitfor":
                        let target = selector == "selector" ? value
                            : (selector.isEmpty ? value : selector)
                        let sel = JSString.literal(target)
                        var found = false
                        for _ in 0..<10 {
                            found = ((try? await runAndReturnBool(webView,
                                "return __desireQueryAll(\(sel)).length > 0")) == true)
                            if found { break }
                            try? await Task.sleep(nanoseconds: 300_000_000)
                        }
                        if !found { throw NSError(domain: "dpp", code: 1,
                                                  userInfo: [NSLocalizedDescriptionKey: "undo waitFor timed out"]) }
                        executed.append("waited for element")
                    case "waitfortext":
                        let text = JSString.literal(value)
                        var found = false
                        for _ in 0..<10 {
                            found = ((try? await runAndReturnBool(webView,
                                "return document.body.innerText.includes(\(text))")) == true)
                            if found { break }
                            try? await Task.sleep(nanoseconds: 300_000_000)
                        }
                        if !found { throw NSError(domain: "dpp", code: 1,
                                                  userInfo: [NSLocalizedDescriptionKey: "undo waitForText timed out"]) }
                        executed.append("waited for text")
                    case "hover":
                        let target = value.isEmpty ? selector : value
                        let sel = JSString.literal(target)
                        try await run("""
                        var el = __desireQueryAll(\(sel))[0];
                        if (!el) throw new Error('element not found');
                        ['mouseover','mouseenter','mousemove'].forEach(function(t){
                          el.dispatchEvent(new MouseEvent(t, {bubbles: true}));
                        }); 'ok'
                        """)
                        executed.append("hovered \(target)")
                    default:
                        throw NSError(domain: "dpp", code: 2,
                                      userInfo: [NSLocalizedDescriptionKey: "unsupported undo step '\(op)'"])
                    }
                } catch {
                    return Self.fail("Undo of '\(record.actionName)' failed at step \(index + 1) (\(op)): \(error.localizedDescription)")
                }
                break
            }
        }
        tab.browser.lastDPPAction = nil
        return "Undid '\(record.actionName)': \(executed.isEmpty ? "no-op" : executed.joined(separator: " → "))"
    }

    private func runAndReturnBool(_ webView: WKWebView, _ js: String) async throws -> Bool {
        (try await webView.callAsyncJavaScript(
            js, arguments: [:], in: nil, contentWorld: WebView.agentToolWorld) as? Bool) == true
    }
}
