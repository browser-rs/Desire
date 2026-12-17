import Foundation
import WebKit

/// DPP Studio 动作计划与受限本地试跑服务（v0.9.35 F-05）。
/// 试跑只执行 effects=local 且全部步骤为静态 fill 的声明动作：不点击、不提交、
/// 不导航、不写 localStorage、不写公共副作用账本，也不绕过 pageAction 审批。
@MainActor
enum DPPStudioTrialService {
    static func actionInput(proto: DesireProtocol, name: String) -> DPPStudioActionPlanCore.ActionInput? {
        guard let action = proto.actions.first(where: { $0.name == name }) else { return nil }
        return DPPStudioActionPlanCore.ActionInput(
            name: action.name, effects: action.effects, danger: action.danger == true,
            run: action.run)
    }

    static func parseTargetStates(_ raw: Any?) -> [String: DPPStudioActionPlanCore.TargetStatus]? {
        if let dict = raw as? [String: Any] {
            var out: [String: DPPStudioActionPlanCore.TargetStatus] = [:]
            for (selector, value) in dict {
                let state = (value as? String) ?? ""
                out[selector] = DPPStudioActionPlanCore.TargetStatus(displayState: state)
            }
            return out
        }
        if let rows = raw as? [[String: Any]] {
            var out: [String: DPPStudioActionPlanCore.TargetStatus] = [:]
            for row in rows {
                guard let selector = row["selector"] as? String else { continue }
                let state = (row["displayState"] as? String)
                    ?? (row["state"] as? String) ?? (row["status"] as? String) ?? ""
                out[selector] = DPPStudioActionPlanCore.TargetStatus(displayState: state)
            }
            return out
        }
        return nil
    }

    static func plan(proto: DesireProtocol, actionName: String, host: String,
                     pageURL: String, adapterHosts: [String], pageState: String = "ready",
                     targetStates: [String: DPPStudioActionPlanCore.TargetStatus]? = nil)
        -> DPPStudioActionPlanCore.Plan {
        DPPStudioActionPlanCore.plan(
            action: actionInput(proto: proto, name: actionName),
            host: host, pageURL: pageURL, adapterHosts: adapterHosts,
            pageState: pageState, targetStates: targetStates)
    }

