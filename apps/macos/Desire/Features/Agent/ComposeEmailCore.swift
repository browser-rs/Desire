import Foundation

/// 系统邮件撰写纯逻辑（v0.9.7 件 ④-1，Foundation-only）。
///
/// Desire 只**打开草稿**，绝不直接发送、不存 SMTP 凭据、不调邮件 API。
/// 这里负责：收件人解析/校验（拒绝头注入）、mailto URL 构造、附件元数据
/// （存在/非目录/总量 ≤25MB）校验。真正的窗口由 `ComposeEmailComposer` 打开。
nonisolated enum ComposeEmailCore {
    static let attachmentLimitBytes = 25 * 1024 * 1024
    static let maxAttachments = 20
    /// 部分邮件客户端会截断超长 mailto（正文走查询串）。
    static let mailtoWarnLength = 1_800

    struct Attachment: Equatable, Sendable {
        var path: String
        var exists: Bool
        var isDirectory: Bool
        var sizeBytes: Int

        init(path: String, exists: Bool = true, isDirectory: Bool = false,
             sizeBytes: Int = 0) {
            self.path = path
            self.exists = exists
            self.isDirectory = isDirectory
            self.sizeBytes = sizeBytes
        }
    }

    struct Draft: Equatable, Sendable {
        var to: [String]
        var cc: [String]
        var bcc: [String]
        var subject: String
        var body: String
        var attachments: [String]
    }

    struct Plan: Equatable, Sendable {
        var draft: Draft
        var mailtoURL: String
        var warnings: [String]
    }

    /// 解析并校验一个草稿。`body` 必须非空；`to` 可以为空（用户在邮件
    /// 应用里再填）。附件个数/总量超限直接报错，不静默截断。
    static func plan(to rawTo: String, cc rawCC: String, bcc rawBCC: String,
                     subject rawSubject: String, body rawBody: String,
                     attachments: [Attachment]) throws -> Plan {
        guard !rawSubject.contains("\n"), !rawSubject.contains("\r"),
              !rawTo.contains("\n"), !rawTo.contains("\r"),
              !rawCC.contains("\n"), !rawCC.contains("\r"),
              !rawBCC.contains("\n"), !rawBCC.contains("\r") else {
            throw ComposeError.headerInjection
        }
        let to = try parseAddresses(rawTo)
        let cc = try parseAddresses(rawCC)
        let bcc = try parseAddresses(rawBCC)
        let subject = rawSubject.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = rawBody
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ComposeError.emptyBody
        }
        guard attachments.count <= maxAttachments else {
            throw ComposeError.tooManyAttachments(attachments.count)
        }
        var total = 0
        var paths: [String] = []
        for attachment in attachments {
            guard attachment.exists else {
                throw ComposeError.missingAttachment(attachment.path)
            }
            guard !attachment.isDirectory else {
                throw ComposeError.directoryAttachment(attachment.path)
            }
            // 饱和累加：极端 size 也不会溢出成负数绕过上限。
            total = min(total + max(0, attachment.sizeBytes), attachmentLimitBytes + 1)
            paths.append(attachment.path)
        }
        guard total <= attachmentLimitBytes else {
            throw ComposeError.attachmentTooLarge(total)
        }
        let draft = Draft(to: to, cc: cc, bcc: bcc, subject: subject,
                          body: body, attachments: paths)
        let mailto = mailtoURL(for: draft)
        var warnings: [String] = []
        if mailto.count > mailtoWarnLength {
            warnings.append("The draft is long; some mail apps truncate long mailto bodies.")
        }
        return Plan(draft: draft, mailtoURL: mailto, warnings: warnings)
    }

    /// 逗号/分号/空白分隔；逐个校验（空串忽略）。带换行的输入在 plan 里
    /// 已被拒绝，这里再做一次防御。
    static func parseAddresses(_ raw: String) throws -> [String] {
        let pieces = raw.split(whereSeparator: {
            $0 == "," || $0 == ";" || $0.isWhitespace
        }).map(String.init)
        var addresses: [String] = []
        for piece in pieces {
            let address = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !address.isEmpty else { continue }
            guard !address.contains("\n"), !address.contains("\r"),
                  isValidAddress(address) else {
                throw ComposeError.invalidAddress(address)
            }
            if !addresses.contains(address) { addresses.append(address) }
        }
        return addresses
    }

    static func isValidAddress(_ address: String) -> Bool {
        // 实用主义校验：单个 @、本地部分非空、域名至少一个点、无空白。
        // 不追求 RFC 5322 全量（引号/注释地址极罕见，交给邮件应用校验）。
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return false }
        guard !address.contains(where: { $0.isWhitespace }) else { return false }
        let domain = parts[1]
        guard domain.contains("."), !domain.hasPrefix("."), !domain.hasSuffix(".") else { return false }
        return !address.contains("..")
    }

    static func mailtoURL(for draft: Draft) -> String {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = draft.to.joined(separator: ",")
        var query: [URLQueryItem] = []
        if !draft.cc.isEmpty {
            query.append(URLQueryItem(name: "cc", value: draft.cc.joined(separator: ",")))
        }
        if !draft.bcc.isEmpty {
            query.append(URLQueryItem(name: "bcc", value: draft.bcc.joined(separator: ",")))
        }
        if !draft.subject.isEmpty {
            query.append(URLQueryItem(name: "subject", value: draft.subject))
        }
        query.append(URLQueryItem(name: "body", value: draft.body))
        components.queryItems = query
        return components.string ?? "mailto:"
    }

    enum ComposeError: LocalizedError, Equatable {
        case invalidAddress(String)
        case headerInjection
        case emptyBody
        case tooManyAttachments(Int)
        case missingAttachment(String)
        case directoryAttachment(String)
        case attachmentTooLarge(Int)

        var errorDescription: String? {
            switch self {
            case .invalidAddress(let address):
                "Invalid e-mail address: \(address)"
            case .headerInjection:
                "Subject and recipient fields must not contain line breaks."
            case .emptyBody:
                "The e-mail body is empty."
            case .tooManyAttachments(let count):
                "Too many attachments (\(count); max \(ComposeEmailCore.maxAttachments))."
            case .missingAttachment(let path):
                "Attachment not found: \(path)"
            case .directoryAttachment(let path):
                "Attachment is a folder, not a file: \(path)"
            case .attachmentTooLarge(let bytes):
                "Attachments exceed the \(ComposeEmailCore.attachmentLimitBytes / 1024 / 1024) MB limit (\(bytes / 1024 / 1024) MB)."
            }
        }
    }
}
