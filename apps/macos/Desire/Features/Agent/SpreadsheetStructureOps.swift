import Foundation

/// 表格结构编辑 UI 的纯逻辑（v0.9.24 ⑦-1，Foundation-only，进 harness）：
/// 选区 → 1-based 范围、A1 引用解析、把界面输入变成 `SpreadsheetStructureCore.Edit`
/// 并做前置校验（范围/宽度/行高/冻结/超链接目标）。真正的 XML 写回在
/// `SpreadsheetXLSXWriter.updateStructure`。
nonisolated enum SpreadsheetStructureOps {
    /// 1-based 闭区间（与 SpreadsheetStructureCore.Merge 一致）。
    struct CellRange: Equatable, Sendable {
        var firstRow: Int
        var firstCol: Int
        var lastRow: Int
        var lastCol: Int

        var isSingleCell: Bool { firstRow == lastRow && firstCol == lastCol }
        var ref: String {
            let a = SpreadsheetXLSXWriter.cellRef(row: firstRow, col: firstCol)
            let b = SpreadsheetXLSXWriter.cellRef(row: lastRow, col: lastCol)
            return a == b ? a : "\(a):\(b)"
        }
        var cellCount: Int { (lastRow - firstRow + 1) * (lastCol - firstCol + 1) }
    }

    /// 查看器的 0-based 选区锚点/终点 → 1-based 归一化范围（顺序无关）。
    static func range(anchorRow: Int, anchorCol: Int,
                      endRow: Int? = nil, endCol: Int? = nil) -> CellRange? {
        let r1 = min(anchorRow, endRow ?? anchorRow)
        let r2 = max(anchorRow, endRow ?? anchorRow)
        let c1 = min(anchorCol, endCol ?? anchorCol)
        let c2 = max(anchorCol, endCol ?? anchorCol)
        guard r1 >= 0, c1 >= 0 else { return nil }
        return CellRange(firstRow: r1 + 1, firstCol: c1 + 1,
                         lastRow: r2 + 1, lastCol: c2 + 1)
    }

    /// "B12"/"$B$12" → 1-based (row, col)；非法或越界返回 nil。
    static func parseCellRef(_ raw: String) -> (row: Int, col: Int)? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "$", with: "")
            .uppercased()
        guard !text.isEmpty else { return nil }
        var letters = ""
        var digits = ""
        for ch in text {
            if ch.isLetter, digits.isEmpty { letters.append(ch) }
            else if ch.isNumber { digits.append(ch) }
            else { return nil }
        }
        guard !letters.isEmpty, !digits.isEmpty, let row = Int(digits),
              row >= 1, row <= 1_048_576 else { return nil }
        var col = 0
        for scalar in letters.unicodeScalars {
            guard scalar.value >= 65, scalar.value <= 90 else { return nil }
            col = col * 26 + Int(scalar.value - 64)
            guard col <= 16_384 else { return nil }
        }
        return (row, col)
    }

    static func canonicalRef(_ raw: String) -> String? {
        guard let cell = parseCellRef(raw) else { return nil }
        return SpreadsheetXLSXWriter.cellRef(row: cell.row, col: cell.col)
    }

    static func mergeEdit(_ selection: CellRange) -> SpreadsheetStructureCore.Edit? {
        guard !selection.isSingleCell, selection.cellCount > 1 else { return nil }
        return .setMerge(firstRow: selection.firstRow, firstCol: selection.firstCol,
                         lastRow: selection.lastRow, lastCol: selection.lastCol)
    }

    static func unmergeEdit(selection: CellRange,
                            structure: SpreadsheetStructureCore.Structure)
        -> SpreadsheetStructureCore.Edit? {
        guard let merge = structure.merges.first(where: {
            $0.contains(row: selection.firstRow, col: selection.firstCol)
        }) else { return nil }
        return .unmerge(row: merge.firstRow, col: merge.firstCol)
    }

    static func columnWidthEdit(col0: Int, text: String) -> (edit: SpreadsheetStructureCore.Edit?, error: String?) {
        guard col0 >= 0, col0 < 16_384 else { return (nil, "Column is out of range") }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let width = Double(trimmed), width.isFinite, width >= 0, width <= 255 else {
            return (nil, "Column width must be a number from 0 to 255")
        }
        return (.setColumnWidth(index: col0 + 1, width: width), nil)
    }

    static func clearColumnWidthEdit(col0: Int) -> SpreadsheetStructureCore.Edit? {
        guard col0 >= 0, col0 < 16_384 else { return nil }
        return .setColumnWidth(index: col0 + 1, width: nil)
    }

    static func rowHeightEdit(row0: Int, text: String) -> (edit: SpreadsheetStructureCore.Edit?, error: String?) {
        guard row0 >= 0, row0 < 1_048_576 else { return (nil, "Row is out of range") }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let height = Double(trimmed), height.isFinite, height >= 0, height <= 409 else {
            return (nil, "Row height must be a number from 0 to 409")
        }
        return (.setRowHeight(row: row0 + 1, height: height), nil)
    }

    static func clearRowHeightEdit(row0: Int) -> SpreadsheetStructureCore.Edit? {
        guard row0 >= 0, row0 < 1_048_576 else { return nil }
        return .setRowHeight(row: row0 + 1, height: nil)
    }

    static func freezeEdit(rowsText: String, colsText: String)
        -> (edit: SpreadsheetStructureCore.Edit?, error: String?) {
        let rowsTrim = rowsText.trimmingCharacters(in: .whitespacesAndNewlines)
        let colsTrim = colsText.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = rowsTrim.isEmpty ? 0 : Int(rowsTrim)
        let cols = colsTrim.isEmpty ? 0 : Int(colsTrim)
        guard let rows, let cols, rows >= 0, cols >= 0,
              rows <= 1_048_575, cols <= 16_383 else {
            return (nil, "Frozen rows/columns must be non-negative integers")
        }
        return (.setFreeze(rows: rows, columns: cols), nil)
    }

    /// 超链接目标：http(s) 或 mailto；其它拒绝（内部跳转需改 core，本版不做）。
    static func isSafeHyperlinkTarget(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains("\n"), !t.contains("\r") else { return false }
        let lower = t.lowercased()
        return lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:")
    }

    static func hyperlinkEdit(selection: CellRange, target: String)
        -> (edit: SpreadsheetStructureCore.Edit?, error: String?) {
        let ref = SpreadsheetXLSXWriter.cellRef(row: selection.firstRow, col: selection.firstCol)
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSafeHyperlinkTarget(trimmed) else {
            return (nil, "Link must start with http://, https:// or mailto:")
        }
        return (.addHyperlink(ref: ref, target: trimmed, tooltip: nil), nil)
    }

    static func removeHyperlinkEdit(selection: CellRange) -> SpreadsheetStructureCore.Edit {
        .removeHyperlink(ref: SpreadsheetXLSXWriter.cellRef(row: selection.firstRow, col: selection.firstCol))
    }

    /// 人类可读摘要（sheet 确认/错误提示/测试共用）。
    static func preview(_ edit: SpreadsheetStructureCore.Edit) -> String {
        switch edit {
        case let .setMerge(firstRow, firstCol, lastRow, lastCol):
            let a = SpreadsheetXLSXWriter.cellRef(row: firstRow, col: firstCol)
            let b = SpreadsheetXLSXWriter.cellRef(row: lastRow, col: lastCol)
            return "Merge \(a):\(b)"
        case let .unmerge(row, col):
            return "Unmerge \(SpreadsheetXLSXWriter.cellRef(row: row, col: col))"
        case let .setColumnWidth(index, width):
            if let width { return "Column \(index) width = \(width)" }
            return "Clear width of column \(index)"
        case let .setRowHeight(row, height):
            if let height { return "Row \(row) height = \(height)" }
            return "Clear height of row \(row)"
        case let .setFreeze(rows, columns):
            return "Freeze \(rows) row(s), \(columns) column(s)"
        case let .addHyperlink(ref, target, _):
            return "Link \(ref) → \(target)"
        case let .removeHyperlink(ref):
            return "Remove link at \(ref)"
        }
    }
}
