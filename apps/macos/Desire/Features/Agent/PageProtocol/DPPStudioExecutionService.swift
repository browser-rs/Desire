import Foundation
import WebKit

/// DPP Studio 受控本地执行服务（v0.9.36 F-07）。
///
/// 正常 UI 流程：prepare（只读计划/目标校验）→ 用户确认（approve 生成一次性票据）
/// → execute（复核票据/页面/目标后执行白名单 local 步骤）。outbound/persist/danger/
/// unknown 与非白名单步骤一律阻断；票据只在当前进程内存，120 秒过期、单次消费。
@MainActor
enum DPPStudioExecutionService {
    struct Pending {
        var ticket: DPPStudioExecutionCore.Ticket
        let action: DesireProtocol.ProtocolAction
        let adapterHosts: [String]
    }

    struct PageInfo {
        let tab: Tab
        let webView: WKWebView
        let host: String
        let url: String
        let state: String
    }

    private static var pending: [UUID: Pending] = [:]

    private static func finalize(_ receipt: DPPStudioExecutionCore.Receipt) -> DPPStudioExecutionCore.Receipt {
        _ = DPPStudioReceiptHistoryStore.shared.record(receipt)
        return receipt
    }

    static func resetForTesting() {
        pending.removeAll()
    }

    private static func currentPage() -> PageInfo? {
        guard let active = DPPStudioTrialService.activePage() else { return nil }
        return PageInfo(tab: active.tab, webView: active.webView,
                        host: active.host, url: active.url, state: active.state)
    }

    private static func actionInput(proto: DesireProtocol, name: String)
        -> DPPStudioActionPlanCore.ActionInput? {
        DPPStudioTrialService.actionInput(proto: proto, name: name)
    }

    private static func targetStates(webView: WKWebView,
                                     steps: [DPPStudioExecutionCore.Step]) async
        -> [String: DPPStudioExecutionCore.TargetState]? {
        let items: [[String: String]] = steps.map {
            ["selector": $0.selector, "kind": $0.op == .click ? "click" : "editable"]
        }
        let script = """
        const items = Array.isArray(steps) ? steps : [];
        const out = {};
        function visible(node) {
          const r = node.getBoundingClientRect();
          const cs = getComputedStyle(node);
          return r.width > 0 && r.height > 0 && cs.display !== 'none'
            && cs.visibility !== 'hidden' && cs.visibility !== 'collapse'
            && parseFloat(cs.opacity || '1') > 0;
        }
        for (let i = 0; i < items.length; i++) {
          const item = items[i];
          let nodes;
          try { nodes = Array.from(document.querySelectorAll(item.selector)); }
          catch (e) { out[item.selector] = 'invalid'; continue; }
          if (nodes.length === 0) { out[item.selector] = 'missing'; continue; }
          if (nodes.length > 1) { out[item.selector] = 'ambiguous'; continue; }
          const node = nodes[0];
          if (item.kind === 'click') {
            if (node.disabled || node.getAttribute('aria-disabled') === 'true') {
              out[item.selector] = 'disabled'; continue;
            }
            const cs = getComputedStyle(node);
            if (cs.pointerEvents === 'none') { out[item.selector] = 'disabled'; continue; }
            out[item.selector] = visible(node) ? 'visible' : 'hidden';
          } else {
            const editable = node.tagName === 'TEXTAREA' || node.tagName === 'INPUT'
              || node.tagName === 'SELECT' || node.isContentEditable === true;
            out[item.selector] = (editable && visible(node)) ? 'visible' : 'hidden';
          }
        }
        return JSON.stringify(out);
        """
        guard let raw = try? await webView.callAsyncJavaScript(
            script, arguments: ["steps": items], in: nil, contentWorld: .page) as? String,
              let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        var out: [String: DPPStudioExecutionCore.TargetState] = [:]
        for (selector, value) in object {
            out[selector] = DPPStudioExecutionCore.TargetState(
                displayState: value as? String ?? "")
        }
        return out
    }

    private static func plan(proto: DesireProtocol, actionName: String,
                             adapterHosts: [String], page: PageInfo,
                             states: [String: DPPStudioExecutionCore.TargetState]?) -> DPPStudioExecutionCore.Plan? {
        guard let action = proto.actions.first(where: { $0.name == actionName }) else { return nil }
        return DPPStudioExecutionCore.plan(
            actionName: action.name, effects: action.effects,
            danger: action.danger == true, run: action.run,
            host: page.host, pageURL: page.url, adapterHosts: adapterHosts,
            pageState: page.state, targetStates: states)
    }

