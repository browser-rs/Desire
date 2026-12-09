import Foundation

/// `composeEmail` 工具实现（v0.9.7 件 ④-1）：校验 → 打开系统邮件草稿。
/// **不发送**——返回文本明确要求用户在邮件应用里检查后自己点发送。
extension BrowserToolProvider {
    func composeEmailTool(args: [String: Any]) async -> String {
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
            let dryRun = args["dryRun"] as? Bool ?? false
            let result = await ComposeEmailComposer.open(plan, dryRun: dryRun)
            var lines = [
                "composerOpened: \(result.composerOpened)",
                "method: \(result.method)",
                "note: \(result.note)",
            ]
            if !result.warnings.isEmpty {
                lines.append("warnings: " + result.warnings.joined(separator: " "))
            }
            if dryRun || !result.composerOpened {
                lines.append("mailto: \(plan.mailtoURL)")
            }
            return lines.joined(separator: "\n")
        } catch {
            return Self.fail(error.localizedDescription)
        }
    }
}
