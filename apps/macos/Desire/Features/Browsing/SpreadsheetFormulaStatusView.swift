import SwiftUI

/// 表格公式缓存/重算状态提示（v0.9.31 O-02）：Viewer 与离屏快照共用。
struct SpreadsheetFormulaStatusView: View {
    let summary: SpreadsheetFormulaCore.Summary

    var body: some View {
        if summary.status != .noFormulas {
            HStack(spacing: 4) {
                Image(systemName: "function")
                    .font(.system(size: 9))
                Text(SpreadsheetFormulaText.label(summary))
                    .font(.system(size: 10))
                    .lineLimit(1)
            }
            .foregroundStyle(summary.recalcOnOpen ? Color.secondary : Color.orange)
            .help(SpreadsheetFormulaText.detail(summary))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("spreadsheet.formula.status")
            .accessibilityValue(summary.status.rawValue)
        }
    }
}