    private static func failureReceipt(_ code: String, plan: DPPStudioExecutionCore.Plan? = nil,
                                       page: PageInfo? = nil,
                                       ticket: DPPStudioExecutionCore.Ticket? = nil,
                                       startedAt: Date = Date()) -> DPPStudioExecutionCore.Receipt {
        DPPStudioExecutionCore.Receipt(
            actionName: plan?.actionName ?? ticket?.actionName ?? "",
            host: plan?.host ?? page?.host ?? "",
            pageURL: plan?.pageURL ?? page?.url ?? "",
            planHash: plan?.planHash ?? ticket?.planHash ?? "",
            ticketID: ticket?.id, startedAt: startedAt, finishedAt: Date(),
            steps: [], postcondition: "not-run", code: code, ok: false)
    }

    static func prepare(proto: DesireProtocol, actionName: String,
                        adapterHosts: [String]) async -> [String: Any] {
        guard let page = currentPage() else {
            return ["ok": false, "code": "page-unsupported", "error": "Error: page-unsupported"]
        }
        guard let action = proto.actions.first(where: { $0.name == actionName }) else {
            return ["ok": false, "code": "action-not-found", "error": "Error: action-not-found"]
        }
        let initial = DPPStudioExecutionCore.plan(
            actionName: action.name, effects: action.effects,
            danger: action.danger == true, run: action.run,
            host: page.host, pageURL: page.url, adapterHosts: adapterHosts,
            pageState: page.state, targetStates: nil)
        var finalPlan = initial
        let steps = DPPStudioExecutionCore.parseSteps(run: action.run).steps
        if !steps.isEmpty, initial.effectsClass == "local" {
            let states = await targetStates(webView: page.webView, steps: steps)
            if let plan = plan(proto: proto, actionName: actionName,
                               adapterHosts: adapterHosts, page: page, states: states) {
                finalPlan = plan
            }
        }
        var out = finalPlan.bridgeJSON
        out["ok"] = true
        return out
    }

    static func approve(proto: DesireProtocol, actionName: String,
                        adapterHosts: [String], expectedPlanHash: String,
                        confirm: Bool, now: Date = Date()) async -> [String: Any] {
        guard confirm else {
            return ["ok": false, "code": "confirm-required", "error": "Error: confirm-required"]
        }
        guard let page = currentPage() else {
            return ["ok": false, "code": "page-unsupported", "error": "Error: page-unsupported"]
        }
        guard let action = proto.actions.first(where: { $0.name == actionName }) else {
            return ["ok": false, "code": "action-not-found", "error": "Error: action-not-found"]
        }
        let steps = DPPStudioExecutionCore.parseSteps(run: action.run).steps
        let states: [String: DPPStudioExecutionCore.TargetState]?
        if !steps.isEmpty {
            states = await targetStates(webView: page.webView, steps: steps)
        } else {
            states = nil
        }
        guard let plan = plan(proto: proto, actionName: actionName,
                              adapterHosts: adapterHosts, page: page, states: states) else {
            return ["ok": false, "code": "action-not-found", "error": "Error: action-not-found"]
        }
        guard expectedPlanHash == plan.planHash else {
            return ["ok": false, "code": "plan-stale", "error": "Error: plan-stale"]
        }
        guard plan.canApprove else {
            let code = plan.blockers.first ?? "plan-blocked"
            var out = plan.bridgeJSON
            out["ok"] = false
            out["code"] = code
            out["error"] = "Error: \(code)"
            return out
        }
        guard let ticket = DPPStudioExecutionCore.issueTicket(
            plan: plan, actionName: actionName, host: page.host,
            pageURL: page.url, now: now) else {
            return ["ok": false, "code": "plan-blocked", "error": "Error: plan-blocked"]
        }
        pending[ticket.id] = Pending(ticket: ticket, action: action, adapterHosts: adapterHosts)
        return ["ok": true, "ticket": ticket.bridgeJSON, "plan": plan.bridgeJSON]
    }

