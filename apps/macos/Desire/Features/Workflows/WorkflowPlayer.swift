import AppKit
import Foundation
import WebKit

/// 工作流回放器（v0.7.29）：**不调用模型**，按步骤在给定 webview 里执行
/// 点击/输入/选择/导航，并逐步收集成败。敏感值只存在于本次运行的内存里。
@MainActor
enum WorkflowPlayer {
    struct StepResult {
        let index: Int
        let kind: Workflow.Step.Kind
        let ok: Bool
        let message: String
        var assertionType: String? = nil

        init(index: Int, kind: Workflow.Step.Kind, ok: Bool, message: String,
             assertionType: String? = nil) {
            self.index = index
            self.kind = kind
            self.ok = ok
            self.message = message
            self.assertionType = assertionType
        }
    }

    struct RunResult {
        let ok: Bool
        let results: [StepResult]
        let runID: UUID?
        let screenshotPath: String?

        init(ok: Bool, results: [StepResult],
             runID: UUID? = nil, screenshotPath: String? = nil) {
            self.ok = ok
            self.results = results
            self.runID = runID
            self.screenshotPath = screenshotPath
        }
    }

    static func run(_ workflow: Workflow, values: [UUID: String],
                    in webView: WKWebView, trigger: String = "manual") async -> RunResult {
        let started = Date()
        let runID = UUID()
        let steps = WorkflowLogic.stepsForReplay(workflow, values: values)
        // 从录制起点开始（第一步本身就是 navigate 时由它负责）。
        if steps.first?.kind != .navigate,
           let start = URL(string: workflow.startURL),
           webView.url?.absoluteString != workflow.startURL {
            webView.load(URLRequest(url: start))
            _ = await waitForLoad(webView)
        }
        var results: [StepResult] = []
        var failed = false
        switch WorkflowFlowCore.compile(steps: steps) {
        case .failure(let failure):
            failed = true
            let kind = steps.first?.kind ?? .navigate
            results.append(StepResult(index: 0, kind: kind, ok: false,
                                      message: "flow error: \(failure.rawValue)"))
        case .success(let program):
            var state = WorkflowFlowCore.FlowState(program: program)
            var action = state.start()
            flowLoop: while true {
                switch action {
                case .runStep(let index):
                    let step = steps[index]
                    let (ok, message) = await perform(step, index: index, in: webView)
                    let assertionType = step.kind == .assert ? step.assertion?.type.rawValue : nil
                    results.append(StepResult(index: index, kind: step.kind, ok: ok,
                                              message: message, assertionType: assertionType))
                    if !ok {
                        failed = true
                        action = state.afterStep(ok: false)
                        continue
                    }
                    try? await Task.sleep(for: .milliseconds(120))
                    action = state.afterStep(ok: true)
                case .evaluateCondition(let index, let assertion, let selectors):
                    let snapshot = await pageSnapshot(webView, selectors: selectors)
                    let evaluated = WorkflowAssertCore.evaluate(assertion: assertion,
                                                                selectors: selectors,
                                                                page: snapshot)
                    let branch = evaluated.ok ? "then" : "else"
                    results.append(StepResult(index: index, kind: .ifCondition, ok: true,
                                              message: "if: \(evaluated.detail) — \(branch)",
                                              assertionType: assertion.type.rawValue))
                    try? await Task.sleep(for: .milliseconds(30))
                    action = state.afterCondition(matched: evaluated.ok)
                case .finish:
                    break flowLoop
                case .fail(let flowFailure):
                    failed = true
                    if case .executionLimit = flowFailure {
                        results.append(StepResult(
                            index: steps.count, kind: .repeatBlock, ok: false,
                            message: "flow error: \(WorkflowFlowCore.Failure.executionLimit.rawValue)"))
                    }
                    break flowLoop
                }
            }
        }
        if results.count > WorkflowFlowCore.executionLimit {
            results = Array(results.prefix(WorkflowFlowCore.executionLimit))
        }
        let passed = !failed && results.allSatisfy(\.ok)
        let screenshotPath: String? = failed
            ? await captureFailureScreenshot(webView: webView, workflowID: workflow.id, runID: runID)
            : nil
        let runResult = RunResult(ok: passed, results: results, runID: runID,
                                  screenshotPath: screenshotPath)
        let record = WorkflowRunRecord(
            id: runID,
            workflowID: workflow.id,
            workflowName: workflow.name,
            startedAt: started,
            durationMs: max(0, Int(Date().timeIntervalSince(started) * 1000)),
            ok: passed,
            results: results.map {
                WorkflowRunStep(index: $0.index, kind: $0.kind.rawValue,
                                ok: $0.ok, message: $0.message,
                                assertionType: $0.assertionType)
            },
            screenshotPath: screenshotPath,
            trigger: trigger)
        WorkflowStore.shared.recordRun(record)
        // 审计（v0.8.1）：工作流回放不可撤销，但必须留一条记录。
        AgentActionStore.shared.record(
            tool: "runWorkflow",
            kind: .workflowRun,
            summary: "Workflow \"\(workflow.name)\" on \(workflow.host): \(runResult.ok ? "ok" : "failed")",
            host: workflow.host)
        return runResult
    }

