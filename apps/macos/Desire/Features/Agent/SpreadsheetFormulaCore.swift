import Foundation

/// XLSX 公式缓存与外部重算状态（v0.9.31 O-02，Foundation-only，进 harness）。
///
/// 只解析 workbook 的 calcPr 与汇总公式单元格，不计算公式、不写入缓存值。
nonisolated enum SpreadsheetFormulaCore {
    struct CalcSettings: Codable, Equatable, Sendable {
        var hasCalcPr: Bool = false
        var fullCalcOnLoad: Bool = false
        var calcMode: String? = nil
        var calcId: String? = nil

        init(hasCalcPr: Bool = false, fullCalcOnLoad: Bool = false,
             calcMode: String? = nil, calcId: String? = nil) {
            self.hasCalcPr = hasCalcPr
            self.fullCalcOnLoad = fullCalcOnLoad
            self.calcMode = calcMode
            self.calcId = calcId
        }
    }

    enum Status: String, Codable, Equatable, Sendable {
        case noFormulas = "no-formulas"
        case recalcManual = "recalc-manual"
        case recalcOnOpen = "recalc-on-open"
        case cachedOnly = "cached-only"
    }

    struct Summary: Codable, Equatable, Sendable {
        var formulaCount: Int
        var sharedCount: Int
        var arrayCount: Int
        var cachedDisplayCount: Int
        var status: Status
        var recalcOnOpen: Bool
    }

    /// 从 workbook.xml 的 `<calcPr .../>` 解析（属性顺序/自闭合/单双引号/缺失容错）。
    static func parseCalcSettings(_ workbookXML: String?) -> CalcSettings {
        guard let xml = workbookXML, !xml.isEmpty else { return CalcSettings() }
        guard let start = xml.range(of: "<calcPr", options: [.caseInsensitive]) else {
            return CalcSettings()
        }
        let tail = xml[start.lowerBound...]
        guard let close = tail.firstIndex(of: ">") else { return CalcSettings() }
        let head = String(tail[..<close])
        // 去掉元素名，只保留属性串；忽略命名空间前缀。
        let attrStart = head.dropFirst("<calcPr".count)
        let attrs = String(attrStart)
        func value(_ name: String) -> String? {
            let pattern = "(?:^|\\s)" + NSRegularExpression.escapedPattern(for: name)
                + "\\s*=\\s*([\"'])(.*?)\\1"
            guard let regex = try? NSRegularExpression(pattern: pattern,
                                                       options: [.caseInsensitive]) else { return nil }
            let ns = attrs as NSString
            guard let match = regex.firstMatch(in: attrs,
                                                range: NSRange(location: 0, length: ns.length)),
                  match.numberOfRanges >= 3 else { return nil }
            return ns.substring(with: match.range(at: 2))
        }
        var settings = CalcSettings(hasCalcPr: true)
        if let raw = value("fullCalcOnLoad")?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            settings.fullCalcOnLoad = raw == "1" || raw == "true"
        }
        if let mode = value("calcMode")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !mode.isEmpty {
            settings.calcMode = mode
        }
        if let calcId = value("calcId")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !calcId.isEmpty {
            settings.calcId = calcId
        }
        return settings
    }

    static func summarize(formulaCount: Int, sharedCount: Int,
                          arrayCount: Int, calc: CalcSettings) -> Summary {
        let total = max(0, formulaCount)
        let shared = min(total, max(0, sharedCount))
        let array = min(total, max(0, arrayCount))
        if total == 0 {
            return Summary(formulaCount: 0, sharedCount: 0, arrayCount: 0,
                           cachedDisplayCount: 0, status: .noFormulas,
                           recalcOnOpen: calc.fullCalcOnLoad)
        }
        let mode = calc.calcMode?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let status: Status
        if mode == "manual" {
            status = .recalcManual
        } else if calc.fullCalcOnLoad {
            status = .recalcOnOpen
        } else {
            status = .cachedOnly
        }
        return Summary(formulaCount: total, sharedCount: shared, arrayCount: array,
                       cachedDisplayCount: total, status: status,
                       recalcOnOpen: calc.fullCalcOnLoad)
    }
}

/// 公式状态文案（v0.9.31 O-02）；三语由 Localizable 维护。
nonisolated enum SpreadsheetFormulaText {
    nonisolated static func label(_ summary: SpreadsheetFormulaCore.Summary) -> String {
        switch summary.status {
        case .noFormulas:
            return ""
        case .recalcManual:
            return String(format: String(localized:
                "Formulas: %lld cached values · manual calculation · Desire does not calculate formulas"),
                summary.formulaCount)
        case .recalcOnOpen:
            return String(format: String(localized:
                "Formulas: %lld cached values · recalculated on open in Excel/LibreOffice"),
                summary.formulaCount)
        case .cachedOnly:
            return String(format: String(localized:
                "Formulas: %lld cached values from file · Desire does not calculate formulas"),
                summary.formulaCount)
        }
    }

    nonisolated static func detail(_ summary: SpreadsheetFormulaCore.Summary) -> String {
        var parts = [String(localized: "The displayed numbers are cached values saved in the workbook. Desire never evaluates formulas; open it in Excel or LibreOffice to recalculate.")]
        if summary.sharedCount > 0 || summary.arrayCount > 0 {
            parts.append(String(format: String(localized:
                "Shared formulas: %lld · array formulas: %lld (read-only in Desire)."),
                summary.sharedCount, summary.arrayCount))
        }
        return parts.joined(separator: " ")
    }
}
