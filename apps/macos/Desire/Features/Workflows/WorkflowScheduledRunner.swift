import Foundation
import WebKit

/// 定时工作流执行器（v0.8.1）：在**离屏 webview** 里回放，不占用/切换用户
/// 当前标签页。共享 `WKWebsiteDataStore.default()` 的 Cookie，登录态可复用；
/// 桌面 Safari UA 与浏览器保持一致（避免移动版页面导致选择器不匹配）。
///
/// 敏感步骤不在无人值守路径执行——调用方应在排程时拒绝这类工作流，这里再
/// 兜一层，返回一条明确的失败步骤而不是静默跳过。
@MainActor
enum WorkflowScheduledRunner {
    private struct PreflightFailure {
        let message: String
        let kind: Workflow.Step.Kind
        let index: Int
    }

    /// Webhook 触发用同一离线执行器；有显式输入时由 Webhook 校验后传入。
    static func run(_ workflow: Workflow, trigger: String = "scheduled",
                    inputs: [String: String] = [:],
                    traceID: UUID? = nil,
                    runID: UUID? = nil) async -> WorkflowPlayer.RunResult {
        if let failure = preflightFailure(for: workflow, trigger: trigger) {
            return WorkflowPlayer.recordPreflightFailure(
                workflow,
                message: failure.message,
                kind: failure.kind,
                index: failure.index,
                trigger: trigger, traceID: traceID, runID: runID)
        }
        let config = WKWebViewConfiguration()
        // v0.9.3 件 3-1：用录制时所在档案/容器，而不是一律 Default。
        config.websiteDataStore = OffscreenProfileContext.dataStore(
            profileID: workflow.profileID, containerID: workflow.containerID)
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = BrowserState._desktopSafariUA
        return await WorkflowPlayer.run(workflow, values: [:], inputs: inputs,
                                        in: webView, trigger: trigger,
                                        traceID: traceID, runID: runID)
    }

    private static func preflightFailure(for workflow: Workflow,
                                         trigger: String) -> PreflightFailure? {
        let crossTabKinds: [Workflow.Step.Kind] = [.openTab, .switchTab, .closeTab]
        if trigger == "webhook" {
            guard let message = WorkflowWebhookCore.preflightFailure(for: workflow) else { return nil }
            if let sensitive = workflow.steps.first(where: { $0.sensitive }) {
                return PreflightFailure(message: message, kind: sensitive.kind,
                                        index: workflow.steps.firstIndex(where: { $0.id == sensitive.id }) ?? 0)
            }
            if let tabStep = workflow.steps.first(where: { crossTabKinds.contains($0.kind) }) {
                return PreflightFailure(message: message, kind: tabStep.kind,
                                        index: workflow.steps.firstIndex(where: { $0.id == tabStep.id }) ?? 0)
            }
            return PreflightFailure(message: message,
                                    kind: workflow.steps.first?.kind ?? .navigate, index: 0)
        }
        if let sensitive = workflow.steps.first(where: { $0.sensitive }) {
            return PreflightFailure(
                message: "scheduled runs cannot fill sensitive steps — run it manually",
                kind: sensitive.kind,
                index: workflow.steps.firstIndex(where: { $0.id == sensitive.id }) ?? 0)
        }
        if let inputError = WorkflowInputsCore.preflightFailure(inputs: workflow.inputs) {
            return PreflightFailure(message: inputError,
                                    kind: workflow.steps.first?.kind ?? .navigate, index: 0)
        }
        if let tabStep = workflow.steps.first(where: { crossTabKinds.contains($0.kind) }),
           let tabIndex = workflow.steps.firstIndex(where: { $0.id == tabStep.id }) {
            return PreflightFailure(
                message: "scheduled/offscreen runs cannot open or switch tabs — run it manually",
                kind: tabStep.kind, index: tabIndex)
        }
        return nil
    }
}
