import Foundation

/// 运营账号执行上下文的纯规则（v0.9.35 A-07，Foundation-only 进 harness）。
/// 运营动作必须显式选择账号；公共只读扫描走非持久 ephemeral 上下文；
/// 任何缺失/停用/改绑/跨源/容器不可用都必须 fail-closed，不回落默认存储。
nonisolated enum AccountExecutionContextCore {
    enum Mode: String, Codable, Equatable, Sendable {
        case account
        case ephemeralPublic
    }

    enum Failure: String, Error, Equatable, Sendable {
        case accountContextRequired = "account-context-required"
        case accountMissingOrInactive = "account-missing-or-inactive"
        case accountSessionUnbound = "account-session-unbound"
        case accountContainerUnavailable = "account-container-unavailable"
        case accountOriginMismatch = "account-origin-mismatch"
        case accountContextChanged = "account-context-changed"
        case accountContextExpired = "account-context-expired"
        case accountGuestWindow = "account-guest-window"

        var code: String { rawValue }

        var message: String {
            switch self {
            case .accountContextRequired:
                String(localized: "Select an operations account first — this action will not use the default browser session.")
            case .accountMissingOrInactive:
                String(localized: "The selected operations account is missing or paused.")
            case .accountSessionUnbound:
                String(localized: "The operations account has no bound browser session. Configure it in Operations first.")
            case .accountContainerUnavailable:
                String(localized: "The account's isolated browser container is unavailable.")
            case .accountOriginMismatch:
                String(localized: "The page origin does not match the account's bound site.")
            case .accountContextChanged:
                String(localized: "The account or session changed while the page was loading. Re-check the account context.")
            case .accountContextExpired:
                String(localized: "The operations account context expired. Re-check the account context.")
            case .accountGuestWindow:
                String(localized: "Operations account sessions cannot run in a guest window.")
            }
        }
    }

    /// 不含 Cookie/密码/容器 UUID 对外暴露的上下文摘要。containerID 只留在
    /// 本地服务层用于开标签；桥/模型回执只有绑定哈希前缀。
    struct Context: Codable, Equatable, Sendable {
        var accountID: UUID?
        var platform: String
        var origin: String
        /// Device-local container UUID; never included in bridge/model receipts.
        var containerID: UUID?
        var bindingHash: String
        var accountRevision: Double
        var mode: Mode
        var observedAt: Date

        var bindingHashPrefix: String { String(bindingHash.prefix(12)) }
        var allowsAccountWrite: Bool { mode == .account && accountID != nil }

        var bridgeJSON: [String: Any] {
            [
                "mode": mode.rawValue,
                "accountID": accountID?.uuidString as Any? ?? NSNull(),
                "platform": platform,
                "origin": origin,
                "bindingHash": bindingHashPrefix,
                "accountRevision": accountRevision,
                "observedAt": observedAt.timeIntervalSince1970,
            ]
        }

        var modelReceipt: [String: Any] {
            [
                "contextMode": mode.rawValue,
                "accountID": accountID?.uuidString ?? "",
                "platform": platform,
                "origin": origin,
                "bindingHash": bindingHashPrefix,
                "observedAt": observedAt.timeIntervalSince1970,
            ]
        }
    }

    static func bindingHash(_ session: PromotionAccountSession) -> String {
        PromotionPublicationCore.bindingHash(session)
    }

    /// 紧凑收据文本：只有 mode/accountID/platform/origin/binding 前缀/时间。
    static func receipt(mode: String, accountID: String, platform: String,
                        origin: String, bindingHashPrefix: String,
                        observedAt: Date) -> String {
        let row: [String: Any] = [
            "mode": mode,
            "accountID": accountID,
            "platform": platform,
            "origin": origin,
            "bindingHash": bindingHashPrefix,
            "observedAt": observedAt.timeIntervalSince1970,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    static func ephemeral(now: Date = Date()) -> Context {
        Context(accountID: nil, platform: "", origin: "ephemeral://public", containerID: nil,
                bindingHash: "", accountRevision: 0, mode: .ephemeralPublic, observedAt: now)
    }

    /// 解析账号上下文：账号启用 + 本机绑定存在 + 容器存在 + 目标同源。
    /// 账号缺失/停用与未绑定各自返回明确码，绝不回退到默认账号/窗口。
    static func resolve(account: PromotionAccount?,
                        session: PromotionAccountSession?,
                        containerAvailable: Bool,
                        targetURL: String,
                        guestWindow: Bool = false,
                        now: Date = Date()) -> Result<Context, Failure> {
        if guestWindow { return .failure(.accountGuestWindow) }
        guard let account else { return .failure(.accountMissingOrInactive) }
        guard account.isActive else { return .failure(.accountMissingOrInactive) }
        guard let session, session.accountID == account.id else { return .failure(.accountSessionUnbound) }
        guard containerAvailable else { return .failure(.accountContainerUnavailable) }
        guard let sessionOrigin = PromotionSessionCore.origin(session.composerURL),
              PromotionSessionCore.origin(targetURL) == sessionOrigin else {
            return .failure(.accountOriginMismatch)
        }
        let context = Context(accountID: account.id, platform: account.platform,
                              origin: sessionOrigin, containerID: session.containerID,
                              bindingHash: bindingHash(session),
                              accountRevision: account.effectiveUpdatedAt.timeIntervalSince1970,
                              mode: .account, observedAt: now)
        return .success(context)
    }

    /// await 之后再次核对：账号/绑定/容器/页面 origin 仍与开始时一致。
    static func validate(_ context: Context,
                         account: PromotionAccount?,
                         session: PromotionAccountSession?,
                         containerAvailable: Bool,
                         currentURL: String?,
                         guestWindow: Bool = false) -> Failure? {
        if guestWindow { return .accountGuestWindow }
        guard context.mode == .account else { return nil }
        guard let contextAccountID = context.accountID else { return .accountContextRequired }
        guard let account, account.id == contextAccountID else { return .accountContextChanged }
        guard account.platform == context.platform else { return .accountContextChanged }
        guard account.isActive else { return .accountMissingOrInactive }
        guard let session, session.accountID == contextAccountID else { return .accountSessionUnbound }
        guard containerAvailable else { return .accountContainerUnavailable }
        guard session.containerID == context.containerID else { return .accountContextChanged }
        guard bindingHash(session) == context.bindingHash else { return .accountContextChanged }
        guard account.effectiveUpdatedAt.timeIntervalSince1970 == context.accountRevision else {
            return .accountContextChanged
        }
        guard let currentURL, !currentURL.isEmpty else { return .accountOriginMismatch }
        guard PromotionSessionCore.origin(currentURL) == context.origin else {
            return .accountOriginMismatch
        }
        return nil
    }
}