    static func execute(ticketID: UUID, now: Date = Date()) async -> DPPStudioExecutionCore.Receipt {
        let started = Date()
        guard let entry = pending[ticketID] else {
            return failureReceipt("ticket-missing", startedAt: started)
        }
        guard let page = currentPage() else {
            return finalize(failureReceipt("page-unsupported", ticket: entry.ticket, startedAt: started))
        }
        let action = entry.action
        // 1) 先按当前 host/URL 复核票据（planHash 由 action 内容与当前页计算）。
        let currentHash = DPPStudioExecutionCore.planHash(
            actionName: action.name, effects: action.effects,
            danger: action.danger == true, run: action.run,
            host: page.host, pageURL: page.url)
        if let error = DPPStudioExecutionCore.validateTicket(
            entry.ticket, actionName: action.name, host: page.host,
            pageURL: page.url, currentPlanHash: currentHash, now: now) {
            return finalize(failureReceipt(error, page: page, ticket: entry.ticket, startedAt: started))
        }
        let parsed = DPPStudioExecutionCore.parseSteps(run: action.run)
        // 2) 目标二次校验 + 最终 plan：票据此刻消费，任何后续失败也不得重放。
        pending[ticketID]?.ticket.consumed = true
        guard parsed.blockers.isEmpty, !parsed.steps.isEmpty else {
            return finalize(failureReceipt(parsed.blockers.first ?? "step-invalid",
                                           page: page, ticket: entry.ticket, startedAt: started))
        }
        let states = await targetStates(webView: page.webView, steps: parsed.steps)
        let finalPlan = DPPStudioExecutionCore.plan(
            actionName: action.name, effects: action.effects,
            danger: action.danger == true, run: action.run,
            host: page.host, pageURL: page.url,
            adapterHosts: entry.adapterHosts, pageState: page.state,
            targetStates: states)
        if let blocker = finalPlan.blockers.first {
            return finalize(failureReceipt(blocker, plan: finalPlan, page: page,
                                           ticket: entry.ticket, startedAt: started))
        }
        if let error = DPPStudioExecutionCore.executionAllowed(
            finalPlan, ticket: entry.ticket, currentHost: page.host,
            currentURL: page.url, now: now) {
            return finalize(failureReceipt(error, plan: finalPlan, page: page,
                                           ticket: entry.ticket, startedAt: started))
        }
        // 3) 在页面世界执行：一次解析全部目标，任何目标不满足则不执行第一步。
        let payload: [[String: Any]] = parsed.steps.map { step in
            var row: [String: Any] = ["op": step.op.rawValue, "selector": step.selector,
                                      "index": step.index]
            if let value = step.value { row["value"] = value }
            return row
        }
        let script = """
        const steps = Array.isArray(stepsInput) ? stepsInput : [];
        const resolved = [];
        function visible(node) {
          const r = node.getBoundingClientRect();
          const cs = getComputedStyle(node);
          return r.width > 0 && r.height > 0 && cs.display !== 'none'
            && cs.visibility !== 'hidden' && cs.visibility !== 'collapse'
            && parseFloat(cs.opacity || '1') > 0;
        }
        function fail(code) { return JSON.stringify({ ok: false, code: code, steps: [] }); }
        for (let i = 0; i < steps.length; i++) {
          const step = steps[i];
          let nodes;
          try { nodes = Array.from(document.querySelectorAll(step.selector)); }
          catch (e) { return fail('step-invalid'); }
          if (nodes.length === 0) return fail('target-missing');
          if (nodes.length > 1) return fail('target-ambiguous');
          const el = nodes[0];
          if (step.op === 'click') {
            if (el.disabled || el.getAttribute('aria-disabled') === 'true'
                || getComputedStyle(el).pointerEvents === 'none') return fail('target-disabled');
            if (!visible(el)) return fail('target-hidden');
          } else {
            const editable = el.tagName === 'TEXTAREA' || el.tagName === 'INPUT'
              || el.tagName === 'SELECT' || el.isContentEditable === true;
            if (!editable || !visible(el)) return fail('target-hidden');
          }
          resolved.push({ step: step, el: el });
        }
        const results = [];
        for (let i = 0; i < resolved.length; i++) {
          const item = resolved[i];
          const step = item.step;
          const el = item.el;
          try {
            if (step.op === 'fill') {
              el.focus();
              if (el.isContentEditable) {
                el.textContent = step.value;
                el.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: step.value }));
              } else {
                const proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
                Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, step.value);
                el.dispatchEvent(new Event('input', { bubbles: true }));
                el.dispatchEvent(new Event('change', { bubbles: true }));
              }
            } else if (step.op === 'select') {
              el.focus();
              const proto = el.tagName === 'SELECT' ? HTMLSelectElement.prototype : HTMLInputElement.prototype;
              Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, step.value);
              el.dispatchEvent(new Event('change', { bubbles: true }));
            } else if (step.op === 'click') {
              el.click();
            }
            results.push({ index: step.index, op: step.op, selector: step.selector, status: 'ok' });
          } catch (e) {
            results.push({ index: step.index, op: step.op, selector: step.selector,
                           status: 'failed', code: 'step-failed' });
            return JSON.stringify({ ok: false, code: 'step-failed', steps: results });
          }
        }
        return JSON.stringify({ ok: true, code: null, steps: results });
        """
        let raw: String?
        do {
            raw = try await page.webView.callAsyncJavaScript(
                script, arguments: ["stepsInput": payload], in: nil, contentWorld: .page) as? String
        } catch {
            raw = nil
        }
        let afterHost = page.webView.url?.host?.lowercased() ?? ""
        let afterURL = page.webView.url?.absoluteString ?? ""
        var stepResults: [DPPStudioExecutionCore.StepResult] = []
        var code: String?
        var ok = false
        if afterHost != page.host || afterURL != page.url {
            code = "outcome-unknown"
            stepResults = parsed.steps.map {
                .init(index: $0.index, op: $0.op.rawValue, selector: $0.selector,
                      status: "unknown", code: "page-changed")
            }
        } else if let raw, let data = raw.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let rows = (object["steps"] as? [[String: Any]]) ?? []
            stepResults = rows.map { row in
                DPPStudioExecutionCore.StepResult(
                    index: row["index"] as? Int ?? 0,
                    op: row["op"] as? String ?? "",
                    selector: row["selector"] as? String ?? "",
                    status: row["status"] as? String ?? "failed",
                    code: row["code"] as? String)
            }
            ok = (object["ok"] as? Bool) ?? false
            code = object["code"] as? String
        } else {
            code = "page-unsupported"
        }

