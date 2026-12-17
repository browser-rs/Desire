import Foundation

/// 办公文件打开前兼容预检（v0.9.36 O-09，Foundation-only 进 harness）。
/// 只读特征扫描：docx/pptx/xlsx 包部件与关键 XML 片段 → 稳定特性/说明/编辑级别；
/// 不解析完整 OOXML、不返回正文/元数据内容、不写任何文件。
nonisolated enum OfficePreflightCore {
    enum Severity: String, Comparable, Sendable {
        case info, warning, error

        private var rank: Int {
            switch self {
            case .info: return 0
            case .warning: return 1
            case .error: return 2
            }
        }

        static func < (lhs: Severity, rhs: Severity) -> Bool {
            lhs.rank < rhs.rank
        }
    }

    enum FeatureStatus: String, Sendable {
        case supported = "supported"
        case readonly = "read-only"
        case preserved = "preserved"
        case limited = "limited"
        case unsupported = "unsupported"
    }

    struct Feature: Equatable, Sendable {
        var code: String
        var title: String
        var status: FeatureStatus
        var detail: String

        var bridgeJSON: [String: Any] {
            [
                "code": code, "title": title, "status": status.rawValue,
                "detail": detail,
            ]
        }
    }

    struct Diagnostic: Equatable, Sendable {
        var code: String
        var severity: Severity
        var message: String

        var bridgeJSON: [String: Any] {
            ["code": code, "severity": severity.rawValue, "message": message]
        }
    }

    struct Input: Equatable, Sendable {
        var kind: String          // docx | pptx | xlsx
        var partNames: [String]
        var xmlByPart: [String: String]
        var totalBytes: Int

        init(kind: String, partNames: [String] = [],
             xmlByPart: [String: String] = [:], totalBytes: Int = 0) {
            self.kind = kind.lowercased()
            self.partNames = partNames
            self.xmlByPart = xmlByPart
            self.totalBytes = totalBytes
        }
    }

    struct Report: Equatable, Sendable {
        var kind: String
        var features: [Feature]
        var diagnostics: [Diagnostic]
        var canOpen: Bool
        var editLevel: String
        var warnings: Int
        var errors: Int
        var summary: String

        var bridgeJSON: [String: Any] {
            [
                "ok": canOpen, "kind": kind,
                "features": features.map(\.bridgeJSON),
                "diagnostics": diagnostics.map(\.bridgeJSON),
                "canOpen": canOpen, "editLevel": editLevel,
                "warnings": warnings, "errors": errors,
                "summary": summary,
            ]
        }
    }

    static let maxParts = 5000
    static let maxTotalBytes = 100 * 1024 * 1024
    static let maxXmlParts = 80
    static let maxXmlBytesPerPart = 2 * 1024 * 1024

    static func kind(forExtension ext: String) -> String? {
        switch ext.lowercased() {
        case "docx": return "docx"
        case "pptx": return "pptx"
        case "xlsx": return "xlsx"
        default: return nil
        }
    }

    private static func has(_ partNames: [String], containing needle: String) -> Bool {
        partNames.contains { $0.lowercased().contains(needle.lowercased()) }
    }

    private static func anyXML(_ input: Input, contains needle: String) -> Bool {
        input.xmlByPart.values.contains { $0.contains(needle) }
    }

    static func assess(_ input: Input) -> Report {
        var features: [Feature] = []
        var diagnostics: [Diagnostic] = []
        let kind = input.kind.lowercased()
        if input.partNames.count > maxParts || input.totalBytes > maxTotalBytes {
            return Report(kind: kind, features: [], diagnostics: [
                Diagnostic(code: "scan-limit-exceeded", severity: .error,
                           message: "Package exceeds the preflight scan limit")
            ], canOpen: true, editLevel: "not-scanned", warnings: 0, errors: 1,
                summary: "scan limit exceeded")
        }
        guard ["docx", "pptx", "xlsx"].contains(kind) else {
            return Report(kind: kind, features: [], diagnostics: [
                Diagnostic(code: "invalid-kind", severity: .error,
                           message: "Unsupported office package kind")
            ], canOpen: false, editLevel: "unsupported", warnings: 0, errors: 1,
                summary: "unsupported kind")
        }
        func add(_ code: String, _ title: String, _ status: FeatureStatus,
                 _ detail: String) {
            if !features.contains(where: { $0.code == code }) {
                features.append(Feature(code: code, title: title, status: status, detail: detail))
            }
        }
        let macro = input.partNames.contains {
            $0.lowercased().hasSuffix("vbaproject.bin")
        }
        if macro {
            add("macros", "Macros", .preserved,
                "Macros are preserved but never executed; conversions may not carry them")
        }
        if has(input.partNames, containing: "/embeddings/") {
            add("embedded-objects", "Embedded objects", .preserved,
                "Embedded objects are preserved when not converted")
        }
        if anyXML(input, contains: "TargetMode=\"External\"")
            || has(input.partNames, containing: "externallinks/") {
            add("external-links", "External links", .limited,
                "External links are not fetched; displayed or preserved only")
        }

        switch kind {
        case "docx":
            if anyXML(input, contains: "<w:ins ") || anyXML(input, contains: "<w:del ") {
                add("tracked-changes", "Tracked changes", .limited,
                    "Simple revisions can be accepted/rejected; complex ones are preserved")
            }
            if anyXML(input, contains: "<w:sdt") || anyXML(input, contains: "<w:sdt>")
                || anyXML(input, contains: "<w:sdtPr") {
                add("content-controls", "Content controls", .readonly,
                    "Content controls are displayed read-only")
            }
            if anyXML(input, contains: "<w:fldChar") || anyXML(input, contains: "<w:instrText") {
                add("fields", "Fields", .readonly,
                    "Field instructions are shown read-only; no recalculation")
            }
            if has(input.partNames, containing: "commentsextended.xml")
                || has(input.partNames, containing: "commentsextensible.xml") {
                add("modern-comments", "Modern comments", .readonly,
                    "Threaded modern comments are read-only")
            }
            if has(input.partNames, containing: "word/comments.xml") {
                add("legacy-comments", "Legacy comments", .supported,
                    "Legacy comments can be read and maintained")
            }
            if anyXML(input, contains: "<w:txbxContent") {
                add("text-boxes", "Text boxes", .limited,
                    "Text boxes support plain text editing with limited structure")
            }
        case "pptx":
            if has(input.partNames, containing: "ppt/charts/") {
                add("charts", "Charts", .preserved,
                    "Charts are preserved but not edited")
            }
            if has(input.partNames, containing: "ppt/diagrams/") {
                add("smartart", "SmartArt", .readonly,
                    "SmartArt is preserved but not edited")
            }
            if has(input.partNames, containing: "ppt/comments/")
                || input.xmlByPart.keys.contains(where: {
                    $0.lowercased().contains("comments/") && $0.lowercased().hasSuffix(".xml")
                }) {
                add("modern-comments", "Modern comments", .readonly,
                    "Modern threaded comments are read-only")
            }
            if anyXML(input, contains: "gridSpan=") || anyXML(input, contains: "rowSpan=") {
                add("merged-table-cells", "Merged table cells", .readonly,
                    "Merged table cells are read-only")
            }
        case "xlsx":
            if anyXML(input, contains: "t=\"shared\"") || anyXML(input, contains: "t=\"array\"") {
                add("shared-array-formulas", "Shared/array formulas", .readonly,
                    "Shared/array formulas are read-only; formulas are not calculated locally")
            }
            if has(input.partNames, containing: "pivottables/") {
                add("pivot-tables", "Pivot tables", .preserved,
                    "Pivot tables are preserved but not edited")
            }
            if anyXML(input, contains: "<dataValidation") {
                add("data-validation", "Data validation", .preserved,
                    "Data validation rules are preserved")
            }
            if anyXML(input, contains: "<conditionalFormatting") {
                add("conditional-formatting", "Conditional formatting", .limited,
                    "Supported conditional formatting rules can be edited; unknown rules stay preserved")
            }
            if has(input.partNames, containing: "xl/charts/") {
                add("charts", "Charts", .preserved,
                    "Charts are preserved; only supported charts can be read")
            }
            if anyXML(input, contains: "<mergeCells") {
                add("merged-cells", "Merged cells", .supported,
                    "Merged ranges are shown and structural edits are supported via Structure")
            }
            if anyXML(input, contains: "<pane ") {
                add("freeze-panes", "Frozen panes", .supported,
                    "Frozen panes are displayed and supported")
            }
        default:
            break
        }

        if macro {
            diagnostics.append(.init(code: "macros-preserved", severity: .warning,
                                     message: "This file contains macros; they will never be executed"))
        }
        if features.contains(where: { $0.status == .readonly }) {
            diagnostics.append(.init(code: "readonly-features", severity: .info,
                                     message: "Some structures are read-only; see the feature list"))
        }
        if has(input.partNames, containing: "customxml/") {
            diagnostics.append(.init(code: "custom-xml", severity: .info,
                                     message: "Custom XML parts are preserved"))
        }
        if features.isEmpty {
            diagnostics.append(.init(code: "plain-package", severity: .info,
                                     message: "No special compatibility concerns detected"))
        }
        features.sort { $0.code < $1.code }
        let errors = diagnostics.filter { $0.severity == .error }.count
        let warnings = diagnostics.filter { $0.severity == .warning }.count
        let hasReadonlyOrLimited = features.contains {
            $0.status == .readonly || $0.status == .limited || $0.status == .preserved
        }
        let editLevel = macro ? "limited-edit" : (hasReadonlyOrLimited ? "limited-edit" : "full-editor")
        let summary = features.isEmpty
            ? "no special features detected"
            : "\(features.count) feature(s) · \(editLevel)"
        return Report(kind: kind, features: features, diagnostics: diagnostics,
                      canOpen: true, editLevel: editLevel, warnings: warnings,
                      errors: errors, summary: summary)
    }
}
