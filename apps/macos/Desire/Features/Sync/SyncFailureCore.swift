import Foundation

/// 同步失败的结构化分类与下一步建议（v0.9.34 B-05，Foundation-only 进 harness）。
/// 只做无副作用事实映射：不触发网络、不读写 Store、不解析本地化文案。
nonisolated enum SyncFailureCore {
    enum Stage: String, Codable, CaseIterable, Sendable {
        case push, pull, auth, decrypt
    }

    /// 稳定失败类别（桥/UI/测试共用；rawValue 为 kebab-case）。
    enum FailureKind: String, Codable, CaseIterable, Sendable {
        case offline
        case timeout
        case auth
        case rateLimited = "rate-limited"
        case serverTransient = "server-transient"
        case rejected
        case schema
        case decrypt
        case serverUpdateRequired = "server-update-required"
        case conflict
        case legacyUnknown = "legacy-unknown"
    }

    enum Action: String, Codable, CaseIterable, Sendable {
        case retry
        case signIn = "sign-in"
        case reauthorize
        case updateServer = "update-server"
        case resolveConflict = "resolve-conflict"
        case checkConnection = "check-connection"
        case wait
        case none
    }

    enum RetryRejection: String, Codable, Equatable, Sendable {
        case notSignedIn = "not-signed-in"
        case domainDisabled = "domain-disabled"
        case syncBusy = "sync-busy"
        case retryNotApplicable = "retry-not-applicable"
    }

    struct Input: Equatable, Sendable {
        var stage: Stage = .push
        var httpStatus: Int?
        var serverCode: String?
        var urlErrorCode: Int?
        var isDecodingFailure: Bool = false
        var isVaultUnreadable: Bool = false
        var isServerUpdateRequired: Bool = false
        var isConflict: Bool = false
        var isSessionExpired: Bool = false

        init(stage: Stage = .push, httpStatus: Int? = nil, serverCode: String? = nil,
             urlErrorCode: Int? = nil, isDecodingFailure: Bool = false,
             isVaultUnreadable: Bool = false, isServerUpdateRequired: Bool = false,
             isConflict: Bool = false, isSessionExpired: Bool = false) {
            self.stage = stage
            self.httpStatus = httpStatus
            self.serverCode = serverCode
            self.urlErrorCode = urlErrorCode
            self.isDecodingFailure = isDecodingFailure
            self.isVaultUnreadable = isVaultUnreadable
            self.isServerUpdateRequired = isServerUpdateRequired
            self.isConflict = isConflict
            self.isSessionExpired = isSessionExpired
        }
    }

    struct Classification: Equatable, Sendable {
        var kind: FailureKind
        var autoRetry: Bool
        var action: Action
        /// 手动“立即重试”是否适用（auth/decrypt/update/schema/conflict 给出专属动作，不用盲重试）。
        var canRetryNow: Bool
    }

    static func classify(_ input: Input) -> Classification {
        // 1. 密钥不可用/解密失败优先：这不是网络问题，重试不会变好。
        if input.isVaultUnreadable || input.stage == .decrypt {
            return Classification(kind: .decrypt, autoRetry: false,
                                  action: .reauthorize, canRetryNow: false)
        }
        // 2. 401/会话失效（既有刷新+单次重试后仍失败）：必须重新登录。
        if input.isSessionExpired || input.httpStatus == 401 || input.stage == .auth {
            return Classification(kind: .auth, autoRetry: false,
                                  action: .signIn, canRetryNow: false)
        }
        if input.isConflict {
            return Classification(kind: .conflict, autoRetry: false,
                                  action: .resolveConflict, canRetryNow: false)
        }
        if input.isServerUpdateRequired {
            return Classification(kind: .serverUpdateRequired, autoRetry: false,
                                  action: .updateServer, canRetryNow: false)
        }
        if input.isDecodingFailure {
            return Classification(kind: .schema, autoRetry: false,
                                  action: .updateServer, canRetryNow: false)
        }

        // 3. 传输层事实（URLError）。
        if let raw = input.urlErrorCode {
            let code = URLError.Code(rawValue: raw)
            switch code {
            case .notConnectedToInternet, .networkConnectionLost,
                 .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
                 .dataNotAllowed, .internationalRoamingOff, .callIsActive:
                return Classification(kind: .offline, autoRetry: true,
                                      action: .checkConnection, canRetryNow: true)
            case .timedOut:
                return Classification(kind: .timeout, autoRetry: true,
                                      action: .retry, canRetryNow: true)
            default:
                break
            }
        }

        // 4. HTTP 状态（信封 code 非 0 时也带 status）。
        if let status = input.httpStatus {
            if status == 408 || status == 504 {
                return Classification(kind: .timeout, autoRetry: true,
                                      action: .retry, canRetryNow: true)
            }
            if status == 429 {
                return Classification(kind: .rateLimited, autoRetry: true,
                                      action: .wait, canRetryNow: true)
            }
            if (500...599).contains(status) {
                return Classification(kind: .serverTransient, autoRetry: true,
                                      action: .retry, canRetryNow: true)
            }
            if (400...499).contains(status) {
                return Classification(kind: .rejected, autoRetry: false,
                                      action: .retry, canRetryNow: true)
            }
        }

        return Classification(kind: .legacyUnknown, autoRetry: false,
                              action: .retry, canRetryNow: true)
    }

    /// 手动逐域重试前的纯规则（Store 负责实际执行）。
    static func retryRejection(signedIn: Bool, enabled: Bool, syncing: Bool,
                               failure: SyncFailureRecord?, isDirty: Bool,
                               pendingDeletes: Int) -> RetryRejection? {
        if !signedIn { return .notSignedIn }
        if !enabled { return .domainDisabled }
        if syncing { return .syncBusy }
        if let failure {
            if !failure.canRetryNow { return .retryNotApplicable }
            return nil
        }
        if isDirty || pendingDeletes > 0 { return nil }
        return .retryNotApplicable
    }

    static func retryableAction(_ action: Action) -> Bool {
        action == .retry || action == .checkConnection
    }

    /// 旧文案兼容：只做保守映射（新代码不依赖字符串分类，仅用于历史/桥展示）。
    static func legacyKind(from message: String) -> FailureKind {
        let lower = message.lowercased()
        if lower.contains("server update required") { return .serverUpdateRequired }
        if lower.contains("session expired") { return .auth }
        if lower.contains("timed out") || lower.contains("timeout") { return .timeout }
        if lower.contains("offline") || lower.contains("not connected") { return .offline }
        if lower.contains("key") && lower.contains("missing") { return .decrypt }
        return .legacyUnknown
    }
}

