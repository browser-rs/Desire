import Foundation

/// `sendEmail` 工具执行（v0.9.12 ②-1）：参数已由审批闸门确认，这里只做
/// 最终校验并调用 Mail.app；不重试、不打开草稿、不提供 SMTP。
extension BrowserToolProvider {
    func sendEmailTool(args: [String: Any]) async -> String {
        let to = (args["to"] as? String) ?? ""
        let cc = (args["cc"] as? String) ?? ""
        let bcc = (args["bcc"] as? String) ?? ""
        let subject = (args["subject"] as? String) ?? ""
        let body = (args["body"] as? String) ?? ""
        var attachmentPaths: [String] = []
        if let list = args["attachments"] as? [String] {
            attachmentPaths = list
        } else if let raw = args["attachments"] as? String, !raw.isEmpty {
            attachmentPaths = raw.split(separator: ",").map(String.init)
        }
        var attachments: [ComposeEmailCore.Attachment] = []
        for rawPath in attachmentPaths {
            let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            switch AgentWorkspace.shared.resolve(trimmed, write: false) {
            case .denied(let reason):
                return Self.fail(reason)
            case .granted(let fileURL):
                let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                attachments.append(ComposeEmailCore.Attachment(
                    path: fileURL.path,
                    exists: FileManager.default.fileExists(atPath: fileURL.path),
                    isDirectory: values?.isDirectory == true,
                    sizeBytes: values?.fileSize ?? 0))
            }
        }
        do {
            let plan = try ComposeEmailCore.plan(
                to: to, cc: cc, bcc: bcc, subject: subject, body: body,
                attachments: attachments)
            guard !plan.draft.to.isEmpty else {
                return Self.fail("sendEmail needs at least one To recipient; use composeEmail to open an empty draft.")
            }
            if args["dryRun"] as? Bool == true {
                return "sendEmail preview: \(plan.draft.to.count) recipient(s), \(plan.draft.attachments.count) attachment(s), subject \(plan.draft.subject.prefix(120)). Nothing was sent."
            }
            guard MailBridge.isDefaultMailApp() else {
                return Self.fail("Mail.app is not the default mail client. Use composeEmail to open a draft in your current mail app; Desire does not store SMTP credentials or pretend to send.")
            }
            _ = try await MailBridge.send(plan.draft)
            return "Sent 1 email to \(plan.draft.to.joined(separator: ", ")) — subject: \(plan.draft.subject.prefix(120))."
        } catch {
            return Self.fail("sendEmail failed: \(error.localizedDescription). Nothing was retried; check Mail's Sent folder before trying again.")
        }
    }
}
