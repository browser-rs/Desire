import SwiftUI

/// XLSX 工作表结构编辑 sheet（v0.9.24 ⑦-1）：合并/取消合并、列宽与隐藏、
/// 行高、冻结窗格、超链接。输入校验走 `SpreadsheetStructureOps`；真正的
/// 写回/`.bak`/`unzip -t`/刷新在查看器的 `onApply` 回调。
struct SpreadsheetStructureSheet: View {
    let sheetName: String
    let structure: SpreadsheetStructureCore.Structure
    let selection: SpreadsheetStructureOps.CellRange?
    /// 返回 nil = 已写入；否则错误文案（sheet 保持打开）。
    var onApply: (SpreadsheetStructureCore.Edit) -> String?
    @Environment(\.dismiss) private var dismiss

    @State private var widthText: String
    @State private var rowHeightText: String
    @State private var freezeRowsText: String
    @State private var freezeColsText: String
    @State private var linkText: String
    @State private var errorText: String?

    init(sheetName: String,
         structure: SpreadsheetStructureCore.Structure,
         selection: SpreadsheetStructureOps.CellRange?,
         onApply: @escaping (SpreadsheetStructureCore.Edit) -> String?) {
        self.sheetName = sheetName
        self.structure = structure
        self.selection = selection
        self.onApply = onApply
        let col = selection.map { $0.firstCol - 1 }
        let row = selection.map { $0.firstRow - 1 }
        let currentColumn = col.flatMap { c in structure.columns.first { $0.index == c + 1 } }
        let currentHeight = row.flatMap { structure.rowHeights[$0 + 1] }
        let ref = selection.map {
            SpreadsheetXLSXWriter.cellRef(row: $0.firstRow, col: $0.firstCol)
        }
        let existingLink = ref.flatMap { r in
            structure.hyperlinks.first { $0.ref == r && !$0.internalLink }
        }
        _widthText = State(initialValue: currentColumn?.width.map { Self.number($0) } ?? "8.43")
        _rowHeightText = State(initialValue: currentHeight.map { Self.number($0) } ?? "15")
        _freezeRowsText = State(initialValue: String(structure.frozenRows))
        _freezeColsText = State(initialValue: String(structure.frozenColumns))
        _linkText = State(initialValue: existingLink?.target ?? "")
    }

    private static func number(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.2f", value)
    }

