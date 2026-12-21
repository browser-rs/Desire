import AppKit
import SwiftUI

/// 工作流 Webhook 管理（v0.9.29 ③-1；v0.9.30 ④-1 签名/轮换/调用示例）：
/// 分「监听状态」「发送凭据」「调用示例」三段。监听与签名开关独立；敏感
/// 步骤/输入或跨标签步骤的工作流不可启用监听。明文密钥只在首次开启生成或
/// 轮换后展示一次，普通详情/快照/AX 名称不含密钥或 URL token。
struct WorkflowWebhookSheet: View {
    @ObservedObject private var store = WorkflowStore.shared
    @ObservedObject private var server = WebhookTriggerServer.shared
    let workflow: Workflow
    /// 离屏快照夹具可注入展示 URL；正常路径为 nil，从监听器实时取。
    let previewURL: String?
    /// 离屏快照夹具可注入签名状态；正常路径为 nil，从 vault 内存快照计算。
    let previewAuthStatus: WorkflowWebhookSigningCore.StatusSnapshot?
    let previewLastAuthFailure: WorkflowAuthFailureSummary?
    @Environment(\.dismiss) private var dismiss
    @State private var note: String?
    @State private var revealedSecret: String?
    @State private var showSetKey = false
    @State private var setKeyInput = ""
    @State private var confirmAction: ConfirmAction?
    @State private var busy = false
    @State private var credentialTick = 0

    private enum ConfirmAction {
        case rotateURL
        case disableSigning
        case rotateSigning
        case retirePrevious
    }

