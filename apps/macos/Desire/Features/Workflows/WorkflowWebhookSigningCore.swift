import Foundation

/// 工作流 Webhook 签名、时间戳、轮换宽限与传输清洗的纯逻辑（v0.9.30 ④-1，
/// Foundation-only，复用 WebhookSignatureCore 的 HMAC 实现，进 harness）。
/// 密钥只按引用在 vault 中查；任何 status/错误/示例文本都不包含明文密钥或 token。
nonisolated enum WorkflowWebhookSigningCore {
    static let defaultGraceHours = 24
    static let maxGraceHours = 168
    static let maxAuthFailureEntries = 256
    static let authReplayWindowSeconds = WebhookSignatureCore.replayWindowSeconds
    static let maxAuthReplayEntries = WebhookSignatureCore.maxReplayEntries

    static func newSecretRef() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    static func normalizedSecretRef(_ raw: String?) -> String? {
        WebhookTriggerCore.normalizedToken(raw)
    }

    static func clampedGraceHours(_ raw: Int?) -> Int {
        let value = raw ?? defaultGraceHours
        return min(max(value, 0), maxGraceHours)
    }

    static func effectiveRequireTimestamp(_ webhook: Workflow.Webhook?) -> Bool {
        webhook?.signingEnabled == true && webhook?.requireTimestamp != false
    }

    /// 状态摘要（供桥/Sheet 展示；只含短指纹，绝不含 secretRef/明文）。
    struct StatusSnapshot: Equatable, Sendable {
        let signingEnabled: Bool
        let authMode: String          // token | signature | credentialsUnavailable
        let requireTimestamp: Bool
        let secretState: String       // none | current | unavailable
        let secretHint: String?
        let previousSecretHint: String?
        let previousSecretExpiresAt: Date?
        let previousActive: Bool
    }

    static func status(for webhook: Workflow.Webhook?,
                       keys: [String: WorkflowWebhookSecret]?,
                       now: Date = Date()) -> StatusSnapshot {
        let signing = webhook?.signingEnabled == true
        let requireTimestamp = signing && (webhook?.requireTimestamp != false)
        var record: WorkflowWebhookSecret?
        var state: String = "none"
        var hint: String?
        if let webhook, let ref = webhook.secretRef {
            if !ref.isEmpty, let found = keys?[ref],
               let current = WebhookSignatureCore.normalizedSecret(found.current) {
                record = found
                state = "current"
                hint = WebhookSignatureCore.secretHint(current)
            } else {
                state = "unavailable"
            }
        } else if signing {
            state = "unavailable"
        }
        let authMode: String
        if !signing {
            authMode = "token"
        } else if state == "current" {
            authMode = "signature"
        } else {
            authMode = "credentialsUnavailable"
        }
        var previousHint: String?
        var previousExpiry: Date?
        var previousActive = false
        if signing, let webhook, let expires = webhook.previousSecretExpiresAt,
           now <= expires, let record,
           let current = WebhookSignatureCore.normalizedSecret(record.current),
           let previous = WebhookSignatureCore.normalizedSecret(record.previous),
           previous != current {
            previousHint = WebhookSignatureCore.secretHint(previous)
            previousExpiry = expires
            previousActive = true
        }
        return StatusSnapshot(signingEnabled: signing, authMode: authMode,
                              requireTimestamp: requireTimestamp, secretState: state,
                              secretHint: hint, previousSecretHint: previousHint,
                              previousSecretExpiresAt: previousExpiry,
                              previousActive: previousActive)
    }

    struct ValidAuth: Equatable, Sendable {
        let timestamp: Int?
        let signature: String
        let previousUsed: Bool
    }

    enum Verification: Equatable, Sendable {
        case unsigned
        case credentialsUnavailable
        case valid(ValidAuth)
        case rejected(reason: String)
    }

    /// 请求验签：未开启签名 = 旧 token-only；开启签名后缺引用/缺记录/记录坏
    /// 一律 credentialsUnavailable（绝不降级 token-only）；当前密钥与本机宽限内
    /// 的旧密钥均可验证，超过 previousSecretExpiresAt 旧密钥立即失效。
    static func verify(webhook: Workflow.Webhook?,
                       keys: [String: WorkflowWebhookSecret]?,
                       rawBody: Data,
                       signatureHeader: String?,
                       timestampHeader: String?,
                       now: Date = Date()) -> Verification {
        guard let webhook, webhook.signingEnabled == true else { return .unsigned }
        guard let ref = webhook.secretRef, !ref.isEmpty,
              let record = keys?[ref],
              let current = WebhookSignatureCore.normalizedSecret(record.current) else {
            return .credentialsUnavailable
        }
        let requireTimestamp = webhook.requireTimestamp != false
        let nowInt = Int(now.timeIntervalSince1970)
        var candidates = [current]
        if let expires = webhook.previousSecretExpiresAt, now <= expires,
           let previous = WebhookSignatureCore.normalizedSecret(record.previous),
           previous != current {
            candidates.append(previous)
        }
        let sigTrimmed = signatureHeader?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var firstFailure = WebhookSignatureCore.VerifyResult.invalidSignature
        for (index, secret) in candidates.enumerated() {
            let outcome = WebhookSignatureCore.verify(
                header: signatureHeader, timestampHeader: timestampHeader, body: rawBody,
                secret: secret, now: nowInt, requireTimestamp: requireTimestamp)
            if index == 0 { firstFailure = outcome }
            if case .valid(let used) = outcome {
                return .valid(ValidAuth(timestamp: requireTimestamp ? used : nil,
                                        signature: sigTrimmed, previousUsed: index > 0))
            }
        }
        switch firstFailure {
        case .missingTimestamp:
            return .rejected(reason: "missing-timestamp")
        case .invalidTimestamp:
            return .rejected(reason: "invalid-timestamp")
        case .staleTimestamp:
            return .rejected(reason: "stale-timestamp")
        case .invalidSignature:
            return .rejected(reason: sigTrimmed.isEmpty ? "missing-signature" : "invalid-signature")
        case .valid:
            return .credentialsUnavailable
        }
    }

    /// 导出/备份用：保留「此工作流原先要求签名」的非秘密标记，剥离 token 与
    /// secretRef/旧密钥到期时间，并始终关闭监听。
    static func sanitizedForExport(_ workflow: Workflow) -> Workflow {
        var copy = workflow
        guard var webhook = copy.webhook else { return copy }
        let wasSigned = webhook.signingEnabled == true
        let requestedTimestamp = webhook.requireTimestamp
        webhook.token = ""
        webhook.enabled = false
        webhook.secretRef = nil
        webhook.previousSecretExpiresAt = nil
        webhook.signingEnabled = wasSigned ? true : nil
        webhook.requireTimestamp = wasSigned ? requestedTimestamp : nil
        copy.webhook = webhook
        return copy
    }

    /// 导入/备份恢复/复制用：一律关闭监听、重新生成本机 token，剥离 secretRef
    /// 与旧密钥到期时间，保留非秘密签名标记，避免悬空引用或跨机共享密钥引用。
    static func sanitizedForImport(_ workflow: Workflow) -> Workflow {
        var copy = workflow
        guard var webhook = copy.webhook else { return copy }
        let wasSigned = webhook.signingEnabled == true
        let requestedTimestamp = webhook.requireTimestamp
        webhook.token = WorkflowWebhookCore.newToken()
        webhook.enabled = false
        webhook.secretRef = nil
        webhook.previousSecretExpiresAt = nil
        webhook.signingEnabled = wasSigned ? true : nil
        webhook.requireTimestamp = wasSigned ? requestedTimestamp : nil
        copy.webhook = webhook
        return copy
    }

    static func duplicateCopy(of workflow: Workflow, name: String,
                              now: Date = Date()) -> Workflow {
        let sanitized = sanitizedForImport(workflow)
        return Workflow(id: UUID(), name: name, host: workflow.host,
                        startURL: workflow.startURL, createdAt: now, updatedAt: now,
                        steps: workflow.steps, offerOnVisit: workflow.offerOnVisit,
                        profileID: workflow.profileID, containerID: workflow.containerID,
                        inputs: workflow.inputs, webhook: sanitized.webhook)
    }

    /// 复制示例：只含环境变量占位符，不含真实 URL token/密钥/签名。
    static func sampleScript(signingEnabled: Bool, requireTimestamp: Bool) -> String {
        let body = #"{"limit":"30"}"#
        if !signingEnabled {
            return """
            URL="$DESIRE_WORKFLOW_URL"
            curl -sS -X POST "$URL" \\
              -H 'Content-Type: application/json' \\
              --data-binary '\(body)'
            """
        }
        if requireTimestamp {
            return """
            URL="$DESIRE_WORKFLOW_URL"
            SECRET="$DESIRE_WORKFLOW_SECRET"
            BODY='\(body)'
            TS=$(date +%s)
            SIG=$(printf '%s.%s' "$TS" "$BODY" | openssl dgst -sha256 -hmac "$SECRET" | sed 's/^.* //')
            curl -sS -X POST "$URL" \\
              -H 'Content-Type: application/json' \\
              -H "X-Desire-Timestamp: $TS" \\
              -H "X-Desire-Signature-256: sha256=$SIG" \\
              --data-binary "$BODY"
            """
        }
        return """
        URL="$DESIRE_WORKFLOW_URL"
        SECRET="$DESIRE_WORKFLOW_SECRET"
        BODY='\(body)'
        SIG=$(printf '%s' "$BODY" | openssl dgst -sha256 -hmac "$SECRET" | sed 's/^.* //')
        curl -sS -X POST "$URL" \\
          -H 'Content-Type: application/json' \\
          -H "X-Desire-Signature-256: sha256=$SIG" \\
          --data-binary "$BODY"
        """
    }
}
