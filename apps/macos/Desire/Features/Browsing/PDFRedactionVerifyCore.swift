import Foundation

/// PDF 涂黑结果验证纯逻辑（v0.9.32 O-04，Foundation-only，进 harness）。
///
/// 接收独立回读的每页观察：被涂页必须无可提取文本、涂黑框内暗覆盖/平均亮度
/// 达标、无批注；未涂页文本与批注保持；页数/页面边界一致。报告只含计数/码，
/// 不包含任何被涂文字或原文摘录。
nonisolated enum PDFRedactionVerifyCore {
    enum IssueCode: String, Codable, Equatable, Sendable, CaseIterable {
        case outputUnreadable = "output-unreadable"
        case pageCountMismatch = "page-count-mismatch"
        case pageBoundsChanged = "page-bounds-changed"
        case redactedTextExtractable = "redacted-text-extractable"
        case redactionRectNotDark = "redaction-rect-not-dark"
        case unredactedTextLost = "unredacted-text-lost"
        case unredactedAnnotationLost = "unredacted-annotation-lost"
        case outputSameAsSource = "output-same-as-source"
    }

    enum Status: String, Codable, Equatable, Sendable {
        case verified
        case failed
    }

    struct Issue: Codable, Equatable, Hashable, Sendable {
        var code: IssueCode
        var page: Int?
    }

    struct PageObservation: Equatable, Sendable {
        var pageIndex: Int
        var isRedacted: Bool
        var sourceTextLength: Int
        var outputTextLength: Int
        var sourceAnnotations: Int
        var outputAnnotations: Int
        var boundsMatch: Bool
        var darkFractions: [Double]
        var averageLumas: [Double]

        init(pageIndex: Int, isRedacted: Bool,
             sourceTextLength: Int, outputTextLength: Int,
             sourceAnnotations: Int = 0, outputAnnotations: Int = 0,
             boundsMatch: Bool = true,
             darkFractions: [Double] = [], averageLumas: [Double] = []) {
            self.pageIndex = pageIndex
            self.isRedacted = isRedacted
            self.sourceTextLength = sourceTextLength
            self.outputTextLength = outputTextLength
            self.sourceAnnotations = sourceAnnotations
            self.outputAnnotations = outputAnnotations
            self.boundsMatch = boundsMatch
            self.darkFractions = darkFractions
            self.averageLumas = averageLumas
        }
    }

    static let minDarkFraction: Double = 0.98
    static let maxAverageLuma: Double = 0.18

    struct Report: Codable, Equatable, Sendable {
        var status: Status
        var sourcePages: Int
        var outputPages: Int
        var redactedPages: [Int]
        var checkedRects: Int
        var textRemovedPages: [Int]
        var issues: [Issue]

        var bridgeJSON: [String: Any] {
            [
                "status": status.rawValue,
                "sourcePages": sourcePages,
                "outputPages": outputPages,
                "redactedPages": redactedPages,
                "checkedRects": checkedRects,
                "textRemovedPages": textRemovedPages,
                "issues": issues.map { issue -> [String: Any] in
                    var row: [String: Any] = ["code": issue.code.rawValue]
                    if let page = issue.page { row["page"] = page }
                    return row
                },
            ]
        }

        var isVerified: Bool { status == .verified }
    }

    static func evaluate(sourcePages: Int, pages: [PageObservation]) -> Report {
        var issues: [Issue] = []
        let outputPages = pages.count
        if sourcePages != outputPages {
            issues.append(Issue(code: .pageCountMismatch, page: nil))
        }
        var redacted: [Int] = []
        var checkedRects = 0
        var textRemoved: [Int] = []
        for observation in pages.sorted(by: { $0.pageIndex < $1.pageIndex }) {
            let pageNumber = observation.pageIndex + 1
            if !observation.boundsMatch {
                issues.append(Issue(code: .pageBoundsChanged, page: pageNumber))
            }
            if observation.isRedacted {
                redacted.append(pageNumber)
                if observation.outputTextLength > 0 {
                    issues.append(Issue(code: .redactedTextExtractable, page: pageNumber))
                } else {
                    textRemoved.append(pageNumber)
                }
                let hasPixelSamples = !observation.darkFractions.isEmpty
                    || !observation.averageLumas.isEmpty
                if hasPixelSamples {
                    checkedRects += observation.darkFractions.count
                    var rectFailed = false
                    if observation.averageLumas.count != observation.darkFractions.count {
                        rectFailed = true
                    } else {
                        for index in observation.darkFractions.indices {
                            let fraction = observation.darkFractions[index]
                            let luma = observation.averageLumas[index]
                            if fraction < minDarkFraction || luma > maxAverageLuma {
                                rectFailed = true
                            }
                        }
                    }
                    if rectFailed {
                        issues.append(Issue(code: .redactionRectNotDark, page: pageNumber))
                    }
                }
            } else {
                if observation.outputTextLength != observation.sourceTextLength {
                    issues.append(Issue(code: .unredactedTextLost, page: pageNumber))
                }
                if observation.outputAnnotations < observation.sourceAnnotations {
                    issues.append(Issue(code: .unredactedAnnotationLost, page: pageNumber))
                }
            }
        }
        issues.sort { lhs, rhs in
            let lp = lhs.page ?? Int.max
            let rp = rhs.page ?? Int.max
            if lp != rp { return lp < rp }
            return lhs.code.rawValue < rhs.code.rawValue
        }
        return Report(status: issues.isEmpty ? .verified : .failed,
                      sourcePages: sourcePages, outputPages: outputPages,
                      redactedPages: redacted, checkedRects: checkedRects,
                      textRemovedPages: textRemoved, issues: issues)
    }

    /// 输出不可读/同源等前置失败的统一报告。
    static func preflightFailure(_ code: IssueCode, sourcePages: Int = 0,
                                 outputPages: Int = 0) -> Report {
        Report(status: .failed, sourcePages: sourcePages, outputPages: outputPages,
               redactedPages: [], checkedRects: 0, textRemovedPages: [],
               issues: [Issue(code: code, page: nil)])
    }
}
