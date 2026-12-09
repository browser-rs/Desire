import Foundation

/// Mail 收件箱只读（v0.9.8 件 ②-1）：AppleScript 取最近 N 封的
/// 发件人/主题/未读状态；**不读正文、不发送、不修改**。
///
/// 权限纪律与 MailBridge/NotesBridge 相同：Hardened Runtime 走
/// `com.apple.security.automation.apple-events`；TCC 自动化授权懒请求，
/// 30 秒超时（弹窗悬置不能拖死回合）。读取失败如实返回，不重试、不猜。
@MainActor
enum MailInboxBridge {
    /// 最近 N 封（按 Mail 的收件箱顺序；日期由 Mail 排序，Swift 侧不再猜时区）。
    static func recent(limit: Int = 10) async throws -> [MacContextCore.Mail] {
        let cap = min(max(1, limit), 30)
        let script = """
        tell application "Mail"
            set out to ""
            set total to count of messages of inbox
            set n to total
            if n > \(cap) then set n to \(cap)
            repeat with i from 1 to n
                set m to message i of inbox
                set out to out & (sender of m) & "␟" & (subject of m) & "␟" & (read status of m as string) & "␞"
            end repeat
            return out
        end tell
        """
        let raw = try await MailBridge.runScript(script)
        return raw.split(separator: "␞").compactMap { record -> MacContextCore.Mail? in
            let parts = record.split(separator: "␟", omittingEmptySubsequences: false)
                .map(String.init)
            guard parts.count >= 3 else { return nil }
            let sender = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let subject = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !sender.isEmpty || !subject.isEmpty else { return nil }
            let unread = parts[2].lowercased().contains("false")
            return MacContextCore.Mail(sender: sender, subject: subject, unread: unread)
        }
    }
}
