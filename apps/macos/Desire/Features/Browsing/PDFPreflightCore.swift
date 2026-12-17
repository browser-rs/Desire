import Foundation

/// PDF 打开前只读兼容预检核心（v0.9.37 O-10，Foundation-only 进 harness）。
///
/// 只根据加密/锁定/签名域/表单/批注/附件/文本层计数给出特性与动作风险；
/// 不包含任何页面文本、表单值、附件名或正文。
nonisolated enum PDFPreflightCore {
    enum FeatureStatus: String, Equatable, Sendable {
        case supported
        case readonly = "read-only"
        case preserved
        case limited
        case unsupported
        case info
    }

    struct Feature: Equatable, Sendable {
        var code: String
        var title: String
        var status: FeatureStatus
        var detail: String

        var bridgeJSON: [String: Any] {
            ["code": code, "title": title, "status": status.rawValue, "detail": detail]
        }
    }

    struct Diagnostic: Equatable, Sendable {
        var code: String
        var severity: String
        var message: String

        var bridgeJSON: [String: Any] {
            ["code": code, "severity": severity, "message": message]
        }
    }

    struct ActionRisk: Equatable, Sendable {
        var action: String
        var allowed: Bool
        var severity: String
        var code: String?
        var message: String

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = ["action": action, "allowed": allowed,
                                      "severity": severity, "message": message]
            if let code { out["code"] = code }
            return out
        }
    }

    struct Input: Equatable, Sendable {
        var encrypted: Bool
        var locked: Bool
        var pageCount: Int
        var scannedPages: Int
        var textPages: Int
        var annotationCounts: [String: Int]
        var fieldCounts: [String: Int]
        var hasSignatureFields: Bool
        var attachmentCount: Int?
        var hasOutline: Bool
        var scanLimited: Bool

        init(encrypted: Bool = false, locked: Bool = false, pageCount: Int = 1,
             scannedPages: Int = 1, textPages: Int = 1,
             annotationCounts: [String: Int] = [:],
             fieldCounts: [String: Int] = [:],
             hasSignatureFields: Bool = false,
             attachmentCount: Int? = 0, hasOutline: Bool = false,
             scanLimited: Bool = false) {
            self.encrypted = encrypted
            self.locked = locked
            self.pageCount = pageCount
            self.scannedPages = scannedPages
            self.textPages = textPages
            self.annotationCounts = annotationCounts
            self.fieldCounts = fieldCounts
            self.hasSignatureFields = hasSignatureFields
            self.attachmentCount = attachmentCount
            self.hasOutline = hasOutline
            self.scanLimited = scanLimited
        }
    }

    struct Report: Equatable, Sendable {
        var kind: String = "pdf"
        var features: [Feature]
        var diagnostics: [Diagnostic]
        var actionRisks: [ActionRisk]
        var canOpen: Bool
        var editLevel: String
        var warnings: Int
        var errors: Int
        var scanLimited: Bool
        var summary: String

        var bridgeJSON: [String: Any] {
            [
                "ok": canOpen, "kind": kind,
                "features": features.map(\.bridgeJSON),
                "diagnostics": diagnostics.map(\.bridgeJSON),
                "actionRisks": actionRisks.map(\.bridgeJSON),
                "canOpen": canOpen, "editLevel": editLevel,
                "warnings": warnings, "errors": errors,
                "scanLimited": scanLimited, "summary": summary,
            ]
        }
    }

    static let maxScanPages = 300
    static let maxAnnotations = 5_000
    static let maxFields = 200

    static func assess(_ input: Input) -> Report {
        if input.pageCount <= 0 {
            let diagnostic = Diagnostic(code: "invalid-pdf", severity: "error",
                                        message: "PDF has no readable pages")
            return Report(features: [], diagnostics: [diagnostic],
                          actionRisks: [], canOpen: false, editLevel: "unsupported",
                          warnings: 0, errors: 1, scanLimited: false,
                          summary: "invalid-pdf")
        }
        var features: [Feature] = []
        var diagnostics: [Diagnostic] = []
        if input.encrypted {
            features.append(Feature(
                code: "encrypted", title: "Encrypted PDF", status: .limited,
                detail: "Source is encrypted; edits may not preserve encryption and may need a new password copy"))
        }
        if input.locked {
            features.append(Feature(
                code: "locked", title: "Password locked", status: .readonly,
                detail: "Password required before editing"))
        }
        if input.hasSignatureFields {
            features.append(Feature(
                code: "signature-fields", title: "Signature fields", status: .limited,
                detail: "Form creation/flatten/OCR/redact/watermark are blocked to avoid invalidating signatures"))
        }
        let fields = input.fieldCounts.filter { $0.value > 0 }
        if !fields.isEmpty {
            let readonly = (fields["signature"] ?? 0) + (fields["button"] ?? 0)
            let editable = max(0, fields.values.reduce(0, +) - readonly)
            let detail = fields.keys.sorted().map { "\($0)=\(fields[$0] ?? 0)" }
                .joined(separator: ", ")
                + " · editable \(editable) · read-only \(readonly)"
            features.append(Feature(
                code: "form-fields", title: "Form fields", status: .supported,
                detail: detail))
        }
        let annotations = input.annotationCounts.filter { $0.value > 0 }
        if !annotations.isEmpty {
            let detail = annotations.keys.sorted().map { "\($0)=\(annotations[$0] ?? 0)" }
                .joined(separator: ", ") + " · flatten rasterizes text/annotations"
            features.append(Feature(
                code: "annotations", title: "Annotations", status: .limited,
                detail: detail))
        }
        if let attachments = input.attachmentCount {
            if attachments > 0 {
                features.append(Feature(
                    code: "attachments", title: "Attachments", status: .preserved,
                    detail: "\(attachments) embedded attachment(s); rewrites/redaction may drop attachments"))
            }
        } else {
            diagnostics.append(Diagnostic(
                code: "attachment-status-unknown", severity: "info",
                message: "Attachment status could not be determined"))
            features.append(Feature(
                code: "attachments", title: "Attachments", status: .info,
                detail: "Attachment status could not be determined"))
        }
        let scanned = max(0, input.scannedPages)
        if scanned > 0 {
            if input.textPages <= 0 {
                features.append(Feature(
                    code: "no-text-layer", title: "No selectable text", status: .limited,
                    detail: "No text layer detected in scanned pages; OCR is needed for search or redaction verification"))
            } else if input.textPages < scanned {
                features.append(Feature(
                    code: "partial-text-layer", title: "Partial text layer", status: .info,
                    detail: "\(input.textPages)/\(scanned) scanned page(s) have selectable text"))
            } else {
                features.append(Feature(
                    code: "text-layer", title: "Selectable text", status: .supported,
                    detail: "Selectable text detected on \(input.textPages)/\(scanned) scanned page(s)"))
            }
        }
        if input.hasOutline {
            diagnostics.append(Diagnostic(code: "outline-present", severity: "info",
                                          message: "Document has an outline/bookmarks"))
        }
        if input.scanLimited {
            diagnostics.append(Diagnostic(
                code: "scan-limit-exceeded", severity: "warning",
                message: "Scan stopped at \(maxScanPages) pages / \(maxAnnotations) annotations / \(maxFields) fields"))
        }

        let blockedBySignature = input.hasSignatureFields
        let secured = input.encrypted || input.locked
        var risks: [ActionRisk] = []
        func add(_ action: String, allowed: Bool, severity: String,
                 code: String? = nil, message: String) {
            risks.append(ActionRisk(action: action, allowed: allowed,
                                    severity: severity, code: code, message: message))
        }
        add("view", allowed: true, severity: input.locked ? "warning" : "info",
            code: input.locked ? "requires-password" : nil,
            message: input.locked ? "Password required to unlock" : "Read-only view allowed")
        for action in ["annotate", "fill-forms", "page-organize"] {
            if input.locked {
                add(action, allowed: false, severity: "error", code: "pdf-locked",
                    message: "Locked PDFs cannot be edited")
            } else if input.encrypted {
                add(action, allowed: true, severity: "warning", code: "encrypted-copy",
                    message: "Saving may drop encryption or require a new password copy")
            } else if blockedBySignature {
                add(action, allowed: true, severity: "warning", code: "signature-risk",
                    message: "Editing may invalidate existing signatures")
            } else {
                add(action, allowed: true, severity: "info", message: "Allowed")
            }
        }
        if input.encrypted || input.locked {
            add("create-forms", allowed: false, severity: "error", code: "pdf-secured",
                message: "Encrypted or locked PDFs cannot be edited")
        } else if blockedBySignature {
            add("create-forms", allowed: false, severity: "error", code: "pdf-signed",
                message: "Adding fields would invalidate signatures")
        } else {
            add("create-forms", allowed: true, severity: "info", message: "Allowed")
        }
        if input.encrypted {
            add("flatten-forms", allowed: false, severity: "error", code: "pdf-encrypted",
                message: "Encrypted PDFs cannot be flattened")
        } else if input.locked {
            add("flatten-forms", allowed: false, severity: "error", code: "pdf-locked",
                message: "Locked PDFs cannot be flattened")
        } else if blockedBySignature {
            add("flatten-forms", allowed: false, severity: "error", code: "pdf-signed",
                message: "Flattening would invalidate signatures")
        } else {
            add("flatten-forms", allowed: true, severity: "info", message: "Allowed")
        }
        if secured || blockedBySignature {
            add("ocr-searchable", allowed: false, severity: "error", code: "ocr-refused",
                message: "Encrypted, locked or signed PDFs cannot be made searchable")
        } else {
            add("ocr-searchable", allowed: true, severity: "info", message: "Allowed")
        }
        for action in ["redact", "watermark", "set-password"] {
            if secured || blockedBySignature {
                let code: String
                let message: String
                if input.encrypted {
                    code = "pdf-secured"; message = "Encrypted PDFs cannot be modified safely"
                } else if input.locked {
                    code = "pdf-secured"; message = "Locked PDFs cannot be modified safely"
                } else {
                    code = "pdf-secured"; message = "Signed PDFs cannot be modified safely"
                }
                add(action, allowed: false, severity: "error", code: code, message: message)
            } else {
                add(action, allowed: true, severity: "info", message: "Allowed")
            }
        }
        if input.locked {
            add("compress", allowed: false, severity: "error", code: "pdf-locked",
                message: "Locked PDFs cannot be compressed")
        } else if input.encrypted || blockedBySignature {
            add("compress", allowed: true, severity: "warning", code: "content-rewrite-risk",
                message: "Compression rewrites content; encryption/signature semantics may change")
        } else {
            add("compress", allowed: true, severity: "info", message: "Allowed")
        }

        let warnings = diagnostics.filter { $0.severity == "warning" }.count
        let errors = diagnostics.filter { $0.severity == "error" }.count
        let editLevel: String
        if input.locked {
            editLevel = "read-only"
        } else if input.encrypted || blockedBySignature || input.scanLimited {
            editLevel = "limited-edit"
        } else {
            editLevel = "full-editor"
        }
        let summary = "\(editLevel) · \(features.count) feature(s) · \(warnings) warning(s)"
        return Report(features: features, diagnostics: diagnostics, actionRisks: risks,
                      canOpen: true, editLevel: editLevel, warnings: warnings,
                      errors: errors, scanLimited: input.scanLimited, summary: summary)
    }
}