/// 单域失败记录（内存态；存储/桥都只带结构化字段，不带请求秘密）。
nonisolated struct SyncFailureRecord: Equatable, Sendable {
    var kind: SyncFailureCore.FailureKind
    var rawMessage: String
    var at: Date
    var retryable: Bool
    var canRetryNow: Bool
    var action: SyncFailureCore.Action
    var attempts: Int
    var nextRetryAt: Date?
    var pendingDirty: Bool
    var pendingDeletes: Int

    func bridgeJSON() -> [String: Any] {
        [
            "kind": kind.rawValue,
            "message": rawMessage,
            "at": at.timeIntervalSince1970,
            "retryable": retryable,
            "canRetry": canRetryNow,
            "action": action.rawValue,
            "attempts": attempts,
            "nextRetryAt": nextRetryAt.map { $0.timeIntervalSince1970 as Any } ?? NSNull(),
            "pendingDirty": pendingDirty,
            "pendingDeletes": pendingDeletes,
        ]
    }

    func withPending(dirty: Bool, deletes: Int) -> SyncFailureRecord {
        var copy = self
        copy.pendingDirty = dirty
        copy.pendingDeletes = deletes
        return copy
    }

    func withNextRetry(_ date: Date?) -> SyncFailureRecord {
        var copy = self
        copy.nextRetryAt = date
        return copy
    }
}
