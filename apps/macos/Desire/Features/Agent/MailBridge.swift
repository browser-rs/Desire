import AppKit
import Dispatch
import Foundation

/// Mail.app 草稿桥（v0.9.7 件 ④-1）：用 AppleScript 在 Mail 里建一封**可见的
/// 草稿**（收件人/抄送/密送/主题/正文/附件），绝不调用 send。
///
/// 权限纪律与 NotesBridge 相同：Hardened Runtime 走
/// `com.apple.security.automation.apple-events` entitlement；TCC「自动化」授权
/// 第一次真调用才弹（懒请求），osascript 带 30 秒超时——弹窗悬置不能让 Agent
/// 回合卡死。失败按 stderr 归类（-1743 = 未授权，-1728 = Mail 不可用）。
@MainActor
enum MailBridge {
    enum MailError: LocalizedError {
        case scriptFailed(String)
        case notAuthorized
        case mailUnavailable
        case timedOut

        var errorDescription: String? {
            switch self {
            case .scriptFailed(let message): message
            case .notAuthorized:
                "Automation permission for Mail is not granted. A \"Desire wants to control Mail\" prompt may be waiting — approve it, then retry."
            case .mailUnavailable:
                "Mail.app is not available. Set a default mail app in System Settings, or use the mailto fallback."
            case .timedOut:
                "Mail did not respond within 30s (permission prompt still open?). Approve it and retry."
            }
        }
    }

    /// AppleScript 字符串字面量转义（换行转 \n，AppleScript 支持该转义）。
    private static func lit(_ s: String) -> String {
        "\"" + s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "") + "\""
    }

    static func runScript(_ script: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            let out = Pipe()
            let err = Pipe()
            process.standardOutput = out
            process.standardError = err
            let killer = DispatchWorkItem {
                if process.isRunning { process.terminate() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: killer)
            process.terminationHandler = { finished in
                killer.cancel()
                let outStr = String(data: out.fileHandleForReading.readDataToEndOfFile(),
                                    encoding: .utf8) ?? ""
                let errStr = String(data: err.fileHandleForReading.readDataToEndOfFile(),
                                    encoding: .utf8) ?? ""
                if finished.terminationReason == .uncaughtSignal {
                    continuation.resume(throwing: MailError.timedOut)
                    return
                }
                guard finished.terminationStatus == 0 else {
                    let trimmed = errStr.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.contains("-1743") || trimmed.contains("Not authorized")
                        || trimmed.contains("not allowed") || trimmed.contains("不允许") {
                        continuation.resume(throwing: MailError.notAuthorized)
                    } else if trimmed.contains("-1728") || trimmed.contains("Can’t get application")
                        || trimmed.contains("Can't get application") {
                        continuation.resume(throwing: MailError.mailUnavailable)
                    } else {
                        continuation.resume(throwing: MailError.scriptFailed(
                            trimmed.isEmpty ? "osascript failed" : trimmed))
                    }
                    return
                }
                continuation.resume(returning: outStr.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: MailError.scriptFailed(error.localizedDescription))
            }
        }
    }

    /// 默认邮件客户端是否 Mail.app。`sendEmail` 只在这条路径上工作；
    /// 其他客户端没有可靠的“发送并返回结果”接口，明确失败而不是假装发送。
    static func isDefaultMailApp() -> Bool {
        guard let mailto = URL(string: "mailto:"),
              let app = NSWorkspace.shared.urlForApplication(toOpen: mailto) else {
            return false
        }
        return app.lastPathComponent == "Mail.app"
            || Bundle(url: app)?.bundleIdentifier == "com.apple.mail"
    }

    /// 建可见草稿（不发送）。附件路径按 AppleScript `POSIX file` 传。
    @discardableResult
    static func compose(_ draft: ComposeEmailCore.Draft) async throws -> String {
        _ = try await runScript(outgoingScript(draft, visible: true, send: false))
        return "mail"
    }

    /// 发送（v0.9.12）。**只能由 sendEmail 的显式确认路径调用**；不打开草稿、
    /// 不重试。Mail.app 的 TCC 自动化提示/超时仍按 runScript 的错误归类。
    static func send(_ draft: ComposeEmailCore.Draft) async throws -> String {
        guard isDefaultMailApp() else {
            throw MailError.mailUnavailable
        }
        _ = try await runScript(outgoingScript(draft, visible: false, send: true))
        return "sent"
    }

    private static func outgoingScript(_ draft: ComposeEmailCore.Draft,
                                       visible: Bool, send: Bool) -> String {
        var recipientLines: [String] = []
        for address in draft.to {
            recipientLines.append(
                "make new to recipient at end of to recipients with properties {address:\(lit(address))}")
        }
        for address in draft.cc {
            recipientLines.append(
                "make new cc recipient at end of cc recipients with properties {address:\(lit(address))}")
        }
        for address in draft.bcc {
            recipientLines.append(
                "make new bcc recipient at end of bcc recipients with properties {address:\(lit(address))}")
        }
        let attachments = draft.attachments.map { path in
            "make new attachment with properties {file name:POSIX file \(lit(path))} at after the last paragraph"
        }
        return """
        tell application "Mail"
            set msg to make new outgoing message with properties {subject:\(lit(draft.subject)), content:\(lit(draft.body)), visible:\(visible ? "true" : "false")}
            tell msg
                \(recipientLines.joined(separator: "\n        "))
                \(attachments.joined(separator: "\n        "))
            end tell
            \(send ? "send msg" : "activate")
            return "ok"
        end tell
        """
    }
}