    /// 敏感步骤阻断的定时/离屏预检失败也要留一条运行记录（v0.9.25 ③-1）。
    static func recordPreflightFailure(_ workflow: Workflow, message: String,
                                       kind: Workflow.Step.Kind, index: Int,
                                       trigger: String) -> RunResult {
        let runID = UUID()
        let step = StepResult(index: index, kind: kind, ok: false, message: message)
        let record = WorkflowRunRecord(
            id: runID, workflowID: workflow.id, workflowName: workflow.name,
            startedAt: Date(), durationMs: 0, ok: false,
            results: [WorkflowRunStep(index: index, kind: kind.rawValue, ok: false, message: message)],
            screenshotPath: nil, trigger: trigger)
        WorkflowStore.shared.recordRun(record)
        return RunResult(ok: false, results: [step], runID: runID, screenshotPath: nil)
    }

    // MARK: - 单步

    private static func perform(_ step: Workflow.Step, index: Int,
                                in webView: WKWebView) async -> (Bool, String) {
        switch step.kind {
        case .ifCondition, .elseBranch, .endIf, .repeatBlock, .endRepeat:
            return (false, "control-flow marker is not a page step")
        case .navigate:
            guard let raw = step.url, let url = URL(string: raw) else { return (false, "invalid URL") }
            if webView.url?.absoluteString == raw { return (true, "already there") }
            webView.load(URLRequest(url: url))
            let loaded = await waitForLoad(webView)
            return loaded ? (true, "navigated") : (false, "navigation timed out")
        case .waitFor:
            let found = await waitForElement(webView, selectors: step.selectors, timeout: 10)
            return found ? (true, "appeared") : (false, "element did not appear")
        case .assert:
            guard let assertion = step.assertion else {
                return (false, "assert step has no assertion")
            }
            guard WorkflowLogic.isValidAssertion(assertion, selectors: step.selectors) else {
                return (false, "assertion is incomplete")
            }
            let snapshot = await pageSnapshot(webView, selectors: step.selectors)
            let result = WorkflowAssertCore.evaluate(assertion: assertion,
                                                     selectors: step.selectors, page: snapshot)
            return (result.ok, result.detail)
        case .click, .input, .select, .key:
            let script = script(for: step)
            do {
                let value = try await webView.evaluateJavaScript(script)
                let text = (value as? String) ?? "\(value ?? "")"
                return text.hasPrefix("ok") ? (true, text) : (false, text)
            } catch {
                return (false, "JS error: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - 断言快照 / 失败现场（v0.9.25 ③-1）

    private static func pageSnapshot(_ webView: WKWebView,
                                     selectors: [String]) async -> WorkflowAssertCore.PageSnapshot {
        let sels = jsLiteral(selectors)
        let js = """
        (function(){
          var sels = \(sels);
          function pick() {
            for (var i=0;i<sels.length;i++) {
              var s = sels[i];
              if (s.indexOf('text:') === 0) {
                var needle = s.slice(5).trim();
                var nodes = document.querySelectorAll('a,button,[role=button],input[type=submit],[type=button],h1,h2,h3,p,span,div');
                for (var j=0;j<nodes.length;j++) {
                  var t = (nodes[j].innerText || nodes[j].textContent || '').replace(/\\s+/g,' ').trim();
                  if (t === needle || (t && t.indexOf(needle) >= 0)) { return nodes[j]; }
                }
              } else {
                try { var el = document.querySelector(s); if (el) { return el; } } catch(e) {}
              }
            }
            return null;
          }
          var el = pick();
          var value = null;
          if (el) {
            if ('value' in el) { value = String(el.value); }
            else { value = (el.innerText || el.textContent || '').trim(); }
          }
          return JSON.stringify({
            text: document.body ? (document.body.innerText || '') : '',
            title: document.title || '',
            url: location.href || '',
            elementExists: !!el,
            value: value
          });
        })();
        """
        guard let raw = try? await webView.evaluateJavaScript(js) as? String,
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return WorkflowAssertCore.PageSnapshot(text: "", title: "", url: "",
                                                   elementExists: false, value: nil)
        }
        return WorkflowAssertCore.PageSnapshot(
            text: (obj["text"] as? String) ?? "",
            title: (obj["title"] as? String) ?? "",
            url: (obj["url"] as? String) ?? "",
            elementExists: obj["elementExists"] as? Bool ?? false,
            value: obj["value"] as? String)
    }

    private static func captureFailureScreenshot(webView: WKWebView,
                                                 workflowID: UUID,
                                                 runID: UUID) async -> String? {
        let image: NSImage? = await withCheckedContinuation { continuation in
            webView.takeSnapshot(with: WKSnapshotConfiguration()) { snapshot, _ in
                continuation.resume(returning: snapshot)
            }
        }
        guard let image,
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let capped = resizeForHistory(cg, maxEdge: 1600)
        let rep = NSBitmapImageRep(cgImage: capped)
        guard let data = rep.representation(using: .png, properties: [:]) else { return nil }
        let url = WorkflowStore.runScreenshotURL(workflowID: workflowID, runID: runID)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return url.path
        } catch {
            return nil
        }
    }

    private nonisolated static func resizeForHistory(_ image: CGImage, maxEdge: Int) -> CGImage {
        let w = image.width, h = image.height
        let longest = max(w, h)
        guard longest > maxEdge, longest > 0 else { return image }
        let scale = Double(maxEdge) / Double(longest)
        let nw = max(1, Int((Double(w) * scale).rounded()))
        let nh = max(1, Int((Double(h) * scale).rounded()))
        guard let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return image
        }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        return ctx.makeImage() ?? image
    }

    /// 生成步骤脚本：候选选择器按顺序尝试；`text:` 走可见文本匹配。
    private static func script(for step: Workflow.Step) -> String {
        let selectors = jsLiteral(step.selectors)
        let value = jsLiteral(step.value ?? "")
        switch step.kind {
        case .ifCondition, .elseBranch, .endIf, .repeatBlock, .endRepeat:
            return "flow-marker"
        case .click:
            return """
            (function(){
              var sels = \(selectors);
              function pick() {
                for (var i=0;i<sels.length;i++) {
                  var s = sels[i];
                  if (s.indexOf('text:') === 0) {
                    var needle = s.slice(5).trim();
                    var nodes = document.querySelectorAll('a,button,[role=button],input[type=submit],[type=button]');
                    for (var j=0;j<nodes.length;j++) {
                      var t = (nodes[j].innerText || nodes[j].textContent || '').replace(/\\s+/g,' ').trim();
                      if (t === needle || (t && t.indexOf(needle) >= 0)) { return nodes[j]; }
                    }
                  } else {
                    try { var el = document.querySelector(s); if (el) { return el; } } catch(e) {}
                  }
                }
                return null;
              }
              var el = pick();
              if (!el) { return 'not found'; }
              el.scrollIntoView({block:'center'});
              try { el.click(); } catch(e) { return 'click failed: ' + e; }
              return 'ok';
            })();
            """
        case .input, .select:
            return """
            (function(){
              var sels = \(selectors);
              var v = \(value);
              function pick() {
                for (var i=0;i<sels.length;i++) {
                  if (sels[i].indexOf('text:') === 0) { continue; }
                  try { var el = document.querySelector(sels[i]); if (el) { return el; } } catch(e) {}
                }
                return null;
              }
              var el = pick();
              if (!el) { return 'not found'; }
              el.scrollIntoView({block:'center'});
              el.focus();
              var proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype
                        : (el.tagName === 'SELECT' ? HTMLSelectElement.prototype : HTMLInputElement.prototype);
              try {
                var setter = Object.getOwnPropertyDescriptor(proto, 'value').set;
                setter.call(el, v);
              } catch(e) { el.value = v; }
              el.dispatchEvent(new Event('input', {bubbles:true}));
              el.dispatchEvent(new Event('change', {bubbles:true}));
              return 'ok';
            })();
            """
        case .key:
            return """
            (function(){
              var sels = \(selectors);
              function pick() {
                for (var i=0;i<sels.length;i++) {
                  if (sels[i].indexOf('text:') === 0) { continue; }
                  try { var el = document.querySelector(sels[i]); if (el) { return el; } } catch(e) {}
                }
                return null;
              }
              var el = pick() || document.activeElement || document.body;
              var ev = new KeyboardEvent('keydown', {key: \(value), bubbles:true});
              el.dispatchEvent(ev);
              el.dispatchEvent(new KeyboardEvent('keyup', {key: \(value), bubbles:true}));
              return 'ok';
            })();
            """
        case .navigate, .waitFor, .assert:
            return "ok"
        }
    }

    /// JSON 编码成 JS 字面量（选择器数组/字符串；避免手拼引号）。
    /// **不要用 JSONSerialization**：裸 String 作顶层对象会抛
    /// NSInvalidArgumentException，ObjC 异常穿进 async 帧会让主 actor 僵尸化。
    private static func jsLiteral(_ value: String) -> String {
        encodeLiteral(value)
    }

    private static func jsLiteral(_ value: [String]) -> String {
        encodeLiteral(value)
    }

    private static func encodeLiteral<T: Encodable>(_ value: T) -> String {
        guard let data = try? JSONEncoder().encode(value),
              let text = String(data: data, encoding: .utf8) else { return "null" }
        return text
    }

    private static func waitForLoad(_ webView: WKWebView, timeout: TimeInterval = 20) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        // 给导航一点起步时间（load 刚调用时 isLoading 可能还是 false）。
        try? await Task.sleep(for: .milliseconds(300))
        while Date() < end {
            let ready = (try? await webView.evaluateJavaScript("document.readyState")) as? String
            if !webView.isLoading, ready == "complete" { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    private static func waitForElement(_ webView: WKWebView, selectors: [String],
                                       timeout: TimeInterval) async -> Bool {
        let sels = jsLiteral(selectors)
        let check = """
        (function(){
          var sels = \(sels);
          for (var i=0;i<sels.length;i++) {
            if (sels[i].indexOf('text:') === 0) { continue; }
            try { if (document.querySelector(sels[i])) { return true; } } catch(e) {}
          }
          return false;
        })();
        """
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if (try? await webView.evaluateJavaScript(check)) as? Bool == true { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }
}