        var postcondition = "not-configured"
        if ok, let selector = action.success, !selector.isEmpty {
            let rawExists = try? await page.webView.callAsyncJavaScript(
                "return !!document.querySelector(sel);",
                arguments: ["sel": selector], in: nil, contentWorld: .page)
            let exists = (rawExists as? Bool) == true
            if exists {
                postcondition = "verified"
            } else {
                postcondition = "failed"
                ok = false
                code = "postcondition-failed"
            }
        }
        let receipt = DPPStudioExecutionCore.Receipt(
            actionName: action.name, host: page.host, pageURL: page.url,
            planHash: finalPlan.planHash, ticketID: entry.ticket.id,
            startedAt: started, finishedAt: Date(), steps: stepResults,
            postcondition: postcondition, code: code, ok: ok)
        if ok {
            page.tab.browser.lastDPPAction = DPPActionUndoCore.Record(
                actionName: action.name, argsJSON: "{}", host: page.host,
                pageURL: page.url,
                hasUndo: DPPActionUndoCore.steps(from: action) != nil)
            PageActionLedger.shared.record(
                tool: "dppStudio", target: action.name,
                phrase: "local \(parsed.steps.count) step(s)",
                decision: "approved-once")
        }
        return finalize(receipt)
    }

    // MARK: - Bridge

    private static func decode(_ body: [String: Any]) -> (proto: DesireProtocol, action: String, hosts: [String])? {
        let decoded = AutomationServer.dppStudioDecodeProtocol(body)
        guard let proto = decoded.proto else { return nil }
        let action = AutomationServer.string(body, "action") ?? ""
        guard !action.isEmpty else { return nil }
        let hosts = (body["hosts"] as? [String]) ?? (body["adapterHosts"] as? [String]) ?? []
        return (proto, action, hosts)
    }

    static func bridgePrepare(_ body: [String: Any]) async -> [String: Any] {
        guard let input = decode(body) else {
            return ["ok": false, "code": "protocol-unreadable",
                    "error": "Error: protocol-unreadable"]
        }
        return await prepare(proto: input.proto, actionName: input.action,
                             adapterHosts: input.hosts)
    }

    static func bridgeApprove(_ body: [String: Any]) async -> [String: Any] {
        guard let input = decode(body) else {
            return ["ok": false, "code": "protocol-unreadable",
                    "error": "Error: protocol-unreadable"]
        }
        let confirm = (body["confirm"] as? Bool) ?? false
        let hash = AutomationServer.string(body, "planHash") ?? ""
        return await approve(proto: input.proto, actionName: input.action,
                             adapterHosts: input.hosts, expectedPlanHash: hash,
                             confirm: confirm)
    }

    static func bridgeExecute(_ body: [String: Any]) async -> [String: Any] {
        guard let raw = AutomationServer.string(body, "ticketID"),
              let id = UUID(uuidString: raw) else {
            return ["ok": false, "code": "ticket-missing", "error": "Error: ticket-missing"]
        }
        let receipt = await execute(ticketID: id)
        var out = receipt.bridgeJSON
        if let stored = DPPStudioReceiptHistoryStore.shared.receipts.first(where: {
            $0.ticketID == id && abs($0.startedAt.timeIntervalSince(receipt.startedAt)) < 1
        }) {
            out["receiptID"] = stored.id.uuidString
            out["stored"] = true
        } else {
            out["stored"] = false
        }
        return out
    }
}
