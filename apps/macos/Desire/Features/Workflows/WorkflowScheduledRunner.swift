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
    static func run(_ workflow: Workflow, trigger: String = "scheduled") async -> WorkflowPlayer.RunResult {
        if let sensitive = workflow.steps.first(where: { $0.sensitive }) {
            return WorkflowPlayer.recordPreflightFailure(
                workflow,
                message: "scheduled runs cannot fill sensitive steps — run it manually",
                kind: sensitive.kind,
                index: sensitiveIndex(in: workflow) ?? 0,
                trigger: trigger)
        }
        if let inputError = WorkflowInputsCore.preflightFailure(inputs: workflow.inputs) {
            return WorkflowPlayer.recordPreflightFailure(
                workflow,
                message: inputError,
                kind: workflow.steps.first?.kind ?? .navigate,
                index: 0,
                trigger: trigger)
        }
        let crossTabKinds: [Workflow.Step.Kind] = [.openTab, .switchTab, .closeTab]
        if let tabStep = workflow.steps.first(where: { crossTabKinds.contains($0.kind) }),
           let tabIndex = workflow.steps.firstIndex(where: { $0.id == tabStep.id }) {
            return WorkflowPlayer.recordPreflightFailure(
                workflow,
                message: "scheduled/offscreen runs cannot open or switch tabs — run it manually",
                kind: tabStep.kind, index: tabIndex, trigger: trigger)
        }
        let config = WKWebViewConfiguration()
        // v0.9.3 件 3-1：用录制时所在档案/容器，而不是一律 Default。
        config.websiteDataStore = OffscreenProfileContext.dataStore(
            profileID: workflow.profileID, containerID: workflow.containerID)
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = BrowserState._desktopSafariUA
        return await WorkflowPlayer.run(workflow, values: [:], inputs: [:],
                                        in: webView, trigger: trigger)
    }

    private static func sensitiveIndex(in workflow: Workflow) -> Int? {
        workflow.steps.firstIndex(where: { $0.sensitive })
    }
}
