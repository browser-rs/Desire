import Foundation

/// 审批决定解释（v0.9.31 A-01，Foundation-only，进 harness）。
///
/// 只保存真实 gate 分支产生的原因码与策略上下文；UI/桥只读展示，不重算策略。
nonisolated enum ApprovalDecisionCore {
    enum Outcome: String, Codable, Equatable, Sendable {
        case allowed
        case denied
        case needsConfirmation = "needs-confirmation"
    }

    enum ReasonCode: String, Codable, CaseIterable, Equatable, Sendable {
        case hookDenied = "hook-denied"
        case injectionTaint = "injection-taint"
        case crossTurnTaint = "cross-turn-taint"
        case purchaseGuard = "purchase-guard"
        case destructiveGuard = "destructive-guard"
        case fullAccess = "full-access"
        case readOnly = "read-only"
        case sitePolicyAllow = "site-policy-allow"
        case sitePolicyDeny = "site-policy-deny"
        case globalPolicyAllow = "global-policy-allow"
        case globalPolicyDeny = "global-policy-deny"
        case forceConfirm = "force-confirm"
        case siteAutoOperate = "site-auto-operate"
        case autoEdit = "auto-edit"
        case guardReviewFlagged = "guard-review-flagged"
        case recoveredApproval = "recovered-approval"
        case recoveredDenial = "recovered-denial"
        case batchApproval = "batch-approval"
        case binaryAllowlist = "binary-allowlist"
        case whitelist
        case dppSiteAllow = "dpp-site-allow"
        case dppSiteDeny = "dpp-site-deny"
        case dangerousRisk = "dangerous-risk"
        case defaultAsk = "default-ask"

        var order: Int {
            switch self {
            case .hookDenied: return 0
            case .injectionTaint: return 1
            case .crossTurnTaint: return 2
            case .purchaseGuard: return 3
            case .destructiveGuard: return 4
            case .sitePolicyAllow: return 5
            case .globalPolicyAllow: return 6
            case .dppSiteAllow: return 7
            case .forceConfirm: return 8
            case .dangerousRisk: return 9
            case .sitePolicyDeny: return 10
            case .globalPolicyDeny: return 11
            case .dppSiteDeny: return 12
            case .recoveredDenial: return 13
            case .recoveredApproval: return 14
            case .batchApproval: return 15
            case .siteAutoOperate: return 16
            case .autoEdit: return 17
            case .guardReviewFlagged: return 18
            case .binaryAllowlist: return 19
            case .whitelist: return 20
            case .fullAccess: return 21
            case .readOnly: return 22
            case .defaultAsk: return 23
            }
        }
    }

    struct Explanation: Codable, Equatable, Sendable {
        var outcome: Outcome
        var reasonCodes: [ReasonCode]
        var effectiveMode: String?
        var policyScope: String?
        var policyDecision: String?

        init(outcome: Outcome, reasonCodes: [ReasonCode],
             effectiveMode: String? = nil,
             policyScope: String? = nil,
             policyDecision: String? = nil) {
            self.outcome = outcome
            // 去重并按固定展示顺序排序，snapshot/历史/UI 一致。
            let unique = Array(Set(reasonCodes))
            self.reasonCodes = unique.sorted { $0.order < $1.order }
            self.effectiveMode = effectiveMode
            self.policyScope = policyScope
            self.policyDecision = policyDecision
        }

        private enum CodingKeys: String, CodingKey {
            case outcome, reasonCodes, effectiveMode, policyScope, policyDecision
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            outcome = (try? c.decode(Outcome.self, forKey: .outcome)) ?? .needsConfirmation
            let rawReasons = (try? c.decode([String].self, forKey: .reasonCodes)) ?? []
            reasonCodes = rawReasons.compactMap(ReasonCode.init(rawValue:))
                .sorted { $0.order < $1.order }
            effectiveMode = try c.decodeIfPresent(String.self, forKey: .effectiveMode)
            policyScope = try c.decodeIfPresent(String.self, forKey: .policyScope)
            policyDecision = try c.decodeIfPresent(String.self, forKey: .policyDecision)
        }
    }

    /// 由调用方传入真实 resolver 观察到的上下文与本次分支原因码。
    static func make(outcome: Outcome, reasons: [ReasonCode],
                     effectiveMode: String?,
                     policyScope: String?,
                     policyDecision: String?) -> Explanation {
        Explanation(outcome: outcome, reasonCodes: reasons,
                    effectiveMode: effectiveMode,
                    policyScope: policyScope,
                    policyDecision: policyDecision)
    }

    /// 规则归属：site 名站规则、global 全局规则、nil 无规则。
    static func scope(for rule: ApprovalPolicy?) -> String? {
        guard let rule else { return nil }
        return rule.host != nil ? "site" : "global"
    }
}