    init(workflow: Workflow, previewURL: String? = nil,
         previewAuthStatus: WorkflowWebhookSigningCore.StatusSnapshot? = nil,
         previewLastAuthFailure: WorkflowAuthFailureSummary? = nil) {
        self.workflow = workflow
        self.previewURL = previewURL
        self.previewAuthStatus = previewAuthStatus
        self.previewLastAuthFailure = previewLastAuthFailure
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

    private var credentialStatus: WorkflowWebhookSigningCore.StatusSnapshot {
        _ = credentialTick
        if let previewAuthStatus { return previewAuthStatus }
        return WorkflowWebhookSigningCore.status(
            for: current.webhook,
            keys: AppSecretsVault.shared.workflowWebhookKeysSnapshot(),
            now: Date())
    }

    private var lastFailure: WorkflowAuthFailureSummary? {
        if let previewLastAuthFailure { return previewLastAuthFailure }
        _ = server.workflowAuthRevision
        return server.lastWorkflowAuthFailure(for: workflow.id)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "link",
            title: String(localized: "Workflow Webhook"),
            subtitle: "\(current.name) · \(current.host)",
            width: 620,
            height: 760,
            actions: {
                Button(String(localized: "Done")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    listenerSection
                    Divider().opacity(0.4)
                    credentialSection
                    if let revealedSecret {
                        revealedSecretBox(revealedSecret)
                    }
                    Divider().opacity(0.4)
                    sampleSection
                    if let lastFailure {
                        lastFailureRow(lastFailure)
                    }
                    if let note {
                        DesireSheetNotice(kind: .info, message: note)
                            .accessibilityIdentifier("workflow.webhook.note")
                    }
                }
            },
            footer: { footer })
        .accessibilityIdentifier("workflow.webhook.sheet")
        .task {
            guard previewAuthStatus == nil else { return }
            if !AppSecretsVault.shared.isLoaded {
                _ = await AppSecretsVault.shared.ensureLoadedForUse()
            }
            credentialTick &+= 1
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(
            get: { confirmAction != nil },
            set: { if !$0 { confirmAction = nil } })) {
            if let confirmAction {
                switch confirmAction {
                case .rotateURL:
                    Button(String(localized: "Change URL"), role: .destructive) { performRotateURL() }
                case .disableSigning:
                    Button(String(localized: "Disable signing"), role: .destructive) {
                        performDisableSigning()
                    }
                case .rotateSigning:
                    Button(String(localized: "Rotate signing key")) { performRotateSigning() }
                case .retirePrevious:
                    Button(String(localized: "Retire old key"), role: .destructive) {
                        performRetirePrevious()
                    }
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) { confirmAction = nil }
        } message: {
            if let confirmAction {
                Text(confirmMessage(confirmAction))
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "link")
                .foregroundStyle(.secondary)
            Text(String(localized: "Workflow Webhook"))
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            Button(String(localized: "Done")) { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
    }

    private var nameRow: some View {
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
    }

    @ViewBuilder
    private var listenerSection: some View {
        Text(String(localized: "Listener"))
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.secondary)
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
                    Button(String(localized: "Change URL…")) { confirmAction = .rotateURL }
                        .controlSize(.small)
                        .disabled(busy)
                        .accessibilityIdentifier("workflow.webhook.rotate")
                    Text(String(localized: "Old URLs stop working immediately after changing the URL."))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    if !credentialStatus.signingEnabled {
                        HStack(spacing: 5) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.orange)
                            Text(String(localized: "Unsigned — anyone with this local URL can trigger the workflow."))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.orange)
                                .accessibilityIdentifier("workflow.webhook.unsigned")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var credentialSection: some View {
        HStack(spacing: 6) {
            Text(String(localized: "Sending credentials"))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            if credentialStatus.signingEnabled {
                Text(String(localized: "Signature + timestamp"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.green.opacity(0.12)))
                    .accessibilityIdentifier("workflow.webhook.signedBadge")
            }
        }
        Toggle(String(localized: "Require signature"), isOn: Binding(
            get: { credentialStatus.signingEnabled },
            set: { on in
                if on { performEnableSigning() } else { confirmAction = .disableSigning }
            }))
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(busy)
            .accessibilityIdentifier("workflow.webhook.signing")

        if credentialStatus.signingEnabled {
            Toggle(String(localized: "Require timestamp"), isOn: Binding(
                get: { credentialStatus.requireTimestamp },
                set: { setRequireTimestamp($0) }))
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .disabled(busy)
                .accessibilityIdentifier("workflow.webhook.requireTimestamp")
        }

        if credentialStatus.secretState == "current", let hint = credentialStatus.secretHint {
            Text(String(format: String(localized: "Key fingerprint: …%@"), hint))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .accessibilityIdentifier("workflow.webhook.fingerprint")
        } else if credentialStatus.signingEnabled {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                Text(String(localized: "Signing credentials are unavailable. Requests are rejected until you rotate or set a key."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("workflow.webhook.credentialsUnavailable")
            }
        } else if credentialStatus.secretState == "none" {
            Text(String(localized: "No signing key configured."))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }

        if credentialStatus.previousActive,
           let previousHint = credentialStatus.previousSecretHint,
           let expires = credentialStatus.previousSecretExpiresAt {
            HStack(spacing: 6) {
                Text(String(format: String(localized: "Old key …%@"), previousHint))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(String(localized: "accepted until"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Text(expires, format: .dateTime.month().day().hour().minute())
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Retire old key…")) { confirmAction = .retirePrevious }
                    .controlSize(.small)
                    .disabled(busy)
                    .accessibilityIdentifier("workflow.webhook.retireSecret")
            }
        }

        HStack(spacing: 8) {
            if credentialStatus.secretState == "current" || credentialStatus.signingEnabled {
                Button(String(localized: "Rotate signing key…")) {
                    confirmAction = .rotateSigning
                }
                .controlSize(.small)
                .disabled(busy)
                .accessibilityIdentifier("workflow.webhook.rotateSecret")
            }
            Button(String(localized: "Set existing key…")) {
                showSetKey.toggle()
                note = nil
            }
            .controlSize(.small)
            .disabled(busy)
            .accessibilityIdentifier("workflow.webhook.setSecret")
            if credentialStatus.signingEnabled {
                Button(String(localized: "Disable signing…")) {
                    confirmAction = .disableSigning
                }
                .controlSize(.small)
                .disabled(busy)
                .accessibilityIdentifier("workflow.webhook.disableSigning")
            }
        }

        if showSetKey {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    SecureField(String(localized: "32–128 hex secret"), text: $setKeyInput)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .onSubmit { applySetKey() }
                        .accessibilityIdentifier("workflow.webhook.secretInput")
                    Button(String(localized: "Apply")) { applySetKey() }
                        .controlSize(.small)
                        .disabled(busy || setKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("workflow.webhook.applySecret")
                    Button(String(localized: "Cancel")) {
                        showSetKey = false
                        setKeyInput = ""
                    }
                    .controlSize(.small)
                    .disabled(busy)
                }
                Text(String(localized: "Accepts 32–128 hexadecimal characters; stored in the app keychain, never in the workflow."))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
        }
    }

    private func revealedSecretBox(_ secret: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "key.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                Text(String(localized: "New signing secret (shown once)"))
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Button(String(localized: "Copy secret")) { copySecret() }
                    .controlSize(.small)
                    .accessibilityIdentifier("workflow.webhook.copySecret")
                Button(String(localized: "I saved it")) { revealedSecret = nil }
                    .controlSize(.small)
            }
            Text(secret)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .accessibilityLabel(Text(String(localized: "New signing secret")))
                .accessibilityIdentifier("workflow.webhook.revealedSecret")
            Text(String(localized: "Copy now — this key is not shown again. Use Set existing key or rotate if you lose it."))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.10)))
    }

    private var sampleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(String(localized: "Call example"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Copy example")) { copySample() }
                    .controlSize(.small)
                    .accessibilityIdentifier("workflow.webhook.copySample")
            }
            ScrollView {
                Text(WorkflowWebhookSigningCore.sampleScript(
                    signingEnabled: credentialStatus.signingEnabled,
                    requireTimestamp: credentialStatus.requireTimestamp))
                    .font(.system(size: 10, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .accessibilityIdentifier("workflow.webhook.sample")
            }
            .frame(maxHeight: 112)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor)))
            Text(String(localized: "The example uses environment placeholders only, never your real URL token or secret. A 202 response means accepted — results appear in run history; it does not guarantee exactly-once delivery."))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func lastFailureRow(_ failure: WorkflowAuthFailureSummary) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
            Text(String(localized: "Recent authentication failure"))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(authReasonLabel(failure.reason))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.orange)
            Spacer()
            Text(failure.at, format: .dateTime.hour().minute())
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
        }
        .accessibilityIdentifier("workflow.webhook.lastFailure")
    }

    private var footer: some View {
        Text(String(localized: "Listens on localhost only. POST a JSON object whose keys match the workflow inputs; values are never saved or logged. Sensitive steps/inputs and cross-tab steps cannot run unattended."))
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var confirmTitle: String {
        guard let confirmAction else { return "" }
        switch confirmAction {
        case .rotateURL: return String(localized: "Change webhook URL?")
        case .disableSigning: return String(localized: "Disable signing?")
        case .rotateSigning: return String(localized: "Rotate signing key?")
        case .retirePrevious: return String(localized: "Retire old signing key?")
        }
    }

    private func confirmMessage(_ action: ConfirmAction) -> String {
        switch action {
        case .rotateURL:
            return String(localized: "The old URL stops working immediately. Accepted runs are not cancelled.")
        case .disableSigning:
            return String(localized: "Requests will be accepted with the URL alone (token-only) until signing is enabled again. The stored key is kept for re-enabling.")
        case .rotateSigning:
            return String(localized: "A new key is generated and shown once. The previous key remains valid during the grace period.")
        case .retirePrevious:
            return String(localized: "The previous key stops working immediately, even before its grace period ends.")
        }
    }

    private func authReasonLabel(_ reason: String) -> String {
        switch reason {
        case "missing-timestamp": return String(localized: "Timestamp missing")
        case "invalid-timestamp": return String(localized: "Invalid timestamp")
        case "stale-timestamp": return String(localized: "Timestamp expired")
        case "missing-signature": return String(localized: "Signature missing")
        case "invalid-signature": return String(localized: "Invalid signature")
        case "replay-detected": return String(localized: "Replay detected")
        case "credentials-unavailable": return String(localized: "Credentials unavailable")
        default: return String(localized: "Authentication failed")
        }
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

    private func performRotateURL() {
        confirmAction = nil
        guard store.rotateWebhookToken(workflowID: workflow.id) else {
            note = String(localized: "Could not update webhook")
            return
        }
        note = String(localized: "URL changed — the old URL is now invalid.")
    }

    private func performEnableSigning() {
        guard !busy else { return }
        busy = true
        note = nil
        Task { @MainActor in
            let outcome = await store.webhookSigningAction(
                workflowID: workflow.id, action: "enable")
            busy = false
            credentialTick &+= 1
            applySigningOutcome(outcome, successNote: String(localized: "Signing enabled."))
        }
    }

    private func setRequireTimestamp(_ on: Bool) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            let outcome = await store.webhookSigningAction(
                workflowID: workflow.id, action: "enable",
                requireTimestamp: on)
            busy = false
            credentialTick &+= 1
            if !outcome.ok {
                note = outcome.reason ?? String(localized: "Could not update signing")
            }
        }
    }

    private func performDisableSigning() {
        confirmAction = nil
        guard !busy else { return }
        busy = true
        revealedSecret = nil
        Task { @MainActor in
            let outcome = await store.webhookSigningAction(
                workflowID: workflow.id, action: "disable")
            busy = false
            credentialTick &+= 1
            if outcome.ok {
                note = String(localized: "Signing disabled — the URL alone can trigger this workflow.")
            } else {
                note = outcome.reason ?? String(localized: "Could not update signing")
            }
        }
    }

    private func performRotateSigning() {
        confirmAction = nil
        guard !busy else { return }
        busy = true
        note = nil
        Task { @MainActor in
            let outcome = await store.webhookSigningAction(
                workflowID: workflow.id, action: "rotate", graceHours: 24)
            busy = false
            credentialTick &+= 1
            applySigningOutcome(outcome, successNote: String(localized: "Signing key rotated."))
        }
    }

    private func performRetirePrevious() {
        confirmAction = nil
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            let outcome = await store.webhookSigningAction(
                workflowID: workflow.id, action: "retire")
            busy = false
            credentialTick &+= 1
            if outcome.ok {
                note = String(localized: "Old signing key revoked.")
            } else {
                note = outcome.reason ?? String(localized: "Could not update signing")
            }
        }
    }

    private func applySetKey() {
        let raw = setKeyInput
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            let outcome = await store.webhookSigningAction(
                workflowID: workflow.id, action: "set", secret: raw)
            busy = false
            credentialTick &+= 1
            if outcome.ok {
                showSetKey = false
                setKeyInput = ""
                revealedSecret = nil
                note = String(localized: "Signing key saved.")
            } else {
                note = outcome.reason ?? String(localized: "Could not update signing")
            }
        }
    }

    private func applySigningOutcome(_ outcome: WorkflowWebhookSigningResult,
                                     successNote: String) {
        if !outcome.ok {
            note = outcome.reason ?? String(localized: "Could not update signing")
            return
        }
        if let secret = outcome.revealSecret {
            revealedSecret = secret
            note = String(localized: "New signing key generated — copy it now; it is shown only once.")
        } else {
            note = successNote
        }
    }

    private func copySecret() {
        guard let revealedSecret else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(revealedSecret, forType: .string)
        note = String(localized: "Copied signing secret")
    }

    private func copySample() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            WorkflowWebhookSigningCore.sampleScript(
                signingEnabled: credentialStatus.signingEnabled,
                requireTimestamp: credentialStatus.requireTimestamp),
            forType: .string)
        note = String(localized: "Copied call example")
    }
}
