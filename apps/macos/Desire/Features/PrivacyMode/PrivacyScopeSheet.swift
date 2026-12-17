import SwiftUI

/// 隐私作用域矩阵 Sheet（v0.9.32 B-03）：直接渲染 `PrivacyScopeCore.matrix`，
/// 与 `GET /privacy/scope` 同源；只说明实际作用域与生效时机，不夸大网络层保证。
struct PrivacyScopeSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let matrix = PrivacyScopeCore.matrix

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "square.grid.3x3")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Where These Settings Apply"))
                        .font(.system(size: 14, weight: .semibold))
                    Text(String(localized: "See which WebView types use each privacy control and when changes take effect."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("privacy.scope.done")
            }
            ScrollView([.horizontal, .vertical]) {
                VStack(alignment: .leading, spacing: 0) {
                    headerRow
                    Divider()
                    ForEach(Array(PrivacyScopeCore.Control.allCases.enumerated()), id: \.offset) { controlIndex, control in
                        HStack(spacing: 0) {
                            Text(PrivacyScopeText.control(control))
                                .font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 150, alignment: .leading)
                                .padding(.vertical, 6)
                                .padding(.leading, 8)
                            ForEach(Array(PrivacyScopeCore.Target.allCases.enumerated()), id: \.offset) { _, target in
                                let row = matrix.row(control, target)
                                TimingCell(timing: row?.timing ?? .notApplied,
                                           note: row?.note)
                                    .frame(width: 92)
                            }
                        }
                        .background(controlIndex % 2 == 0 ? Color.primary.opacity(0.025) : Color.clear)
                        if controlIndex < PrivacyScopeCore.Control.allCases.count - 1 {
                            Divider()
                        }
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .frame(maxHeight: 320)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(matrix.limitations, id: \.self) { code in
                    Text("• " + PrivacyScopeText.limitation(code))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(String(localized: "Extension pages and offscreen helpers are isolated from browsing privacy controls."))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.03)))
        }
        .padding(16)
        .frame(width: 880, height: 520)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("privacy.scope.matrix")
    }

    private var headerRow: some View {
        HStack(spacing: 0) {
            Text(String(localized: "Control"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 150, alignment: .leading)
                .padding(.vertical, 6)
                .padding(.leading, 8)
            ForEach(Array(PrivacyScopeCore.Target.allCases.enumerated()), id: \.offset) { _, target in
                Text(PrivacyScopeText.target(target))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 92)
            }
        }
        .background(Color.primary.opacity(0.05))
    }
}

private struct TimingCell: View {
    let timing: PrivacyScopeCore.Timing
    let note: String?

    var body: some View {
        Text(PrivacyScopeText.timing(timing))
            .font(.system(size: 9.5, weight: timing == .notApplied ? .regular : .medium))
            .foregroundStyle(timing == .notApplied ? Color.secondary : Color.primary)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .help(note.map(PrivacyScopeText.note) ?? "")
    }
}

nonisolated enum PrivacyScopeText {
    static func target(_ target: PrivacyScopeCore.Target) -> String {
        switch target {
        case .browserTab: return String(localized: "Browser tabs")
        case .incognitoTab: return String(localized: "Incognito tabs")
        case .guestWindow: return String(localized: "Guest windows")
        case .containerTab: return String(localized: "Container tabs")
        case .webApp: return String(localized: "Web Apps")
        case .extensionHost: return String(localized: "Extension hosts")
        case .offscreenHelper: return String(localized: "Offscreen helpers")
        }
    }

    static func control(_ control: PrivacyScopeCore.Control) -> String {
        switch control {
        case .cookiePolicy: return String(localized: "Cookies")
        case .webRTCBlock: return String(localized: "Disable WebRTC")
        case .trackingProtection: return String(localized: "Tracking Protection")
        case .httpsUpgrade: return String(localized: "HTTPS Upgrade / HTTPS-Only")
        case .clearData: return String(localized: "Clear Data")
        }
    }

    static func timing(_ timing: PrivacyScopeCore.Timing) -> String {
        switch timing {
        case .atCreation: return String(localized: "New pages")
        case .newPages: return String(localized: "New pages / reloads")
        case .currentAndNew: return String(localized: "Now + new pages")
        case .notApplied: return String(localized: "Not applied")
        }
    }

    static func limitation(_ code: String) -> String {
        switch code {
        case "third-party-cookies-webkit-default":
            return String(localized: "Third-party cookies are blocked by WebKit by default.")
        case "webrtc-js-level-not-network-kill-switch":
            return String(localized: "Disable WebRTC is a JavaScript-level restriction, not a network kill switch.")
        default:
            return code
        }
    }

    static func note(_ code: String) -> String {
        switch code {
        case "registered-pages": return String(localized: "Registered open tabs update immediately.")
        case "webapp-window-registered": return String(localized: "New app windows use the policy; registered open windows follow cookie changes.")
        case "js-script-at-creation": return String(localized: "Injected when the page view is created; new tabs or windows use the updated setting.")
        case "content-blocker-rules": return String(localized: "Content blocker rules apply to new pages.")
        case "browser-navigation-only": return String(localized: "Applies to browser tab navigations.")
        case "webapp-not-covered": return String(localized: "Web Apps are not covered by this control.")
        case "default-profile-container-stores": return String(localized: "Default, profile and container stores.")
        case "temporary-data-store": return String(localized: "Temporary store; cleared when the window closes.")
        case "isolated-webapp-store": return String(localized: "Isolated Web App store; cleared on removal.")
        case "extension-host-isolated": return String(localized: "Extension pages stay isolated.")
        case "offscreen-helper-isolated": return String(localized: "Offscreen helpers use their own data store.")
        case "extension-storage-separate": return String(localized: "Extension resources and storage are separate.")
        case "helper-temporary-store": return String(localized: "Offscreen helpers use temporary stores.")
        default: return code
        }
    }
}