    /// 桥只读计划：`body` 含 protocol/protocolText、hosts/pathPrefixes/name、action、
    /// host/pageURL/pageState/targets；零页面访问、零写入。
    static func bridgePlan(_ body: [String: Any]) -> [String: Any] {
        let decoded = AutomationServer.dppStudioDecodeProtocol(body)
        guard let proto = decoded.proto else {
            return ["ok": false, "code": "protocol-unreadable",
                    "error": decoded.error ?? String(localized: "Protocol JSON is invalid.")]
        }
        let actionName = AutomationServer.string(body, "action") ?? ""
        guard !actionName.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: missing action"]
        }
        let hosts = ((body["hosts"] as? [String]) ?? (body["adapterHosts"] as? [String]) ?? [])
        let host = AutomationServer.string(body, "host") ?? ""
        let pageURL = AutomationServer.string(body, "pageURL") ?? AutomationServer.string(body, "url") ?? ""
        let pageState = AutomationServer.string(body, "pageState") ?? "ready"
        let targets = parseTargetStates(body["targets"] ?? body["targetStates"])
        let plan = plan(proto: proto, actionName: actionName, host: host,
                        pageURL: pageURL, adapterHosts: hosts, pageState: pageState,
                        targetStates: targets)
        var out = plan.bridgeJSON
        out["ok"] = true
        return out
    }

    static func activePage() -> (tab: Tab, webView: WKWebView, host: String, url: String, state: String)? {
        guard let tab = TabSessionCoordinator.shared.activeTabManager?.selectedTab,
              tab.browser.hasLiveWebView else { return nil }
        let webView = tab.browser.webView
        let url = webView.url
        let host = url?.host?.lowercased() ?? ""
        let state: String
        if url == nil || url?.scheme == nil || url?.scheme == "about" {
            state = "unsupported"
        } else if webView.isLoading {
            state = "loading"
        } else {
            state = "ready"
        }
        return (tab, webView, host, url?.absoluteString ?? "", state)
    }

    private static func targetStates(webView: WKWebView, selectors: [String]) async -> [String: DPPStudioActionPlanCore.TargetStatus]? {
        guard !selectors.isEmpty else { return [:] }
        let script = """
        const sels = Array.isArray(items) ? items : [];
        const out = {};
        for (let i = 0; i < sels.length; i++) {
          const sel = sels[i];
          let nodes;
          try { nodes = document.querySelectorAll(sel); } catch (e) { out[sel] = 'invalid'; continue; }
          const count = nodes.length;
          if (count === 0) { out[sel] = 'missing'; continue; }
          let visible = 0;
          for (let j = 0; j < count; j++) {
            const node = nodes[j];
            const r = node.getBoundingClientRect();
            const cs = getComputedStyle(node);
            const editable = node.tagName === 'TEXTAREA' || node.tagName === 'INPUT' || node.isContentEditable === true;
            if (editable && r.width > 0 && r.height > 0 && cs.display !== 'none'
                && cs.visibility !== 'hidden' && cs.visibility !== 'collapse'
                && parseFloat(cs.opacity || '1') > 0) { visible++; }
          }
          if (visible === 0) { out[sel] = 'hidden'; }
          else if (visible > 1 || count > 1) { out[sel] = 'ambiguous'; }
          else { out[sel] = 'visible'; }
        }
        return JSON.stringify(out);
        """
        guard let raw = try? await webView.callAsyncJavaScript(
            script, arguments: ["items": selectors], in: nil, contentWorld: .page) as? String,
              let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        var out: [String: DPPStudioActionPlanCore.TargetStatus] = [:]
        for (selector, value) in object {
            out[selector] = DPPStudioActionPlanCore.TargetStatus(displayState: value as? String ?? "")
        }
        return out
    }

    private static func fill(webView: WKWebView, pairs: [(selector: String, value: String)]) async -> (ok: Bool, code: String?, filled: [String]) {
        let items: [[String: String]] = pairs.map { ["selector": $0.selector, "value": $0.value] }
        let script = """
        const steps = Array.isArray(items) ? items : [];
        const resolved = [];
        for (let i = 0; i < steps.length; i++) {
          const step = steps[i];
          let nodes;
          try { nodes = document.querySelectorAll(step.selector); } catch (e) {
            return JSON.stringify({ ok: false, code: 'target-missing', filled: [] });
          }
          if (nodes.length === 0) return JSON.stringify({ ok: false, code: 'target-missing', filled: [] });
          let visible = [];
          for (let j = 0; j < nodes.length; j++) {
            const node = nodes[j];
            const r = node.getBoundingClientRect();
            const cs = getComputedStyle(node);
            const editable = node.tagName === 'TEXTAREA' || node.tagName === 'INPUT' || node.isContentEditable === true;
            if (editable && r.width > 0 && r.height > 0 && cs.display !== 'none'
                && cs.visibility !== 'hidden' && cs.visibility !== 'collapse'
                && parseFloat(cs.opacity || '1') > 0) { visible.push(node); }
          }
          if (visible.length === 0) return JSON.stringify({ ok: false, code: 'target-hidden', filled: [] });
          if (visible.length > 1 || nodes.length > 1) return JSON.stringify({ ok: false, code: 'target-ambiguous', filled: [] });
          resolved.push({ step: step, el: visible[0] });
        }
        const filled = [];
        for (let i = 0; i < resolved.length; i++) {
          const { step, el } = resolved[i];
          try {
            if (el.isContentEditable) {
              el.textContent = step.value;
              el.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: step.value }));
            } else {
              const proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
              const setter = Object.getOwnPropertyDescriptor(proto, 'value').set;
              setter.call(el, step.value);
              el.dispatchEvent(new Event('input', { bubbles: true }));
              el.dispatchEvent(new Event('change', { bubbles: true }));
            }
            filled.push(step.selector);
          } catch (e) {
            return JSON.stringify({ ok: false, code: 'export-failed', filled: filled });
          }
        }
        return JSON.stringify({ ok: true, code: null, filled: filled });
        """
        guard let raw = try? await webView.callAsyncJavaScript(
            script, arguments: ["items": items], in: nil, contentWorld: .page) as? String,
              let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (false, "page-unsupported", [])
        }
        return ((object["ok"] as? Bool) ?? false,
                object["code"] as? String,
                (object["filled"] as? [String]) ?? [])
    }

    /// 桥/UI 试跑入口：只允许本地 fill-only；返回 receipt（不含参数值/DOM 文本）。
    static func trial(proto: DesireProtocol, actionName: String,
                      adapterHosts: [String]) async -> [String: Any] {
        let startedAt = Date()
        guard let page = activePage() else {
            return ["ok": false, "code": "page-unsupported",
                    "error": "Error: no active browser page"]
        }
        let action = actionInput(proto: proto, name: actionName)
        let initialPlan = plan(proto: proto, actionName: actionName,
                               host: page.host, pageURL: page.url,
                               adapterHosts: adapterHosts, pageState: page.state,
                               targetStates: nil)
        func blockedReceipt(_ code: String) -> [String: Any] {
            let receipt = DPPStudioActionPlanCore.Receipt(
                planHash: initialPlan.planHash, actionName: actionName, host: page.host,
                pageURL: page.url, startedAt: startedAt, finishedAt: Date(),
                filledSelectors: [], blockedCode: code, ok: false)
            var out = receipt.bridgeJSON
            out["code"] = code
            out["error"] = "Error: \(code)"
            out["blockers"] = initialPlan.blockers
            return out
        }
        guard let action else { return blockedReceipt("action-not-found") }
        let effects = DPPStudioActionPlanCore.classify(effects: action.effects, danger: action.danger)
        if effects == .outbound || effects == .persist || effects == .danger || effects == .unknown {
            return blockedReceipt(effects == .unknown ? "effect-unknown" : "effect-requires-approval")
        }
        if page.state == "unsupported" { return blockedReceipt("page-unsupported") }
        if page.state == "loading" { return blockedReceipt("page-loading") }
        if !DPPStudioActionPlanCore.hostMatches(page.host, adapterHosts: adapterHosts) {
            return blockedReceipt("host-mismatch")
        }
        if !initialPlan.blockers.filter({ $0 != "target-missing" }).isEmpty {
            let code = initialPlan.blockers.first { $0 != "target-missing" } ?? "step-not-allowed-in-studio"
            return blockedReceipt(code)
        }
        guard let pairs = DPPStudioActionPlanCore.fillPairs(action: action), !pairs.isEmpty else {
            return blockedReceipt("action-run-invalid")
        }
        let selectors = pairs.map(\.selector)
        guard let states = await targetStates(webView: page.webView, selectors: selectors) else {
            return blockedReceipt("page-unsupported")
        }
        let finalPlan = plan(proto: proto, actionName: actionName, host: page.host,
                             pageURL: page.url, adapterHosts: adapterHosts,
                             pageState: page.state, targetStates: states)
        if !finalPlan.canTrialInStudio {
            let code = finalPlan.blockers.first ?? "page-unsupported"
            return blockedReceipt(code)
        }
        let outcome = await fill(webView: page.webView, pairs: pairs)
        let afterHost = page.webView.url?.host?.lowercased() ?? ""
        let afterURL = page.webView.url?.absoluteString ?? ""
        if afterHost != page.host || afterURL != page.url {
            let receipt = DPPStudioActionPlanCore.Receipt(
                planHash: finalPlan.planHash, actionName: actionName, host: page.host,
                pageURL: page.url, startedAt: startedAt, finishedAt: Date(),
                filledSelectors: [], blockedCode: "host-mismatch", ok: false)
            var out = receipt.bridgeJSON
            out["code"] = "host-mismatch"
            out["error"] = "Error: host-mismatch"
            return out
        }
        let receipt = DPPStudioActionPlanCore.Receipt(
            planHash: finalPlan.planHash, actionName: actionName, host: page.host,
            pageURL: page.url, startedAt: startedAt, finishedAt: Date(),
            filledSelectors: outcome.filled,
            blockedCode: outcome.ok ? nil : (outcome.code ?? "export-failed"),
            ok: outcome.ok)
        var out = receipt.bridgeJSON
        if !outcome.ok {
            let code = outcome.code ?? "export-failed"
            out["code"] = code
            out["error"] = "Error: \(code)"
        }
        return out
    }

    static func bridgeTrial(_ body: [String: Any]) async -> [String: Any] {
        let decoded = AutomationServer.dppStudioDecodeProtocol(body)
        guard let proto = decoded.proto else {
            return ["ok": false, "code": "protocol-unreadable",
                    "error": decoded.error ?? String(localized: "Protocol JSON is invalid.")]
        }
        let actionName = AutomationServer.string(body, "action") ?? ""
        guard !actionName.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "Error: missing action"]
        }
        let hosts = ((body["hosts"] as? [String]) ?? (body["adapterHosts"] as? [String]) ?? [])
        return await trial(proto: proto, actionName: actionName, adapterHosts: hosts)
    }
}
