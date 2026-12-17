import SwiftUI

nonisolated enum DPPAdapterHealthText {
    static func reason(_ detail: DPPAdapterHealthCore.Detail) -> String {
        switch detail.reason {
        case DPPAdapterHealthCore.FailureKind.siteLayout.rawValue:
            return String(localized: "Site layout changed (selector miss)")
        case DPPAdapterHealthCore.FailureKind.loginRequired.rawValue:
            return String(localized: "Sign in required on the site")
        case DPPAdapterHealthCore.FailureKind.pageError.rawValue:
            return String(localized: "Page error or execution failed")
        default:
            return String(localized: "Legacy failure (reason not recorded)")
        }
    }

    static func guidance(_ detail: DPPAdapterHealthCore.Detail) -> String {
        switch detail.guidance {
        case DPPAdapterHealthCore.Guidance.checkSiteChanges.rawValue:
            return String(localized: "Check the site structure or update the adapter.")
        case DPPAdapterHealthCore.Guidance.signInThenRetry.rawValue:
            return String(localized: "Sign in on the site and retry.")
        case DPPAdapterHealthCore.Guidance.reloadOrCheckConnection.rawValue:
            return String(localized: "Reload the page or check the connection.")
        case DPPAdapterHealthCore.Guidance.verifyThenReenable.rawValue:
            return String(localized: "Verify on a matching tab, then re-enable.")
        case DPPAdapterHealthCore.Guidance.reenableToRetry.rawValue:
            return String(localized: "Re-enable to give it another try.")
        default:
            return ""
        }
    }

    static func summary(_ detail: DPPAdapterHealthCore.Detail) -> String {
        guard detail.status != "ok", !detail.reason.isEmpty else { return "" }
        let state: String
        switch detail.status {
        case "autoDisabled": state = String(localized: "Auto-disabled")
        case "suspect": state = String(localized: "Suspect")
        default: state = detail.status
        }
        return "\(state) · \(reason(detail))"
    }
}

/// 适配器健康原因与恢复指引徽标（v0.9.33 F-03）。纯渲染，设置行与快照共用。
struct DPPAdapterHealthBadge: View {
    let detail: DPPAdapterHealthCore.Detail

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: detail.autoDisabled ? "xmark.octagon.fill"
                      : (detail.status == "suspect" ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"))
                    .font(.system(size: 10))
                    .foregroundStyle(detail.autoDisabled ? .red
                                     : (detail.status == "suspect" ? .orange : .green))
                Text(DPPAdapterHealthText.summary(detail))
                    .font(.system(size: 10.5, weight: .medium))
            }
            if !detail.guidance.isEmpty {
                Text(DPPAdapterHealthText.guidance(detail))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dpp.health.badge")
    }
}
