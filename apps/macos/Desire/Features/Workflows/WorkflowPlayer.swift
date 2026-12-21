import AppKit
import Foundation
import WebKit

/// 工作流回放器（v0.7.29）：**不调用模型**，按步骤在给定 webview 里执行
/// 点击/输入/选择/导航，并逐步收集成败。敏感值只存在于本次运行的内存里。
/// 一次回放的可变上下文（v0.9.27 ③-1）：页面变量与标签句柄只在本次运行内存里。
@MainActor
final class WorkflowPlaybackContext {
    let mainWebView: WKWebView
    var currentWebView: WKWebView
    let host: WorkflowTabHost?
    var variables: [String: String] = [:]
    var tabHandles: [String: WKWebView] = [:]
    /// 本次运行累计尝试次数（v0.9.28 ③-1）：重试也计入总上限。
    var totalAttempts: Int = 0
    /// 本次运行是否已有成功的页面动作（v0.9.31 F-02，用于结果未知判断）。
    var pageActionAttempted: Bool = false

    init(mainWebView: WKWebView, host: WorkflowTabHost?) {
        self.mainWebView = mainWebView
        self.currentWebView = mainWebView
        self.host = host
    }
}

@MainActor
enum WorkflowPlayer {
    struct StepResult {
        let index: Int
        let kind: Workflow.Step.Kind
        let ok: Bool
        let message: String
        var assertionType: String? = nil
        var attempts: Int = 1
        var failure: WorkflowFailureCore.Classification? = nil

