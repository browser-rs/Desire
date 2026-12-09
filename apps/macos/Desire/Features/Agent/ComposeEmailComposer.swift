import AppKit
import Foundation

/// 打开系统邮件撰写窗口（v0.9.7 件 ④-1）。三条路径，按可靠性排序：
/// 1. 默认客户端是 Mail.app → `MailBridge`（AppleScript 建可见草稿，收件人/
///    抄送/密送/主题/正文/附件都能预填）；
/// 2. 无附件 → `mailto:`（系统按默认客户端打开，字段最完整）；
/// 3. 有附件且默认不是 Mail → `NSSharingService(.composeEmail)`（正文 + 附件；
///    有 Cc/Bcc 时退回 mailto 并提示手动附件，避免把抄送静默塞进收件人）。
///
/// **任何路径都不发送**；返回文本明确让用户检查后自己点发送。
@MainActor
enum ComposeEmailComposer {
    struct Result {
        var composerOpened: Bool
        var method: String
        var note: String
        var warnings: [String]
    }

    static func open(_ plan: ComposeEmailCore.Plan, dryRun: Bool) async -> Result {
        if dryRun {
            return Result(
                composerOpened: false, method: "preview",
                note: "Dry run — no mail app opened. mailto: \(plan.mailtoURL)",
                warnings: plan.warnings)
        }
        let mailtoURL = URL(string: plan.mailtoURL)
        let defaultApp = mailtoURL.flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
        let defaultIsMail = defaultApp?.lastPathComponent == "Mail.app"
            || Bundle(url: defaultApp ?? URL(fileURLWithPath: "/"))?.bundleIdentifier == "com.apple.mail"

        var notes: [String] = []
        if defaultIsMail {
            do {
                try await MailBridge.compose(plan.draft)
                return Result(
                    composerOpened: true, method: "mail",
                    note: "Opened a draft in Mail with \(plan.draft.attachments.count) attachment(s). Review it and press Send — nothing is sent automatically.",
                    warnings: plan.warnings)
            } catch {
                notes.append(error.localizedDescription)
            }
        }

        let attachmentCount = plan.draft.attachments.count
        if let service = NSSharingService(named: .composeEmail),
           attachmentCount > 0,
           plan.draft.cc.isEmpty, plan.draft.bcc.isEmpty {
            service.recipients = plan.draft.to
            service.subject = plan.draft.subject
            var items: [Any] = [plan.draft.body]
            items += plan.draft.attachments.map { URL(fileURLWithPath: $0) }
            if service.canPerform(withItems: items) {
                service.perform(withItems: items)
                return Result(
                    composerOpened: true, method: "sharing-service",
                    note: "Opened the system compose window with the body and \(attachmentCount) attachment(s). Review recipients and press Send — nothing is sent automatically.",
                    warnings: plan.warnings)
            }
            notes.append("The system compose service declined the attachments.")
        }

        if let mailtoURL, NSWorkspace.shared.open(mailtoURL) {
            var warning = plan.warnings
            if attachmentCount > 0 {
                warning.append("Attachments were not added by the mailto fallback — attach them manually.")
            }
            return Result(
                composerOpened: true, method: "mailto",
                note: "Opened your default mail app with the draft. Review it and press Send — nothing is sent automatically.",
                warnings: warning)
        }

        notes.append("No default mail app could be opened.")
        let detail = notes.joined(separator: " ")
        return Result(
            composerOpened: false, method: "none",
            note: "Couldn't open a mail composer. \(detail) You can copy this link into a browser or mail app: \(plan.mailtoURL)",
            warnings: plan.warnings)
    }
}
