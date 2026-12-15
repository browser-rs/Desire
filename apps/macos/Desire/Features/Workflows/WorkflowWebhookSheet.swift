import AppKit
import SwiftUI

/// 工作流 Webhook 管理（v0.9.29 ③-1）：启用/复制本地 URL/轮换 token。
/// 只接受本机回环；敏感步骤/输入或跨标签步骤的工作流不可启用。
struct WorkflowWebhookSheet: View {
    @ObservedObject private var store = WorkflowStore.shared
    let workflow: Workflow
    /// 离屏快照夹具可注入展示 URL；正常路径为 nil，从监听器实时取。
    let previewURL: String?
    @Environment(\.dismiss) private var dismiss
    @State private var note: String?

    init(workflow: Workflow, previewURL: String? = nil) {
        self.workflow = workflow
        self.previewURL = previewURL
    }

    private var current: Workflow {
        store.workflows.first(where: { $0.id == workflow.id }) ?? workflow
    }

    private var blocked: String? {
        WorkflowWebhookCore.preflightFailure(for: current)
    }

    private var enabled: Bool {
        current.webhook?.enabled == true && blocked == nil
    }

    private var urlString: String? {
        guard enabled, let token = current.webhook?.token else { return nil }
        if let previewURL { return previewURL }
        return WebhookTriggerServer.shared.workflowURL(for: token)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "link")
                    .foregroundStyle(.secondary)
                Text(String(localized: "Workflow Webhook"))
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button(String(localized: "Done")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 6) {
                Image(systemName: "rectangle.stack.badge.play")
                    .foregroundStyle(.secondary)
                Text(current.name)
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Text(current.host)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if let blocked {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "Webhook unavailable"))
                            .font(.system(size: 12, weight: .medium))
                        Text(blocked)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.10)))
            } else {
                Toggle(String(localized: "Enable Webhook"), isOn: Binding(
                    get: { enabled },
                    set: { setEnabled($0) }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .accessibilityIdentifier("workflow.webhook.enable")

                if enabled {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(String(localized: "Local URL"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            Text(urlString ?? String(localized: "Preparing…"))
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .controlBackgroundColor)))
                                .accessibilityIdentifier("workflow.webhook.url")
                            Button(String(localized: "Copy URL")) { copyURL() }
                                .controlSize(.small)
                                .disabled(urlString == nil)
                                .accessibilityIdentifier("workflow.webhook.copy")
                        }
                        Button(String(localized: "Rotate Token")) { rotateToken() }
                            .controlSize(.small)
                            .accessibilityIdentifier("workflow.webhook.rotate")
                        Text(String(localized: "Old URLs stop working immediately after rotating."))
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            if let note {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Text(String(localized: "Listens on localhost only. POST a JSON object whose keys match the workflow inputs; values are never saved or logged. Sensitive steps/inputs and cross-tab steps cannot run unattended."))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 460)
        .accessibilityIdentifier("workflow.webhook.sheet")
    }

    private func setEnabled(_ on: Bool) {
        let outcome = store.setWebhook(workflowID: workflow.id, enabled: on)
        if !outcome.ok {
            note = outcome.reason ?? String(localized: "Could not update webhook")
        } else {
            note = on && WebhookTriggerServer.shared.workflowURL(
                for: current.webhook?.token ?? "") == nil
                ? String(localized: "Webhook URL is starting — copy again in a moment.")
                : nil
        }
    }

    private func copyURL() {
        guard let urlString else {
            note = String(localized: "Webhook URL is not ready yet.")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(urlString, forType: .string)
        note = String(localized: "Copied webhook URL")
    }

    private func rotateToken() {
        guard store.rotateWebhookToken(workflowID: workflow.id) else {
            note = String(localized: "Could not update webhook")
            return
        }
        note = String(localized: "Token rotated — the old URL is now invalid.")
    }
}
