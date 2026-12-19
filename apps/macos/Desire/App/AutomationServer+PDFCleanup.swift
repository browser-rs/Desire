import Foundation

extension AutomationServer {
    /// `POST /documents/pdf/cleanup/preview`：只读统计页数/批注/Widget/字段/附件/
    /// 元数据键数量/大纲/签名域；不返回任何属性值、正文、附件名或批注内容。
    static func pdfCleanupPreview(_ body: [String: Any]) async -> [String: Any] {
        guard let path = string(body, "path"),
              !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return PDFCleanupService.failurePayload(.invalidInput)
        }
        return await PDFCleanupService.preview(path: path)
    }

    /// `POST /documents/pdf/cleanup/apply`：生成清理副本（新 `.pdf`，源只读不变）。
    /// 未传的选项按 `PDFCleanupCore.Options` 默认值；已有输出需显式 `overwrite:true`。
    static func pdfCleanupApply(_ body: [String: Any]) async -> [String: Any] {
        guard let path = string(body, "path"),
              !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let output = string(body, "output"),
              !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return PDFCleanupService.failurePayload(.invalidInput)
        }
        let options = PDFCleanupCore.Options(
            removeMetadata: pdfCleanupBool(body["removeMetadata"], default: true),
            removeAnnotations: pdfCleanupBool(body["removeAnnotations"], default: true),
            removeFormFields: pdfCleanupBool(body["removeFormFields"], default: false),
            removeAttachments: pdfCleanupBool(body["removeAttachments"], default: true),
            removeOutline: pdfCleanupBool(body["removeOutline"], default: false))
        let overwrite = pdfCleanupBool(body["overwrite"], default: false)
        return await PDFCleanupService.apply(
            path: path, output: output, options: options, overwrite: overwrite)
    }

    private static func pdfCleanupBool(_ raw: Any?, default defaultValue: Bool) -> Bool {
        if let value = raw as? Bool { return value }
        if let value = raw as? NSNumber { return value.boolValue }
        return defaultValue
    }
}