        init(index: Int, kind: Workflow.Step.Kind, ok: Bool, message: String,
             assertionType: String? = nil, attempts: Int = 1,
             failure: WorkflowFailureCore.Classification? = nil) {
            self.index = index
            self.kind = kind
            self.ok = ok
            self.message = message
            self.assertionType = assertionType
            self.attempts = attempts
            self.failure = failure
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
                    inputs: [String: String] = [:],
                    in webView: WKWebView, trigger: String = "manual",
                    host: WorkflowTabHost? = nil,
                    traceID: UUID? = nil,
                    runID explicitRunID: UUID? = nil) async -> RunResult {
        let started = Date()
        let runID = explicitRunID ?? UUID()
        let context = WorkflowPlaybackContext(mainWebView: webView, host: host)
        let steps = WorkflowLogic.stepsForReplay(workflow, values: values)
        var preflightError: String?
        switch WorkflowInputsCore.resolveInputs(inputs: workflow.inputs, provided: inputs) {
        case .success(let resolved):
            context.variables = resolved
        case .failure(let failure):
            preflightError = "input error: \(failure.message)"
        }
        var results: [StepResult] = []
        var failed = false
        if let preflightError {
            failed = true
            let preflightKind = workflow.steps.first?.kind ?? .navigate
            results.append(StepResult(
                index: 0, kind: preflightKind, ok: false, message: preflightError,
                failure: WorkflowFailureCore.classify(kind: preflightKind.rawValue,
                                                       message: preflightError)))
        } else {
            // 从录制起点开始（第一步本身就是 navigate 时由它负责）。
            if steps.first?.kind != .navigate,
               let start = URL(string: workflow.startURL),
               webView.url?.absoluteString != workflow.startURL {
                webView.load(URLRequest(url: start))
                _ = await waitForLoad(webView)
            }
            switch WorkflowFlowCore.compile(steps: steps) {
            case .failure(let failure):
                failed = true
                let kind = steps.first?.kind ?? .navigate
                let message = "flow error: \(failure.rawValue)"
                results.append(StepResult(index: 0, kind: kind, ok: false,
                                          message: message,
                                          failure: WorkflowFailureCore.classify(
                                            kind: kind.rawValue, message: message)))
            case .success(let program):
                var state = WorkflowFlowCore.FlowState(program: program)
                var action = state.start()
                flowLoop: while true {
                    switch action {
                    case .runStep(let index):
                        let step = steps[index]
                        let outcome = await performStepWithRetry(step, index: index, in: context)
                        let assertionType = step.kind == .assert ? step.assertion?.type.rawValue : nil
                        results.append(StepResult(index: index, kind: step.kind, ok: outcome.ok,
                                                  message: outcome.message,
                                                  assertionType: assertionType,
                                                  attempts: outcome.attempts,
                                                  failure: outcome.failure))
                        if !outcome.ok {
                            failed = true
                            action = state.afterStep(ok: false)
                            continue
                        }
                        try? await Task.sleep(for: .milliseconds(120))
                        action = state.afterStep(ok: true)
                    case .evaluateCondition(let index, let assertion, let selectors):
                        let resolved: Workflow.Assertion
                        switch resolveAssertion(assertion, variables: context.variables) {
                        case .success(let value):
                            resolved = value
                        case .failure(let failure):
                            failed = true
                            results.append(StepResult(
                                index: index, kind: .ifCondition, ok: false,
                                message: failure.message,
                                assertionType: assertion.type.rawValue,
                                failure: WorkflowFailureCore.classify(
                                    kind: "if", message: failure.message,
                                    assertionType: assertion.type.rawValue)))
                            break flowLoop
                        }
                        let snapshot = await pageSnapshot(context.currentWebView,
                                                          selectors: selectors)
                        let evaluated = WorkflowAssertCore.evaluate(assertion: resolved,
                                                                    selectors: selectors,
                                                                    page: snapshot)
                        let detail = safeAssertionDetail(original: assertion, resolved: resolved,
                                                        ok: evaluated.ok, detail: evaluated.detail)
                        let branch = evaluated.ok ? "then" : "else"
                        results.append(StepResult(index: index, kind: .ifCondition, ok: true,
                                                  message: "if: \(detail) — \(branch)",
                                                  assertionType: assertion.type.rawValue))
                        try? await Task.sleep(for: .milliseconds(30))
                        action = state.afterCondition(matched: evaluated.ok)
                    case .finish:
                        break flowLoop
                    case .fail(let flowFailure):
                        failed = true
                        if case .executionLimit = flowFailure {
                            let message = "flow error: \(WorkflowFlowCore.Failure.executionLimit.rawValue)"
                            results.append(StepResult(
                                index: steps.count, kind: .repeatBlock, ok: false,
                                message: message,
                                failure: WorkflowFailureCore.classify(
                                    kind: "repeat", message: message)))
                        }
                        break flowLoop
                    }
                }
            }
        }
        if results.count > WorkflowFlowCore.executionLimit {
            results = Array(results.prefix(WorkflowFlowCore.executionLimit))
        }
        let passed = !failed && results.allSatisfy(\.ok)
        let screenshotPath: String? = (failed && preflightError == nil)
            ? await captureFailureScreenshot(webView: context.currentWebView,
                                             workflowID: workflow.id, runID: runID)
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
                                assertionType: $0.assertionType,
                                attempts: $0.attempts,
                                failureCode: $0.failure?.code.rawValue,
                                pageActionAttempted: $0.failure?.pageActionAttempted,
                                outcomeKnown: $0.failure?.outcomeKnown,
                                retryable: $0.failure?.retryable)
            },
            screenshotPath: screenshotPath,
            trigger: trigger, traceID: traceID)
        WorkflowStore.shared.recordRun(record)
        // 审计（v0.8.1）：工作流回放不可撤销，但必须留一条记录。
        AgentActionStore.shared.record(
            tool: "runWorkflow",
            kind: .workflowRun,
            summary: "Workflow \"\(workflow.name)\" on \(workflow.host): \(runResult.ok ? "ok" : "failed")",
            host: workflow.host)
        return runResult
    }

    /// 步骤执行 + 可选重试（v0.9.28 ③-1）：最多 4 次尝试，间隔 300ms；
    /// 总尝试上限由 context.totalAttempts 守。
    private static func performStepWithRetry(
        _ step: Workflow.Step, index: Int, in context: WorkflowPlaybackContext
    ) async -> (ok: Bool, message: String, attempts: Int,
                failure: WorkflowFailureCore.Classification?) {
        let retry = min(max(step.retryCount ?? 0, 0), WorkflowInputsCore.maxRetryCount)
        let maxAttempts = 1 + retry
        let priorPageAction = context.pageActionAttempted
        var attempts = 0
        var ok = false
        var message = ""
        var failure: WorkflowFailureCore.Classification?
        while attempts < maxAttempts {
            attempts += 1
            context.totalAttempts += 1
            if context.totalAttempts > WorkflowInputsCore.maxTotalAttempts {
                let limitMsg = "flow error: execution limit exceeded"
                return (false, limitMsg, attempts,
                        WorkflowFailureCore.classify(kind: step.kind.rawValue,
                                                     message: limitMsg,
                                                     priorPageAction: priorPageAction))
            }
            let outcome = await perform(step, index: index, in: context)
            ok = outcome.0
            message = outcome.1
            if ok {
                failure = nil
                if WorkflowFailureCore.pageActionKinds.contains(step.kind.rawValue) {
                    context.pageActionAttempted = true
                }
                break
            }
            let classified = WorkflowFailureCore.classify(
                kind: step.kind.rawValue, message: message,
                assertionType: step.assertion?.type.rawValue,
                priorPageAction: priorPageAction)
            failure = classified
            if attempts < maxAttempts {
                // v0.9.31 F-02：可能已派发页面动作/结果未知的失败不自动重点击。
                guard classified.retryable, !classified.pageActionAttempted else { break }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        if attempts > 1, !ok {
            message += " (attempts: \(attempts))"
        }
        return (ok, message, attempts, failure)
    }

    /// 敏感步骤阻断的定时/离屏预检失败也要留一条运行记录（v0.9.25 ③-1）。
    static func recordPreflightFailure(_ workflow: Workflow, message: String,
                                       kind: Workflow.Step.Kind, index: Int,
                                       trigger: String, traceID: UUID? = nil,
                                       runID explicitRunID: UUID? = nil) -> RunResult {
        let runID = explicitRunID ?? UUID()
        let failure = WorkflowFailureCore.classify(kind: kind.rawValue,
                                                   message: message)
        let step = StepResult(index: index, kind: kind, ok: false,
                              message: message, failure: failure)
        let record = WorkflowRunRecord(
            id: runID, workflowID: workflow.id, workflowName: workflow.name,
            startedAt: Date(), durationMs: 0, ok: false,
            results: [WorkflowRunStep(index: index, kind: kind.rawValue, ok: false,
                                      message: message,
                                      failureCode: failure.code.rawValue,
                                      pageActionAttempted: failure.pageActionAttempted,
                                      outcomeKnown: failure.outcomeKnown,
                                      retryable: failure.retryable)],
            screenshotPath: nil, trigger: trigger, traceID: traceID)
        WorkflowStore.shared.recordRun(record)
        return RunResult(ok: false, results: [step], runID: runID, screenshotPath: nil)
    }

    // MARK: - 单步

    private static func perform(_ step: Workflow.Step, index: Int,
                                in context: WorkflowPlaybackContext) async -> (Bool, String) {
        let webView = context.currentWebView
        switch step.kind {
        case .ifCondition, .elseBranch, .endIf, .repeatBlock, .endRepeat:
            return (false, "control-flow marker is not a page step")
        case .navigate:
            guard let template = step.url else { return (false, "invalid URL") }
            let resolved: String
            switch WorkflowVarsCore.interpolate(template, values: context.variables) {
            case .success(let value): resolved = value
            case .failure(let failure): return (false, failure.message)
            }
            guard let url = URL(string: resolved) else { return (false, "invalid URL") }
            if webView.url?.absoluteString == resolved { return (true, "already there") }
            webView.load(URLRequest(url: url))
            let loaded = await waitForLoad(webView, timeout: Double(step.timeoutSeconds ?? 20))
            return loaded ? (true, "navigated") : (false, "navigation timed out")
        case .openTab:
            guard let host = context.host else {
                return (false, "cross-tab steps need an interactive window")
            }
            guard let template = step.url else { return (false, "open tab needs a url") }
            let resolved: String
            switch WorkflowVarsCore.interpolate(template, values: context.variables) {
            case .success(let value): resolved = value
            case .failure(let failure): return (false, failure.message)
            }
            guard let url = URL(string: resolved),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  url.host?.isEmpty == false else {
                return (false, "open tab needs an http(s) url")
            }
            let handle = step.variableName?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let handle, !handle.isEmpty,
               context.tabHandles[handle] == nil,
               context.tabHandles.count >= WorkflowVarsCore.maxVariables {
                return (false, "tab handle limit reached")
            }
            guard let newWebView = await host.openWorkflowTab(url: url) else {
                return (false, "could not open a new tab")
            }
            if let handle, !handle.isEmpty { context.tabHandles[handle] = newWebView }
            context.currentWebView = newWebView
            let loaded = await waitForLoad(newWebView, timeout: Double(step.timeoutSeconds ?? 10))
            guard loaded else { return (false, "new tab did not load") }
            return (true, WorkflowVarsCore.openTabSummary(handle: handle))
        case .switchTab:
            guard let host = context.host else {
                return (false, "cross-tab steps need an interactive window")
            }
            guard let rawTarget = step.value,
                  !rawTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return (false, "switch tab needs a target")
            }
            let target = rawTarget.trimmingCharacters(in: .whitespacesAndNewlines)
            let destination: WKWebView?
            if target == WorkflowVarsCore.reservedName {
                destination = context.mainWebView
            } else {
                destination = context.tabHandles[target]
            }
            guard let destination else { return (false, "unknown tab target") }
            guard host.activateWorkflowTab(destination) else {
                return (false, "could not switch tab")
            }
            context.currentWebView = destination
            return (true, "switched tab")
        case .closeTab:
            guard let host = context.host else {
                return (false, "cross-tab steps need an interactive window")
            }
            if context.currentWebView === context.mainWebView {
                return (false, "cannot close the main tab")
            }
            let closing = context.currentWebView
            guard host.closeWorkflowTab(closing) else {
                return (false, "could not close tab")
            }
            context.currentWebView = context.mainWebView
            _ = host.activateWorkflowTab(context.mainWebView)
            context.tabHandles = context.tabHandles.filter { $0.value !== closing }
            return (true, "closed tab")
        case .extract:
            guard let name = step.variableName, WorkflowVarsCore.isValidName(name) else {
                return (false, "extract needs a valid variable name")
            }
            let mode = WorkflowVarsCore.mode(step.extractMode)
            if context.variables[name] == nil, context.variables.count >= WorkflowVarsCore.maxVariables {
                return (false, "variable limit reached")
            }
            let js = extractScript(mode: mode, selectors: step.selectors,
                                   attribute: step.extractAttribute ?? "")
            let raw: Any?
            do {
                raw = try await webView.evaluateJavaScript(js)
            } catch {
                return (false, "extract failed")
            }
            guard let text = raw as? String,
                  let data = text.data(using: .utf8),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else { return (false, "extract failed") }
            guard (object["ok"] as? Bool) == true else {
                let reason = (object["error"] as? String) ?? "extract failed"
                return (false, reason == "attribute not found" ? "attribute not found" : "element not found")
            }
            let rawValue = (object["value"] as? String) ?? ""
            let value = WorkflowVarsCore.sanitizeExtractValue(rawValue, mode: mode)
            let truncated = rawValue.count > WorkflowVarsCore.maxValueLength
            context.variables[name] = value
            return (true, WorkflowVarsCore.extractSummary(
                variableName: name, valueLength: value.count, truncated: truncated))
        case .waitFor:
            let found = await waitForElement(webView, selectors: step.selectors,
                                             timeout: Double(step.timeoutSeconds ?? 10))
            return found ? (true, "appeared") : (false, "element did not appear")
        case .assert:
            guard let assertion = step.assertion else {
                return (false, "assert step has no assertion")
            }
            let resolved: Workflow.Assertion
            switch resolveAssertion(assertion, variables: context.variables) {
            case .success(let value): resolved = value
            case .failure(let failure): return (false, failure.message)
            }
            guard WorkflowLogic.isValidAssertion(resolved, selectors: step.selectors) else {
                return (false, "assertion is incomplete")
            }
            let snapshot = await pageSnapshot(webView, selectors: step.selectors)
            let result = WorkflowAssertCore.evaluate(assertion: resolved,
                                                     selectors: step.selectors, page: snapshot)
            let detail = safeAssertionDetail(original: assertion, resolved: resolved,
                                             ok: result.ok, detail: result.detail)
            return (result.ok, detail)
        case .click, .input, .select, .key:
            var resolvedStep = step
            if let rawValue = step.value {
                switch WorkflowVarsCore.interpolate(rawValue, values: context.variables) {
                case .success(let value): resolvedStep.value = value
                case .failure(let failure): return (false, failure.message)
                }
            }
            let script = script(for: resolvedStep)
            do {
                let value = try await webView.evaluateJavaScript(script)
                let text = (value as? String) ?? "\(value ?? "")"
                return text.hasPrefix("ok") ? (true, text) : (false, text)
            } catch {
                return (false, "JS error: \(error.localizedDescription)")
            }
        }
    }

    private static func resolveAssertion(_ assertion: Workflow.Assertion,
                                         variables: [String: String])
        -> Result<Workflow.Assertion, WorkflowVarsCore.Failure> {
        guard let expected = assertion.expected else { return .success(assertion) }
        switch WorkflowVarsCore.interpolate(expected, values: variables) {
        case .success(let value):
            var copy = assertion
            copy.expected = value
            return .success(copy)
        case .failure(let failure):
            return .failure(failure)
        }
    }

    /// 模板断言的结果详情不回显展开值（避免页面变量进入历史/日志）。
    private static func safeAssertionDetail(original: Workflow.Assertion,
                                            resolved: Workflow.Assertion,
                                            ok: Bool, detail: String) -> String {
        if (original.expected ?? "").contains("{{") {
            return "assert: \(original.type.rawValue) — \(ok ? "pass" : "fail")"
        }
        return detail
    }

    private static func extractScript(mode: String, selectors: [String],
                                      attribute: String) -> String {
        let modeLiteral = jsLiteral(mode)
        let selectorsLiteral = jsLiteral(selectors)
        let attrLiteral = jsLiteral(attribute)
        return """
        (function(){
          var mode = \(modeLiteral);
          var attr = \(attrLiteral);
          var sels = \(selectorsLiteral);
          function pick() {
            for (var i=0;i<sels.length;i++) {
              var s = sels[i];
              if (s.indexOf('text:') === 0) {
                var needle = s.slice(5).trim();
                var nodes = document.querySelectorAll('a,button,[role=button],input[type=submit],[type=button],h1,h2,h3,p,span,div,li,td,th,label');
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
          if (mode === 'title') { return JSON.stringify({ok:true, value: document.title || ''}); }
          if (mode === 'url') { return JSON.stringify({ok:true, value: location.href || ''}); }
          var el = pick();
          if (!el) { return JSON.stringify({ok:false, error:'element not found'}); }
          var value = '';
          if (mode === 'value') {
            value = ('value' in el) ? String(el.value) : '';
          } else if (mode === 'attribute') {
            var got = el.getAttribute(attr);
            if (got === null) { return JSON.stringify({ok:false, error:'attribute not found'}); }
            value = String(got);
          } else {
            value = (el.innerText || el.textContent || '');
          }
          return JSON.stringify({ok:true, value: value});
        })();
        """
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
        case .ifCondition, .elseBranch, .endIf, .repeatBlock, .endRepeat,
             .openTab, .switchTab, .closeTab, .extract:
            return "flow-marker"
        case .click:
            return """
            (function(){
              var sels = \(selectors);
              function visible(el) {
                var r = el.getBoundingClientRect();
                return (r.width > 0 || r.height > 0) || el.offsetParent !== null;
              }
              function pickAll() {
                for (var i=0;i<sels.length;i++) {
                  var s = sels[i];
                  if (s.indexOf('text:') === 0) {
                    var needle = s.slice(5).trim();
                    var nodes = document.querySelectorAll('a,button,[role=button],input[type=submit],[type=button]');
                    var out = [];
                    for (var j=0;j<nodes.length;j++) {
                      if (!visible(nodes[j])) { continue; }
                      var t = (nodes[j].innerText || nodes[j].textContent || '').replace(/\\s+/g,' ').trim();
                      if (t === needle || (t && t.indexOf(needle) >= 0)) { out.push(nodes[j]); }
                    }
                    if (out.length) { return {sel: s, nodes: out}; }
                  } else {
                    try {
                      var list = document.querySelectorAll(s);
                      var out2 = [];
                      for (var k=0;k<list.length;k++) {
                        if (visible(list[k])) { out2.push(list[k]); }
                      }
                      if (out2.length) { return {sel: s, nodes: out2}; }
                    } catch(e) {}
                  }
                }
                return null;
              }
              var found = pickAll();
              if (!found) { return 'not found'; }
              if (found.nodes.length > 1) {
                return 'ambiguous: ' + found.nodes.length + ' visible matches for ' + found.sel;
              }
              var el = found.nodes[0];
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
              function visible(el) {
                var r = el.getBoundingClientRect();
                return (r.width > 0 || r.height > 0) || el.offsetParent !== null;
              }
              function pickAll() {
                for (var i=0;i<sels.length;i++) {
                  if (sels[i].indexOf('text:') === 0) { continue; }
                  try {
                    var list = document.querySelectorAll(sels[i]);
                    var out = [];
                    for (var j=0;j<list.length;j++) {
                      if (visible(list[j])) { out.push(list[j]); }
                    }
                    if (out.length) { return {sel: sels[i], nodes: out}; }
                  } catch(e) {}
                }
                return null;
              }
              var found = pickAll();
              if (!found) { return 'not found'; }
              if (found.nodes.length > 1) {
                return 'ambiguous: ' + found.nodes.length + ' visible matches for ' + found.sel;
              }
              var el = found.nodes[0];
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
              var v = \(value);
              function visible(el) {
                var r = el.getBoundingClientRect();
                return (r.width > 0 || r.height > 0) || el.offsetParent !== null;
              }
              function pickAll() {
                for (var i=0;i<sels.length;i++) {
                  if (sels[i].indexOf('text:') === 0) { continue; }
                  try {
                    var list = document.querySelectorAll(sels[i]);
                    var out = [];
                    for (var j=0;j<list.length;j++) {
                      if (visible(list[j])) { out.push(list[j]); }
                    }
                    if (out.length) { return {sel: sels[i], nodes: out}; }
                  } catch(e) {}
                }
                return null;
              }
              var found = pickAll();
              if (found && found.nodes.length > 1) {
                return 'ambiguous: ' + found.nodes.length + ' visible matches for ' + found.sel;
              }
              var el = (found && found.nodes[0]) || document.activeElement || document.body;
              var ev = new KeyboardEvent('keydown', {key: v, bubbles:true});
              el.dispatchEvent(ev);
              el.dispatchEvent(new KeyboardEvent('keyup', {key: v, bubbles:true}));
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
