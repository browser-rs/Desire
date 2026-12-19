import Foundation

/// PDF 文档属性/批注/附件清理副本纯逻辑（v0.9.43 O-16，Foundation-only，进 harness）。
///
/// 只做选项/路径守卫/预览计数/期望计数/回读校验与桥 JSON 组装；
/// PDFKit/CGPDF 扫描/重写/临时文件/回滚在 `PDFCleanupService`。
/// 这里不持有、不返回任何元数据值、正文、附件名或批注内容。
nonisolated enum PDFCleanupCore {
    static let maxScanPages = 300
    static let maxAnnotations = 5_000
    static let maxFields = 200
    static let maxIssues = 50
    static let maxMetadataKeys = 200

    struct Options: Codable, Equatable, Sendable {
        var removeMetadata: Bool = true
        var removeAnnotations: Bool = true      // 非 Widget 批注；默认保留表单域
        var removeFormFields: Bool = false      // 显式清除 Widget（表单不可再填）
        var removeAttachments: Bool = true
        var removeOutline: Bool = false

        init(removeMetadata: Bool = true,
             removeAnnotations: Bool = true,
             removeFormFields: Bool = false,
             removeAttachments: Bool = true,
             removeOutline: Bool = false) {
            self.removeMetadata = removeMetadata
            self.removeAnnotations = removeAnnotations
            self.removeFormFields = removeFormFields
            self.removeAttachments = removeAttachments
            self.removeOutline = removeOutline
        }

        enum CodingKeys: String, CodingKey {
            case removeMetadata, removeAnnotations, removeFormFields
            case removeAttachments, removeOutline
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            removeMetadata = try container.decodeIfPresent(Bool.self, forKey: .removeMetadata) ?? true
            removeAnnotations = try container.decodeIfPresent(Bool.self, forKey: .removeAnnotations) ?? true
            removeFormFields = try container.decodeIfPresent(Bool.self, forKey: .removeFormFields) ?? false
            removeAttachments = try container.decodeIfPresent(Bool.self, forKey: .removeAttachments) ?? true
            removeOutline = try container.decodeIfPresent(Bool.self, forKey: .removeOutline) ?? false
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(removeMetadata, forKey: .removeMetadata)
            try container.encode(removeAnnotations, forKey: .removeAnnotations)
            try container.encode(removeFormFields, forKey: .removeFormFields)
            try container.encode(removeAttachments, forKey: .removeAttachments)
            try container.encode(removeOutline, forKey: .removeOutline)
        }

        var bridgeJSON: [String: Any] {
            [
                "removeMetadata": removeMetadata,
                "removeAnnotations": removeAnnotations,
                "removeFormFields": removeFormFields,
                "removeAttachments": removeAttachments,
                "removeOutline": removeOutline,
            ]
        }
    }

    struct Counts: Equatable, Sendable {
        var pageCount: Int = 0
        var scannedPages: Int = 0
        var annotationCounts: [String: Int] = [:]
        var widgetCount: Int = 0
        var fieldCounts: [String: Int] = [:]
        var attachmentCount: Int? = 0
        var metadataKeyNames: [String] = []
        var metadataValueBytes: Int = 0
        var hasOutline: Bool = false
        var hasSignatureFields: Bool = false
        var scanLimited: Bool = false
        var pageBoxes: [String] = []
        var rotations: [Int] = []
    }

    struct Preview: Equatable, Sendable {
        var counts: Counts
        var warnings: [String]
    }

    struct Verification: Equatable, Sendable {
        var ok: Bool
        var issues: [Issue]
        var warnings: [String]
        var expectedPageCount: Int
        var outputPageCount: Int
        var textLengthDelta: Int
    }

    struct Issue: Codable, Equatable, Sendable {
        var severity: String        // error | warning
        var code: String
        var path: String
        var detail: String
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case notFound = "not-found"
        case notPDF = "not-pdf"
        case invalidPDF = "invalid-pdf"
        case encryptedInput = "encrypted-input"
        case lockedInput = "locked-input"
        case sourceEqualsOutput = "source-equals-output"
        case outputExists = "output-exists"
        case scanLimited = "scan-limited"
        case writeFailed = "write-failed"
        case verifyFailed = "verify-failed"
    }

    static func normalizeOptions(_ options: Options) -> Options {
        Options(
            removeMetadata: options.removeMetadata,
            removeAnnotations: options.removeAnnotations,
            removeFormFields: options.removeFormFields,
            removeAttachments: options.removeAttachments,
            removeOutline: options.removeOutline)
    }

    /// 预览警告（纯数据）：只在相应清理项确实有对象或风险时提示。
    static func preview(counts: Counts, options: Options) -> Preview {
        let normalized = normalizeOptions(options)
        var warnings: [String] = []
        if counts.hasSignatureFields {
            warnings.append("signature-invalidated")
        }
        if normalized.removeFormFields && counts.widgetCount > 0 {
            warnings.append("form-fields-will-be-removed")
        }
        if normalized.removeOutline && counts.hasOutline {
            warnings.append("outline-will-be-removed")
        }
        if normalized.removeMetadata
            && (!counts.metadataKeyNames.isEmpty || counts.metadataValueBytes > 0) {
            warnings.append("remove-metadata")
        }
        if counts.attachmentCount == nil {
            warnings.append("attachment-status-unknown")
        }
        if counts.scanLimited {
            warnings.append("scan-limited")
        }
        return Preview(counts: counts, warnings: warnings)
    }

    /// 路径真值表（纯逻辑，不碰文件系统）：
    /// - source/output 空、NUL、源或输出 symlink、父目录不存在 → invalid-input
    /// - 标准化后 source == output → source-equals-output（即使 overwrite 也拒绝）
    /// - output 已存在且 !overwrite → output-exists；overwrite 允许
    static func validatePaths(source: String, output: String, overwrite: Bool,
                              sourceIsSymlink: Bool, outputExists: Bool,
                              outputIsSymlink: Bool, parentExists: Bool)
        -> Result<Bool, Failure> {
        let cleanSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanOutput = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanSource.isEmpty, !cleanOutput.isEmpty,
              !cleanSource.contains("\0"), !cleanOutput.contains("\0") else {
            return .failure(.invalidInput)
        }
        let sourceURL = URL(fileURLWithPath: (cleanSource as NSString).expandingTildeInPath)
            .standardizedFileURL
        let outputURL = URL(fileURLWithPath: (cleanOutput as NSString).expandingTildeInPath)
            .standardizedFileURL
        guard !sourceIsSymlink, !outputIsSymlink else { return .failure(.invalidInput) }
        guard sourceURL.path != outputURL.path else { return .failure(.sourceEqualsOutput) }
        guard parentExists else { return .failure(.invalidInput) }
        if outputExists && !overwrite { return .failure(.outputExists) }
        return .success(true)
    }

    static func expectedPostCounts(_ input: Counts, options: Options) -> Counts {
        let normalized = normalizeOptions(options)
        var out = input
        if normalized.removeMetadata {
            out.metadataKeyNames = []
            out.metadataValueBytes = 0
        }
        if normalized.removeAnnotations {
            out.annotationCounts = [:]
        }
        if normalized.removeFormFields {
            out.widgetCount = 0
            out.fieldCounts = [:]
            out.hasSignatureFields = false
        }
        if normalized.removeAttachments {
            out.attachmentCount = 0
        }
        if normalized.removeOutline {
            out.hasOutline = false
        }
        return out
    }

    /// 回读校验：页数/页框/旋转/文本量 + 每个请求清理项确实归零；
    /// 未请求清理的 Widget 数量必须保持；签名只给 warning 不拦。
    static func verify(input: Counts, output: Counts, options: Options,
                       textLengthInput: Int, textLengthOutput: Int) -> Verification {
        let normalized = normalizeOptions(options)
        var issues: [Issue] = []
        var warnings: [String] = []
        let delta = textLengthOutput - textLengthInput

        func add(_ code: String, _ path: String, _ detail: String) {
            issues.append(Issue(severity: "error", code: code, path: path, detail: detail))
        }

        if input.scanLimited {
            add("scan-limited", "scan", "Input scan exceeded preview limits")
        }
        if output.scanLimited {
            add("output-scan-limited", "scan", "Output scan exceeded verification limits")
        }
        if input.pageCount != output.pageCount {
            add("page-count-mismatch", "pageCount",
                "Expected \(input.pageCount) page(s), found \(output.pageCount)")
        }
        if !input.pageBoxes.isEmpty || !output.pageBoxes.isEmpty {
            let boxesDiffer = input.pageBoxes.count != output.pageBoxes.count
                || zip(input.pageBoxes, output.pageBoxes).contains { $0 != $1 }
            if boxesDiffer {
                add("page-geometry-changed", "pages", "Page bounds changed")
            }
        }
        if !input.rotations.isEmpty || !output.rotations.isEmpty {
            if input.rotations != output.rotations {
                add("page-rotation-changed", "pages", "Page rotation changed")
            }
        }
        if delta != 0 {
            add("text-length-changed", "text", "Text length delta \(delta)")
        }
        if normalized.removeMetadata {
            if !output.metadataKeyNames.isEmpty || output.metadataValueBytes != 0 {
                add("metadata-remains", "metadata",
                    "Metadata keys \(output.metadataKeyNames.count), bytes \(output.metadataValueBytes) remain")
            }
        }
        if normalized.removeAnnotations {
            let remaining = output.annotationCounts.values.filter { $0 > 0 }.reduce(0, +)
            if remaining > 0 {
                add("annotations-remain", "annotations", "\(remaining) annotation(s) remain")
            }
        }
        if normalized.removeFormFields {
            let fields = output.fieldCounts.values.filter { $0 > 0 }.reduce(0, +)
            if output.widgetCount != 0 || fields > 0 {
                add("form-fields-remain", "formFields",
                    "Widgets \(output.widgetCount), fields \(fields) remain")
            }
        } else if output.widgetCount != input.widgetCount {
            add("widgets-changed", "widgets",
                "Expected \(input.widgetCount) widget(s), found \(output.widgetCount)")
        }
        if normalized.removeAttachments {
            if let count = output.attachmentCount {
                if count != 0 {
                    add("attachments-remain", "attachments", "\(count) attachment(s) remain")
                }
            } else {
                add("attachments-unverified", "attachments",
                    "Attachment count could not be determined")
            }
        }
        if normalized.removeOutline && output.hasOutline {
            add("outline-remains", "outline", "Outline is still present")
        }
        if input.hasSignatureFields {
            warnings.append("signature-invalidated")
        }

        let hasErrors = issues.contains { $0.severity == "error" }
        return Verification(
            ok: !hasErrors,
            issues: Array(issues.prefix(maxIssues)),
            warnings: warnings,
            expectedPageCount: input.pageCount,
            outputPageCount: output.pageCount,
            textLengthDelta: delta)
    }

    /// 预览桥负载：只含计数/警告，不含键值/正文/附件名/批注内容。
    static func previewBridgeJSON(_ preview: Preview) -> [String: Any] {
        let counts = preview.counts
        var out: [String: Any] = [
            "ok": true,
            "pageCount": counts.pageCount,
            "scannedPages": counts.scannedPages,
            "annotationCounts": counts.annotationCounts,
            "widgetCount": counts.widgetCount,
            "fieldCounts": counts.fieldCounts,
            "metadataKeyCount": counts.metadataKeyNames.count,
            "metadataValueBytes": counts.metadataValueBytes,
            "hasOutline": counts.hasOutline,
            "hasSignatureFields": counts.hasSignatureFields,
            "warnings": preview.warnings,
            "scanLimited": counts.scanLimited,
        ]
        if let attachments = counts.attachmentCount {
            out["attachmentCount"] = attachments
        } else {
            out["attachmentCount"] = NSNull()
        }
        return out
    }

    static func verifyBridgeJSON(_ verification: Verification) -> [String: Any] {
        [
            "ok": verification.ok,
            "issues": verification.issues.map { issue -> [String: Any] in
                [
                    "severity": issue.severity,
                    "code": issue.code,
                    "path": issue.path,
                    "detail": issue.detail,
                ]
            },
            "warnings": verification.warnings,
            "expectedPageCount": verification.expectedPageCount,
            "outputPageCount": verification.outputPageCount,
            "textLengthDelta": verification.textLengthDelta,
        ]
    }
}
