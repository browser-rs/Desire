import Foundation

/// DPP 适配器健康分类（v0.9.33 F-03，Foundation-only 进 harness）。
/// 只有 site-layout（真实抽取未命中/结构变化）计入连续失败与自动停用；
/// login-required / page-error 只记录原因，不改 3/8 阈值、不误停用。
nonisolated enum DPPAdapterHealthCore {
    enum FailureKind: String, Codable, CaseIterable, Sendable {
        case siteLayout = "site-layout"
        case loginRequired = "login-required"
        case pageError = "page-error"
        case legacyUnknown = "legacy-unknown"
    }

    enum Guidance: String, Codable, Sendable {
        case checkSiteChanges = "check-site-changes"
        case signInThenRetry = "sign-in-then-retry"
        case reloadOrCheckConnection = "reload-or-check-connection"
        case verifyThenReenable = "verify-then-reenable"
        case reenableToRetry = "re-enable-to-retry"
    }

    enum Outcome: Equatable, Sendable {
        case success
        case failure(FailureKind)
    }

    struct Detail: Equatable, Sendable {
        var status: String
        var reason: String
        var guidance: String
        var consecutiveFailures: Int
        var autoDisabled: Bool
        var autoDisabledAt: Date?
        var failureKinds: [String: Int]
        var totalFailures: Int
        var totalSuccess: Int
    }

    static let softThreshold = 3
    static let hardThreshold = 8

    static func classify(itemsCount: Int, explicitEmpty: Bool, loginWall: Bool,
                         executionFailed: Bool) -> Outcome {
        if itemsCount > 0 || explicitEmpty { return .success }
        if loginWall { return .failure(.loginRequired) }
        if executionFailed { return .failure(.pageError) }
        return .failure(.siteLayout)
    }

    static func shouldCountTowardAutoDisable(_ kind: FailureKind) -> Bool {
        kind == .siteLayout
    }

    static func status(consecutiveFailures: Int, autoDisabled: Bool) -> String {
        if autoDisabled { return "autoDisabled" }
        if consecutiveFailures >= softThreshold { return "suspect" }
        return "ok"
    }

    static func guidance(for kind: FailureKind, status: String) -> Guidance {
        switch kind {
        case .siteLayout:
            return status == "autoDisabled" ? .verifyThenReenable : .checkSiteChanges
        case .loginRequired:
            return .signInThenRetry
        case .pageError:
            return .reloadOrCheckConnection
        case .legacyUnknown:
            return .reenableToRetry
        }
    }

    static func nextConsecutive(_ current: Int, kind: FailureKind) -> Int {
        shouldCountTowardAutoDisable(kind) ? current + 1 : current
    }
}
