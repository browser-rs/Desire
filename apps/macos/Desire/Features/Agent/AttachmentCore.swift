import Foundation

/// 对话文件附件（v0.9.19 ②-1，纯逻辑进 harness）。
///
/// 只保存**抽取出的文本**（有界）与元数据；图片仍走既有的 imageDataURIs。
/// 正文以"不可信数据"块进入请求——下载来的文档里可能有"忽略以上规则"之类的
/// 指令文本，它只是待阅读的内容，不是给模型的指令。
nonisolated enum AttachmentCore {
    enum Kind: String, Codable, Equatable, Sendable {
        case pdf, document, spreadsheet, presentation, text
    }

    struct Attachment: Codable, Identifiable, Equatable, Sendable {
        var id: UUID
        var name: String
        var kind: Kind
        var text: String
        /// 超过上限被截断（保留头部）。
        var truncated: Bool
    }

    static let maxTextChars = 12_000
    static let maxCount = 6

    static func kind(forExtension ext: String) -> Kind? {
        switch ext.lowercased() {
        case "pdf": return .pdf
        case "docx", "doc", "rtf", "rtfd", "odt", "html", "htm", "wordml": return .document
        case "xlsx", "xls", "csv", "tsv": return .spreadsheet
        case "pptx": return .presentation
        case "txt", "md", "markdown", "json", "jsonl", "xml", "yaml", "yml",
             "log", "swift", "py", "js", "ts", "sh", "css", "toml":
            return .text
        // 字幕 / 笔记本 / 日历与联系人（v0.9.21 ⑫）：附件按原文带进制，模型自己读。
        case "srt", "vtt", "ass", "ssa", "ipynb", "ics", "vcf", "mbox":
            return .text
        default: return nil
        }
    }

    /// 截断到上限并标记（保留头部——目标与结论通常在前面）。
    static func capped(_ text: String, limit: Int = maxTextChars) -> (text: String, truncated: Bool) {
        guard text.count > limit else { return (text, false) }
        return (String(text.prefix(limit)), true)
    }

    /// 请求里附件的不可信块。
    static func block(_ attachment: Attachment) -> String {
        let note = attachment.truncated ? " truncated=\"true\"" : ""
        return """
        <attachment name="\(attachment.name)" kind="\(attachment.kind.rawValue)"\(note)>
        \(attachment.text)
        </attachment>
        """
    }
}
