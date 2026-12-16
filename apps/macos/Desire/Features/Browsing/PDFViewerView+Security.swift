import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// PDF 安全入口的导出动作（v0.9.21 ⑦-1b）：涂黑副本 / 水印 / 打开密码。
/// 界面（菜单、面板、确认）在 `PDFViewerView`；这里只做"取目标路径 → 写新文件 → 回执"。
/// 三者都输出新文件、源不动；做不了的原因（已加密 / 锁定 / 带签名域 / 目标非法）如实回。
extension PDFViewerView {

    /// 涂黑副本：文档里的全部矩形批注框当涂黑区域。与"导出扁平化副本"同一口径（同步）。
    func exportRedactedCopy(_ model: PDFWorkbenchModel) {
        guard let dest = ExportSavePanel.pick(defaultName: suffixed(model, "-redacted"),
                                              types: [.pdf]) else { return }
        if let refusal = model.securityRefusal(output: dest) {
            model.statusNote = refusal
            return
        }
        if let outcome = model.redactRectangleAnnotationsVerified(to: dest) {
            if outcome.verification.isVerified {
                model.statusNote = String(localized: "Redacted copy → \(dest.lastPathComponent)")
            } else {
                model.statusNote = String(localized: "Redaction verification failed — copy removed")
            }
            redactionReport = PDFRedactionReportContext(
                outputName: dest.lastPathComponent, outputURL: dest,
                report: outcome.verification)
        } else {
            model.statusNote = String(localized: "Could not export a redacted copy")
        }
    }

    func exportWatermarked(_ model: PDFWorkbenchModel,
                           draft: PDFWatermarkDraft) -> PDFSecurityExportOutcome {
        guard let dest = ExportSavePanel.pick(defaultName: suffixed(model, "-watermarked"),
                                              types: [.pdf]) else { return .cancelled }
        if let refusal = model.securityRefusal(output: dest) {
            model.statusNote = refusal
            return .failed(refusal)
        }
        if model.watermark(text: draft.text, opacity: draft.opacity, angle: draft.angle,
                           fontSize: draft.fontSize, pages: nil, to: dest) != nil {
            model.statusNote = String(localized: "Watermarked copy → \(dest.lastPathComponent)")
            return .saved(dest.lastPathComponent)
        }
        let message = String(localized: "Could not add the watermark")
        model.statusNote = message
        return .failed(message)
    }

    func exportLocked(_ model: PDFWorkbenchModel,
                      password: String) -> PDFSecurityExportOutcome {
        guard let dest = ExportSavePanel.pick(defaultName: suffixed(model, "-locked"),
                                              types: [.pdf]) else { return .cancelled }
        if let refusal = model.securityRefusal(output: dest) {
            model.statusNote = refusal
            return .failed(refusal)
        }
        if model.encrypt(userPassword: password, to: dest) {
            model.statusNote = String(localized: "Locked copy → \(dest.lastPathComponent)")
            return .saved(dest.lastPathComponent)
        }
        let message = String(localized: "Could not set the password")
        model.statusNote = message
        return .failed(message)
    }
}

/// `suggestedName` 已带 `.pdf` 后缀：新文件名是"<原名><后缀>.pdf"。
private func suffixed(_ model: PDFWorkbenchModel, _ suffix: String) -> String {
    (model.suggestedName as NSString).deletingPathExtension + suffix + ".pdf"
}