    private var selectionLabel: String {
        selection?.ref ?? String(localized: "Select a cell first")
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "tablecells",
            title: String(localized: "Sheet Structure"),
            subtitle: sheetName,
            width: 600,
            height: 620,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(String(localized: "Selection:"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Text(selectionLabel)
                                    .font(.system(size: 11, design: .monospaced))
                            }
                            Text(String(localized: "Merged ranges: \(structure.merges.count) · Frozen rows/cols: \(structure.frozenRows)/\(structure.frozenColumns) · Links: \(structure.hyperlinks.count)"))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Button(String(localized: "Merge Cells")) {
                                    apply {
                                        guard let range = selection,
                                              let edit = SpreadsheetStructureOps.mergeEdit(range) else {
                                            return (nil, String(localized: "Select two or more cells to merge"))
                                        }
                                        return (edit, nil)
                                    }
                                }
                                .disabled(selection == nil || selection?.isSingleCell == true)
                                Button(String(localized: "Unmerge")) {
                                    apply {
                                        guard let range = selection,
                                              let edit = SpreadsheetStructureOps.unmergeEdit(
                                                selection: range, structure: structure) else {
                                            return (nil, String(localized: "No merged range contains the selected cell"))
                                        }
                                        return (edit, nil)
                                    }
                                }
                                .disabled(selection == nil
                                          || SpreadsheetStructureOps.unmergeEdit(selection: selection ?? .init(
                                            firstRow: 1, firstCol: 1, lastRow: 1, lastCol: 1),
                                            structure: structure) == nil)
                                Spacer()
                            }
                            Text(String(localized: "Merging keeps only the top-left cell's value visible; other cell contents stay in the file."))
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(String(localized: "Column width"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                TextField("8.43", text: $widthText)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(width: 70)
                                Button(String(localized: "Apply Column")) {
                                    apply {
                                        guard let range = selection else {
                                            return (nil, String(localized: "Select a cell in the column first"))
                                        }
                                        let parsed = SpreadsheetStructureOps.columnWidthEdit(
                                            col0: range.firstCol - 1, text: widthText)
                                        if let edit = parsed.edit { return (edit, nil) }
                                        return (nil, parsed.error ?? String(localized: "Invalid width"))
                                    }
                                }
                                .disabled(selection == nil)
                                Button(String(localized: "Clear Width")) {
                                    apply {
                                        guard let range = selection,
                                              let edit = SpreadsheetStructureOps.clearColumnWidthEdit(
                                                col0: range.firstCol - 1) else {
                                            return (nil, String(localized: "Select a cell in the column first"))
                                        }
                                        return (edit, nil)
                                    }
                                }
                                .disabled(selection == nil)
                                Spacer(minLength: 0)
                            }
                            HStack(spacing: 8) {
                                Text(String(localized: "Row height"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                TextField("15", text: $rowHeightText)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(width: 70)
                                Button(String(localized: "Apply Row")) {
                                    apply {
                                        guard let range = selection else {
                                            return (nil, String(localized: "Select a cell in the row first"))
                                        }
                                        let parsed = SpreadsheetStructureOps.rowHeightEdit(
                                            row0: range.firstRow - 1, text: rowHeightText)
                                        if let edit = parsed.edit { return (edit, nil) }
                                        return (nil, parsed.error ?? String(localized: "Invalid height"))
                                    }
                                }
                                .disabled(selection == nil)
                                Button(String(localized: "Clear Height")) {
                                    apply {
                                        guard let range = selection,
                                              let edit = SpreadsheetStructureOps.clearRowHeightEdit(
                                                row0: range.firstRow - 1) else {
                                            return (nil, String(localized: "Select a cell in the row first"))
                                        }
                                        return (edit, nil)
                                    }
                                }
                                .disabled(selection == nil)
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(String(localized: "Freeze"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Text(String(localized: "Rows"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                TextField("0", text: $freezeRowsText)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(width: 46)
                                Text(String(localized: "Columns"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                TextField("0", text: $freezeColsText)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(width: 46)
                                Button(String(localized: "Apply Freeze")) {
                                    apply {
                                        let parsed = SpreadsheetStructureOps.freezeEdit(
                                            rowsText: freezeRowsText, colsText: freezeColsText)
                                        if let edit = parsed.edit { return (edit, nil) }
                                        return (nil, parsed.error ?? String(localized: "Invalid freeze values"))
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            HStack(spacing: 8) {
                                Text(String(localized: "Hyperlink"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                TextField("https://…", text: $linkText)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11))
                                    .frame(width: 260)
                                Button(String(localized: "Apply Link")) {
                                    apply {
                                        guard let range = selection else {
                                            return (nil, String(localized: "Select a cell first"))
                                        }
                                        let parsed = SpreadsheetStructureOps.hyperlinkEdit(
                                            selection: range, target: linkText)
                                        if let edit = parsed.edit { return (edit, nil) }
                                        return (nil, parsed.error ?? String(localized: "Invalid link"))
                                    }
                                }
                                .disabled(selection == nil)
                                Button(String(localized: "Remove Link")) {
                                    apply {
                                        guard let range = selection else {
                                            return (nil, String(localized: "Select a cell first"))
                                        }
                                        return (SpreadsheetStructureOps.removeHyperlinkEdit(selection: range), nil)
                                    }
                                }
                                .disabled(selection == nil)
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Done")) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                }
            }
        )
    }

    private func apply(_ build: () -> (edit: SpreadsheetStructureCore.Edit?, error: String?)) {
        let built = build()
        guard let edit = built.edit else {
            errorText = built.error ?? String(localized: "Invalid value")
            return
        }
        if let error = onApply(edit) {
            errorText = error
        } else {
            errorText = nil
            dismiss()
        }
    }
}
