import AppKit
import CryptoKit
import UniformTypeIdentifiers
import SwiftUI
import WebKit

private typealias PaneCore = SpreadsheetPaneLayoutCore

/// 触发 Viewer 重算四区布局的输入签名（不含单元格内容；内容由渲染直接读 buffer）。
private struct PaneLayoutKey: Equatable {
    let path: String
    let sheetIndex: Int
    let rowCount: Int
    let columnCount: Int
    let isXLSX: Bool
    let structure: SpreadsheetStructureCore.Structure?
    let sortColumn: Int?
    let sortAscending: Bool
    let filterText: String
    let columnWidths: [Int: CGFloat]
    let rowNumbers: [Int]
    let revision: Int
}

/// 表格直开查看/编辑器（v0.8.12 旗舰 A）：CSV/TSV/XLSX 拖入即网格视图。
/// 读取复用 SpreadsheetReader；编辑/排序/筛选/保存走 SpreadsheetBuffer。
/// 大表首屏只物化可视区附近行（窗口截取），⌘S 保存（.bak 快照 + 原子写）。
struct SpreadsheetViewerView: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    let fileURL: URL
    let fileName: String
    let onBack: () -> Void

    @State private var buffer: SpreadsheetBuffer?
    @State private var canUndo = false
    @State private var canRedo = false
    @State private var loadError: String?
    @State private var isXLSX = false
    /// 视图层状态：排序（列下标，nil = 原序）/筛选关键字/跳转文本。
    @State private var sortColumn: Int?
    @State private var sortAscending = true
    @State private var filterText = ""
    @State private var jumpText = ""
    @State private var editingCell: SpreadsheetBuffer.CellRef?
    @State private var editingDraft = ""
    @State private var hasUnsavedChanges = false
    @State private var statusNote: String?
    @State private var selectedRow: Int?
    /// xlsx 多工作表（v0.8.13）：清单 + 当前选中 index（1-based）。
    @State private var sheets: [(index: Int, name: String)] = []
    @State private var sheetRefs: [XLSXSheetStructureCore.SheetRef] = []
    @State private var allSheetsHidden = false
    @State private var activeSheetIndex = 1
    /// 原生图表（v0.9.16 ⑦-1）：只读预览，不参与编辑/保存。
    @State private var chartCards: [XLSXChartReader.Card] = []
    @State private var chartsLoadedFor: URL?
    /// 每表各自的编辑缓冲（v0.9.3 表格写出）：切表不丢未保存编辑；
    /// 保存 .xlsx 时只写脏表、其余表原样保留。
    @State private var sheetBuffers: [Int: SpreadsheetBuffer] = [:]
    /// 打开时的行快照（v0.9.4 件 7-2）：保存时用来保留未编辑格的公式/样式。
    @State private var originalBuffers: [Int: SpreadsheetBuffer] = [:]
    /// 每表公式（v0.9.6 件 7-1）：key = 大写 A1 引用；值仍是缓存值。
    @State private var sheetFormulas: [Int: [String: SpreadsheetReader.CellFormula]] = [:]
    /// 每表物理行号（v0.9.19 F8）：省略空行的表里，位置 r ≠ 行号——行标签、
    /// 公式查找与写回都走这张映射。
    @State private var sheetRowNumbers: [Int: [Int]] = [:]
    /// 每表按数字格式渲染的显示值（v0.9.8 件 ⑦-1）；原始值仍在 buffer.rows。
    @State private var sheetDisplayRows: [Int: [[String]]] = [:]
    /// 每表结构（v0.9.19 ⑦-1）：合并/列宽/行高/冻结/超链接。
    @State private var sheetStructures: [Int: SpreadsheetStructureCore.Structure?] = [:]
    /// 每表 workbook calcPr/公式缓存状态（v0.9.31 O-02）。
    @State private var sheetCalcSettings: [Int: SpreadsheetFormulaCore.CalcSettings] = [:]
    /// 条件格式（v0.9.22 ⑦-1）：规则 + 整表数值（min/max/前 N 项求值用）。
    @State private var sheetConditional: [Int: [XlsxConditionalCore.Rule]] = [:]
    /// 条件格式编辑 sheet（v0.9.23 ⑦-1 写回）。
    @State private var showConditionalSheet = false
    /// 结构编辑 sheet（v0.9.24 ⑦-1）。
    @State private var showStructureSheet = false
    @State private var showPreflight = false
    @State private var showCleanup = false
    @State private var showBackupHistory = false
    @State private var sheetConditionalValues: [Int: [Double]] = [:]
    /// 用公式文本替代缓存值显示。
    @State private var showFormulas = false
    @State private var dirtySheets: Set<Int> = []
    /// 载入上限命中（v0.9.5）：xlsx 保存按格补丁会保留未载入部分；CSV/TSV
    /// 没有原 XML 可保，保存会被阻止，避免把 5000 行后的内容写没。
    @State private var rowCapHit = false
    @State private var columnCapHit = false
    /// 选区（v0.8.14 融合）：锚点格 + ⇧点扩展的终点（nil = 单格选区）。
    @State private var selectionAnchor: SpreadsheetBuffer.CellRef?
    @State private var selectionEnd: SpreadsheetBuffer.CellRef?
    /// 列宽覆盖（列下标 → 宽度）：拖表头右缘调整，按文件+工作表记忆。
    @State private var columnWidths: [Int: CGFloat] = [:]
    @State private var dragColumn: Int?
    @State private var dragBaseWidth: CGFloat = 0
    /// 四区冻结窗格布局（v0.9.30 ⑦-1）：缓存 Prepared/Frame，诊断口读同一份。
    @StateObject private var paneModel = SpreadsheetPaneModel()
    @State private var paneRevision = 0
    @State private var paneHasBodyRows = true
    /// CSV/TSV 读取方言（v0.9.46 O-21）：保存按原分隔符/编码/BOM/换行写回。
    @State private var activeTextDialect: SpreadsheetTextDialectCore.SpreadsheetTextDialect?
    /// 每表保护状态（v0.9.51 O-24）：保护表只读，写前 fail-closed。
    @State private var sheetProtections: [Int: XLSXSheetProtectionCore.SheetProtection] = [:]

    private var activeSheetProtected: Bool {
        sheetProtections[activeSheetIndex]?.isEnabled == true
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            toolbar
            if activeSheetProtected {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.orange)
                    Text(String(localized: "This worksheet is protected — read-only here."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Color.orange.opacity(0.08))
                .accessibilityIdentifier("spreadsheet.protectedBanner")
            }
            if allSheetsHidden {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(String(localized: "No visible worksheets in this workbook. Use the sheet menu to unhide one before editing."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Color.orange.opacity(0.08))
                .accessibilityIdentifier("spreadsheet.sheet.allHiddenBanner")
            }
            if sheetRefs.count > 1 || allSheetsHidden {
                sheetTabs
            }
            if !chartCards.isEmpty {
                chartsStrip
            }
            if let buffer {
                grid(buffer)
            } else if let loadError {
                errorPane(loadError)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            statusBar
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .sheet(isPresented: $showConditionalSheet) {
            SpreadsheetConditionalSheet(
                sheetName: sheets.first { $0.index == activeSheetIndex }?.name
                    ?? "Sheet\(activeSheetIndex)",
                rules: sheetConditional[activeSheetIndex] ?? [],
                suggestedSqref: selectedRangeSqref ?? "A1:A10",
                onApply: { adding, removing in
                    applyConditionalFormatting(adding: adding, removing: removing)
                })
        }
        .sheet(isPresented: $showStructureSheet) {
            SpreadsheetStructureSheet(
                sheetName: sheets.first { $0.index == activeSheetIndex }?.name
                    ?? "Sheet\(activeSheetIndex)",
                structure: activeStructure ?? SpreadsheetStructureCore.Structure(),
                selection: selectedStructureRange,
                onApply: { edit in applyStructureEdit(edit) })
        }
        .sheet(isPresented: $showPreflight) {
            OfficePreflightSheet(initialPath: fileURL.path) { showPreflight = false }
        }
        .sheet(isPresented: $showCleanup) {
            OfficeCleanupSheet(path: fileURL.path)
        }
        .sheet(isPresented: $showBackupHistory) {
            OfficeBackupHistorySheet(targetURL: fileURL, onRestored: {
                sheetBuffers = [:]
                originalBuffers = [:]
                sheetFormulas = [:]
                sheetStructures = [:]
                sheetDisplayRows = [:]
                sheetCalcSettings = [:]
                sheetProtections = [:]
                dirtySheets = []
                hasUnsavedChanges = false
                load()
                rebuildPaneLayout()
            })
        }
        .onAppear {
            configurePaneDiagnostics()
            load()
            rebuildPaneLayout()
        }
        .onChange(of: fileURL) { _, _ in
            sheetBuffers = [:]
            dirtySheets = []
            originalBuffers = [:]
            sheetFormulas = [:]
            sheetDisplayRows = [:]
            sheetCalcSettings = [:]
            sheetProtections = [:]
            showFormulas = false
            rowCapHit = false
            columnCapHit = false
            activeTextDialect = nil
            activeSheetIndex = 1
            hasUnsavedChanges = false
            sortColumn = nil
            sortAscending = true
            filterText = ""
            selectedRow = nil
            selectionAnchor = nil
            selectionEnd = nil
            editingCell = nil
            paneRevision += 1
            load()
            rebuildPaneLayout()
        }
        .onChange(of: paneLayoutKey) { _, _ in rebuildPaneLayout() }
    }

    // MARK: - 加载

    private func load() {
        loadError = nil
        paneRevision += 1
        let ext = fileURL.pathExtension.lowercased()
        isXLSX = ext == "xlsx"
        if isXLSX {
            let refs = SpreadsheetReader.sheetRefs(of: fileURL)
            if refs.isEmpty {
                let fallback = SpreadsheetReader.sheetList(of: fileURL)
                sheetRefs = fallback.map { XLSXSheetStructureCore.SheetRef(
                    relationshipID: "", sheetID: $0.index, name: $0.name,
                    partPath: "xl/worksheets/sheet\($0.index).xml", ordinal: $0.index) }
                sheets = fallback
                allSheetsHidden = false
            } else {
                sheetRefs = refs
                let visible = refs.filter { $0.visibility == .visible }
                sheets = visible.map { (index: $0.ordinal, name: $0.name) }
                allSheetsHidden = visible.isEmpty
                if !visible.contains(where: { $0.ordinal == activeSheetIndex }) {
                    activeSheetIndex = visible.first?.ordinal ?? refs.first?.ordinal ?? 1
                }
            }
            activeTextDialect = nil
            if chartsLoadedFor != fileURL {
                chartsLoadedFor = fileURL
                let url = fileURL
                DispatchQueue.global(qos: .utility).async {
                    let cards = XLSXChartReader.cards(for: url)
                    DispatchQueue.main.async {
                        guard chartsLoadedFor == url else { return }
                        chartCards = cards
                    }
                }
            }
        } else {
            sheets = []
            sheetRefs = []
            allSheetsHidden = false
            chartCards = []
            chartsLoadedFor = nil
        }
        // 本次会话里加载/编辑过的表直接用缓存——切工作表不丢未保存编辑。
        if let cached = sheetBuffers[activeSheetIndex] {
            buffer = cached
            if !isXLSX, activeTextDialect == nil {
                activeTextDialect = SpreadsheetTextDialectCore.defaultDialect(
                    forExtension: ext)
            }
            canUndo = !cached.undoStack.isEmpty
            canRedo = !cached.redoStack.isEmpty
            selectionAnchor = nil
            selectionEnd = nil
            loadColumnWidths(structureOverride: sheetStructures[activeSheetIndex] ?? nil)
            paneRevision += 1
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let sheet: SpreadsheetReader.Sheet?
            let limits = SpreadsheetLimitsCore.readLimits(isXLSX: ext == "xlsx")
            if ext == "xlsx" {
                sheet = SpreadsheetReader.readXLSX(from: fileURL, sheetIndex: activeSheetIndex,
                                                   maxRows: limits.maxRows, maxCols: limits.maxCols)
            } else {
                sheet = SpreadsheetReader.readCSV(from: fileURL, maxRows: limits.maxRows,
                                                  maxCols: limits.maxCols)
            }
            DispatchQueue.main.async {
                guard let sheet else {
                    loadError = String(localized: "Could not read this table.")
                    return
                }
                let loaded = SpreadsheetBuffer(rows: sheet.rows)
                buffer = loaded
                sheetBuffers[activeSheetIndex] = loaded
                originalBuffers[activeSheetIndex] = loaded
                if !isXLSX {
                    activeTextDialect = sheet.textDialect
                        ?? SpreadsheetTextDialectCore.defaultDialect(forExtension: ext)
                }
                sheetFormulas[activeSheetIndex] = sheet.formulas
                sheetRowNumbers[activeSheetIndex] = sheet.rowNumbers
                sheetStructures[activeSheetIndex] = sheet.structure
                sheetCalcSettings[activeSheetIndex] = sheet.calcSettings
                sheetConditional[activeSheetIndex] = sheet.conditional
                if let protection = sheet.protection {
                    sheetProtections[activeSheetIndex] = protection
                } else {
                    sheetProtections.removeValue(forKey: activeSheetIndex)
                }
                let numericValues = sheet.rows.flatMap { row in
                    row.compactMap { XlsxConditionalCore.number($0) }
                }
                sheetConditionalValues[activeSheetIndex] =
                    Array(numericValues.prefix(200_000))
                if let display = sheet.displayRows {
                    sheetDisplayRows[activeSheetIndex] = display
                } else {
                    sheetDisplayRows.removeValue(forKey: activeSheetIndex)
                }
                rowCapHit = sheet.truncatedRows > 0
                    || SpreadsheetLimitsCore.rowCapHit(rowCount: sheet.rows.count)
                columnCapHit = SpreadsheetLimitsCore.columnCapHit(
                    columnCount: sheet.rows.first?.count ?? 0)
                canUndo = false
                canRedo = false
                selectionAnchor = nil
                selectionEnd = nil
                loadColumnWidths(structureOverride: sheet.structure)
                paneRevision += 1
            }
        }
    }

    // MARK: - 保存（.bak 快照 + 原子写）

    private func save() {
        _ = saveWithResult()
    }

    /// 真实保存路径（v0.9.46 O-21）：CSV/TSV 先按读取方言编码（失败零写：
    /// 不建 .bak、不改源文件），成功再用 Data 原子写回；xlsx 分支保持不变。
    @discardableResult
    private func saveWithResult() -> [String: Any] {
        guard let buffer else {
            return ["ok": false, "saved": false, "code": "no-buffer"]
        }
        sheetBuffers[activeSheetIndex] = buffer
        let ext = fileURL.pathExtension.lowercased()
        // CSV/TSV 没有原始 XML 可做"只改编辑格"的补丁；超过查看上限时整表
        // 重写会把未载入的行/列写没。xlsx 走按格补丁，未载入部分原样保留。
        switch SpreadsheetLimitsCore.savePolicy(isXLSX: isXLSX,
                                                rowCapHit: rowCapHit,
                                                columnCapHit: columnCapHit) {
        case .blockedCSVOverflow, .blockedColumnOverflow:
            flash(String(localized: "This table is larger than the editable view; saving is blocked to avoid data loss."))
            return ["ok": false, "saved": false, "code": "save-blocked"]
        case .allowed:
            break
        }
        // 新方言编码在创建 .bak / 写文件之前完成：不可表示内容拒绝保存且零写。
        let dialect = activeTextDialect
            ?? SpreadsheetTextDialectCore.defaultDialect(forExtension: ext)
        var encodedData: Data?
        if !isXLSX {
            guard let data = SpreadsheetTextDialectCore.encode(
                rows: buffer.rows, dialect: dialect) else {
                let encodingName = dialect.encoding == .gb18030 ? "GB18030" : "UTF-8"
                let message = String(format: String(
                    localized: "Some cells cannot be saved in the source encoding (%@); file not saved"),
                    encodingName)
                flash(message)
                return ["ok": false, "saved": false, "code": "encoding-unsupported",
                        "error": "Error: encoding-unsupported",
                        "message": message, "dialect": SpreadsheetTextDialectCore.bridgeJSON(dialect)]
            }
            encodedData = data
        }
        if isXLSX {
            // O-24：保护表任何脏改动都拒绝（零写、无 .bak），先于公式/备份检查。
            for index in dirtySheets {
                if sheetProtections[index]?.isEnabled == true {
                    let message = String(localized: "This worksheet is protected — changes are read-only here.")
                    flash(message)
                    return ["ok": false, "saved": false, "code": "sheet-protected",
                            "scope": "sheet", "error": "Error: sheet-protected", "message": message]
                }
            }
            for index in dirtySheets {
                if sheetProtections[index] == nil {
                    let probe = SpreadsheetReader.readXLSX(from: fileURL, sheetIndex: index,
                                                           maxRows: 1, maxCols: 1)
                    if probe?.isProtected == true {
                        let message = String(localized: "This worksheet is protected — changes are read-only here.")
                        flash(message)
                        return ["ok": false, "saved": false, "code": "sheet-protected",
                                "scope": "sheet", "error": "Error: sheet-protected", "message": message]
                    }
                }
            }
            // 共享/数组公式首版只读：先给出具体格号，别让按格补丁写坏整组语义。
            for index in dirtySheets {
                guard let rows = sheetBuffers[index]?.rows,
                      let original = originalBuffers[index]?.rows,
                      let formulas = sheetFormulas[index] else { continue }
                let changed = SpreadsheetXLSXWriter.changedRefs(
                    rows: rows, originalRows: original, rowNumbers: sheetRowNumbers[index])
                if let locked = changed.first(where: {
                    formulas[$0]?.shared == true || formulas[$0]?.array == true
                }) {
                    flash(String(localized: "Shared/array formulas are read-only (\(locked)); edit that cell in Excel."))
                    return ["ok": false, "saved": false, "code": "formula-read-only"]
                }
            }
        }
        var receipt: OfficeBackupHistoryService.BackupReceipt?
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: fileURL.path) {
                if isXLSX {
                    switch OfficeBackupHistoryService.beginBackup(for: fileURL) {
                    case .failure(let error):
                        flash(String(format: String(localized: "Save failed: %@"), error.rawValue))
                        return ["ok": false, "saved": false, "code": "backup-failed",
                                "error": error.rawValue]
                    case .success(let value):
                        receipt = value
                    }
                } else {
                    let backup = fileURL.deletingPathExtension()
                        .appendingPathExtension(fileURL.pathExtension + ".bak")
                    try? fm.removeItem(at: backup)
                    try fm.copyItem(at: fileURL, to: backup)
                }
            }
            switch ext {
            case "xlsx":
                let edited = dirtySheets.compactMap {
                    index -> (index: Int, rows: [[String]], originalRows: [[String]]?,
                              rowNumbers: [Int]?)? in
                    guard let sheet = sheetBuffers[index] else { return nil }
                    return (index, sheet.rows, originalBuffers[index]?.rows,
                            sheetRowNumbers[index])
                }
                guard !edited.isEmpty else {
                    if let receipt { OfficeBackupHistoryService.rollbackBackup(receipt) }
                    flash(String(localized: "No changes to save"))
                    return ["ok": true, "saved": false, "code": "no-changes"]
                }
                guard SpreadsheetXLSXWriter.update(file: fileURL, sheets: edited) else {
                    if let receipt { OfficeBackupHistoryService.rollbackBackup(receipt) }
                    flash(String(localized: "Save failed: this workbook could not be updated in place. Use Export as xlsx (values only)."))
                    return ["ok": false, "saved": false, "code": "update-failed"]
                }
                if let receipt { OfficeBackupHistoryService.commitBackup(receipt) }
                var calc = sheetCalcSettings[activeSheetIndex] ?? .init()
                calc.hasCalcPr = true
                calc.fullCalcOnLoad = true
                sheetCalcSettings[activeSheetIndex] = calc
            default:
                guard let encodedData else {
                    return ["ok": false, "saved": false, "code": "encoding-unsupported"]
                }
                try encodedData.write(to: fileURL, options: .atomic)
            }
            hasUnsavedChanges = false
            dirtySheets.removeAll()
            originalBuffers = sheetBuffers
            if isXLSX {
                flash(String(localized: "Saved (backup: .\(ext).bak)"))
                return ["ok": true, "saved": true]
            }
            activeTextDialect = dialect
            let encodingName = dialect.encoding == .gb18030 ? "GB18030" : "UTF-8"
            let bomText = dialect.hasUTF8BOM ? " BOM" : ""
            let newlineName = dialect.newline.rawValue.uppercased()
            let summary = "\(SpreadsheetTextDialectCore.delimiterLabel(dialect.delimiter)), \(encodingName)\(bomText), \(newlineName)"
            flash(String(localized: "Saved (\(summary); backup: .\(ext).bak)"))
            var out: [String: Any] = [
                "ok": true, "saved": true,
                "dialect": SpreadsheetTextDialectCore.bridgeJSON(dialect),
            ]
            out["summary"] = summary
            return out
        } catch {
            if let receipt { OfficeBackupHistoryService.rollbackBackup(receipt) }
            flash(String(localized: "Save failed: \(error.localizedDescription)"))
            return ["ok": false, "saved": false, "code": "write-failed",
                    "error": "Error: write-failed"]
        }
    }

    /// 另存为 xlsx（v0.8.16 基础件 3）：SpreadsheetXLSXWriter 管道（只写值）。
    private func exportXLSX() {
        guard let buffer else { return }
        sheetBuffers[activeSheetIndex] = buffer
        let panel = NSSavePanel()
        panel.nameFieldStringValue =
            ((fileName as NSString).deletingPathExtension) + ".xlsx"
        panel.allowedContentTypes = [.init(filenameExtension: "xlsx") ?? .data]
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        // 导出全部工作表（已加载的用编辑缓冲，未加载的现读；值级、单次 5k 行上限）。
        let list: [(index: Int, name: String)] = sheetRefs.isEmpty
            ? (sheets.isEmpty ? [(index: 1, name: "Sheet1")] : sheets)
            : sheetRefs.map { (index: $0.ordinal, name: $0.name) }
        var payload: [(name: String, rows: [[String]])] = []
        for sheet in list {
            if let cached = sheetBuffers[sheet.index] {
                payload.append((sheet.name, cached.rows))
            } else if isXLSX,
                      let read = SpreadsheetReader.readXLSX(
                        from: fileURL, sheetIndex: sheet.index,
                        maxRows: SpreadsheetLimitsCore.viewerMaxRows,
                        maxCols: SpreadsheetLimitsCore.viewerMaxCols) {
                payload.append((sheet.name, read.rows))
            } else if !isXLSX,
                      let read = SpreadsheetReader.readCSV(
                        from: fileURL,
                        maxRows: SpreadsheetLimitsCore.viewerMaxRows,
                        maxCols: SpreadsheetLimitsCore.viewerMaxCols) {
                payload.append((sheet.name, read.rows))
            }
        }
        guard !payload.isEmpty else {
            flash(String(localized: "Export failed"))
            return
        }
        let ok = SpreadsheetXLSXWriter.write(sheets: payload, to: dest)
        flash(ok
            ? String(localized: "Exported → \(dest.lastPathComponent)")
            : String(localized: "Export failed"))
    }

    private func flash(_ text: String) {
        statusNote = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if statusNote == text { statusNote = nil }
        }
    }

    // MARK: - 子视图

    // MARK: - 原生图表（v0.9.16 ⑦-1）

    private var chartsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(chartCards) { card in
                    chartCard(card)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.7))
        .overlay(alignment: .bottom) { Divider() }
    }

    private func chartCard(_ card: XLSXChartReader.Card) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(card.title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(chartTypeLabel(card.type))
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Text(card.sheetName)
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            Canvas { context, size in
                drawChart(card, context: &context, size: size)
            }
            .frame(width: 220, height: 104)
            HStack(spacing: 8) {
                ForEach(card.series.prefix(3)) { series in
                    HStack(spacing: 3) {
                        Circle().fill(chartColor(for: series))
                            .frame(width: 5, height: 5)
                        Text(series.name)
                            .font(.system(size: 8.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(8)
        .frame(width: 236, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .stroke(Color.secondary.opacity(0.12), lineWidth: 1))
    }

    private func chartTypeLabel(_ type: XLSXChartCore.ChartType) -> String {
        switch type {
        case .bar: "Bar"
        case .line: "Line"
        case .pie: "Pie"
        case .area: "Area"
        case .scatter: "Scatter"
        }
    }

    private func chartColor(for series: XLSXChartReader.Series) -> Color {
        let colors: [Color] = [appAccent, .orange, .green, .purple, .pink, .teal]
        let index = chartCards.flatMap(\.series).firstIndex(of: series) ?? 0
        return colors[index % colors.count]
    }

    private func drawChart(_ card: XLSXChartReader.Card,
                           context: inout GraphicsContext,
                           size: CGSize) {
        let inset: CGFloat = 8
        let bounds = CGRect(x: inset, y: inset,
                            width: max(1, size.width - inset * 2),
                            height: max(1, size.height - inset * 2))
        let allValues = card.series.flatMap(\.values)
        let maxValue = max(1, allValues.max() ?? 1)
        let minValue = min(0, allValues.min() ?? 0)
        let span = max(1, maxValue - minValue)
        let count = max(1, card.series.map(\.values.count).max() ?? 1)
        let colors: [Color] = [appAccent, .orange, .green, .purple, .pink, .teal]
        switch card.type {
        case .pie:
            let values = card.series.first?.values ?? []
            let total = max(1, values.reduce(0) { $0 + max(0, $1) })
            var start = Angle.degrees(-90)
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            let radius = min(bounds.width, bounds.height) / 2
            for (index, value) in values.prefix(12).enumerated() {
                let sweep = Angle.degrees(360 * max(0, value) / total)
                var path = Path()
                path.move(to: center)
                path.addArc(center: center, radius: radius,
                            startAngle: start, endAngle: start + sweep,
                            clockwise: false)
                path.closeSubpath()
                context.fill(path, with: .color(colors[index % colors.count]))
                start += sweep
            }
        case .bar, .area:
            let groupWidth = bounds.width / CGFloat(count)
            let barWidth = max(1, groupWidth / CGFloat(max(1, card.series.count) + 1))
            for (seriesIndex, series) in card.series.prefix(6).enumerated() {
                for (index, value) in series.values.prefix(count).enumerated() {
                    let height = bounds.height * CGFloat((value - minValue) / span)
                    let rect = CGRect(
                        x: bounds.minX + CGFloat(index) * groupWidth
                            + CGFloat(seriesIndex) * barWidth,
                        y: bounds.maxY - height,
                        width: barWidth * 0.9, height: max(0.5, height))
                    context.fill(Path(rect),
                                 with: .color(colors[seriesIndex % colors.count]))
                }
            }
        case .line, .scatter:
            for (seriesIndex, series) in card.series.prefix(6).enumerated() {
                var path = Path()
                for (index, value) in series.values.prefix(count).enumerated() {
                    let x = bounds.minX
                        + bounds.width * CGFloat(index) / CGFloat(max(1, count - 1))
                    let y = bounds.maxY - bounds.height
                        * CGFloat((value - minValue) / span)
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
                context.stroke(path,
                               with: .color(colors[seriesIndex % colors.count]),
                               lineWidth: 1.5)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button { onBack() } label: {
                Label(String(localized: "Back to Page"), systemImage: "chevron.left")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(appAccent)
            Text(fileName)
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
            if hasUnsavedChanges {
                Text("Edited")
                    .font(.system(size: 9.5, weight: .medium))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.orange.opacity(0.15)))
                    .foregroundStyle(.orange)
            }
            Spacer(minLength: 8)
            Button {
                doUndo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(!canUndo)
            .keyboardShortcut("z", modifiers: .command)
            .help("Undo (⌘Z)")
            Button {
                doRedo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(!canRedo)
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .help("Redo (⌘⇧Z)")
            Button {
                save()
            } label: {
                Label(String(localized: "Save (⌘S)"), systemImage: "square.and.arrow.down")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(appAccent)
            .disabled(buffer == nil)
            .keyboardShortcut("s", modifiers: .command)
            Button {
                exportXLSX()
            } label: {
                Image(systemName: "tablecells")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(buffer == nil)
            .help(String(localized: "Export as xlsx…"))
            Button {
                printTable()
            } label: {
                Image(systemName: "printer")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(buffer == nil)
            .keyboardShortcut("p", modifiers: .command)
            .help(String(localized: "Print (⌘P)"))
            Button {
                showPreflight = true
            } label: {
                Image(systemName: "doc.badge.gearshape")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(String(localized: "Compatibility preflight"))
            .accessibilityIdentifier("office.preflight.open")
            if fileURL.pathExtension.lowercased() == "xlsx" {
                Button {
                    showCleanup = true
                } label: {
                    Image(systemName: "sparkles")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(String(localized: "Clean Copy"))
                .accessibilityIdentifier("office.cleanup.open")
                Button {
                    showBackupHistory = true
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(String(localized: "Backup History"))
                .accessibilityIdentifier("office.backupHistory.open")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
    }

    nonisolated private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// 打印（v0.8.14 基础件 2；v0.9.53 O-26 按 XLSX 打印区域/页面设置保真）：
    /// 解析 `_xlnm.Print_Area` / `_xlnm.Print_Titles` / pageSetup / pageMargins /
    /// printOptions → HTML table（thead 重复标题行）→ 隐藏 WKWebView → 系统打印面板；
    /// 无设置或非 xlsx 时与旧行为一致（全部已加载行、首行表头、默认网格线）。
    private func printTable() {
        guard let buffer else { return }
        var setup = XLSXPrintSetupCore.Setup()
        var warnings: [String] = []
        if isXLSX {
            let sheetName = sheets.first { $0.index == activeSheetIndex }?.name
                ?? "Sheet\(activeSheetIndex)"
            let parsed = SpreadsheetReader.printSetup(of: fileURL, sheetIndex: activeSheetIndex,
                                                      sheetName: sheetName)
            if let parsedSetup = parsed.setup {
                setup = parsedSetup
            }
            warnings = parsed.warnings
        }
        let values: [[String]]
        if isXLSX {
            // 首行约定：XLSX 用 buffer.rows（首行是表头）；physicalRowNumbers 对齐。
            values = buffer.rows
        } else {
            values = buffer.rows
        }
        let rowNumbers = sheetRowNumbers[activeSheetIndex] ?? []
        let source = XLSXPrintSetupCore.RowSource(values: values, physicalRowNumbers: rowNumbers)
        let table = XLSXPrintSetupCore.makeTable(source: source, setup: setup, firstRowIsHeader: true)
        let sectionName = sheets.first { $0.index == activeSheetIndex }?.name
            ?? fileURL.lastPathComponent
        let html = XLSXPrintSetupCore.printHTML(table: table, setup: setup,
                                                pageTitle: sectionName, defaultGridLines: true)
        let allWarnings = warnings + table.warnings
        if table.truncated || !allWarnings.isEmpty {
            statusNote = String(format: String(localized: "Print: %@"), allWarnings.joined(separator: " · "))
        }
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo.shared
        if setup.effectiveOrientation == "landscape" {
            info.orientation = .landscape
        } else if setup.orientation == "portrait" {
            info.orientation = .portrait
        }
        if let m = setup.margins {
            func pt(_ inches: Double) -> CGFloat {
                CGFloat(min(max(inches, 0), 3) * 72)
            }
            info.leftMargin = pt(m.left)
            info.rightMargin = pt(m.right)
            info.topMargin = pt(m.top)
            info.bottomMargin = pt(m.bottom)
        }
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let coordinator = PrintCoordinator(printInfo: info)
        printCoordinator = coordinator
        webView.navigationDelegate = coordinator
        webView.loadHTMLString(html, baseURL: nil)
        printWebView = webView
    }

    @State private var printWebView: WKWebView?
    @State private var printCoordinator: PrintCoordinator?

    private final class PrintCoordinator: NSObject, WKNavigationDelegate {
        let printInfo: NSPrintInfo

        init(printInfo: NSPrintInfo) {
            self.printInfo = printInfo
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                webView.printOperation(with: self.printInfo).run()
            }
        }
    }

    private var xlsxFreezeStatusText: String {
        let rows = activeStructure?.frozenRows ?? 0
        let cols = activeStructure?.frozenColumns ?? 0
        if rows == 0 && cols == 0 {
            return String(localized: "No frozen panes — row 1 scrolls with the data")
        }
        return String(format: String(localized: "Frozen %lld rows · %lld cols"), rows, cols)
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                TextField(String(localized: "Filter"), text: $filterText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .frame(width: 130)
            }
            HStack(spacing: 4) {
                Text("Go")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                TextField("A1", text: $jumpText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 60)
                    .onSubmit { jump() }
            }
            if isXLSX {
                Button {
                    showFormulas.toggle()
                } label: {
                    Label(String(localized: "Formulas"), systemImage: "function")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(showFormulas ? appAccent : Color.secondary)
                .help(String(localized: "Show formulas instead of cached results"))
                Text(String(localized: "XLSX: type = to write a formula; shared/array formulas are read-only"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
            if isXLSX {
                Text(xlsxFreezeStatusText)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("spreadsheet.freeze.status")
            }
            Spacer(minLength: 8)
            Button {
                chartSelectionWithAI()
            } label: {
                Label(String(localized: "Chart with AI"), systemImage: "chart.bar.xaxis")
                    .font(.system(size: 10.5, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(appAccent)
            .disabled(selectionAnchor == nil)
            .help(String(localized: "Send the selected cells to the Agent for a whiteboard chart"))
            if isXLSX {
                Menu {
                    Button(String(localized: "Bar Chart")) { insertNativeChart("bar") }
                    Button(String(localized: "Line Chart")) { insertNativeChart("line") }
                    Button(String(localized: "Pie Chart")) { insertNativeChart("pie") }
                } label: {
                    Label(String(localized: "Insert Chart"), systemImage: "chart.bar.doc.horizontal")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(selectionAnchor == nil)
                .help(String(localized: "Write a native Excel chart from the selected cells into a new copy of this file"))
                Button {
                    showConditionalSheet = true
                } label: {
                    Label(String(localized: "Conditional Formatting…"),
                          systemImage: "slider.horizontal.3")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.plain)
                .disabled(activeSheetProtected)
                .help(String(localized: "Add or remove conditional formatting rules and write them into the .xlsx"))
                Button {
                    showStructureSheet = true
                } label: {
                    Label(String(localized: "Structure…"),
                          systemImage: "tablecells")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.plain)
                .disabled(activeSheetProtected)
                .help(String(localized: "Merge cells, set column widths/row heights, freeze panes, or add a hyperlink"))
                Menu {
                    Button(String(localized: "No sort")) { sortColumn = nil }
                    Divider()
                    ForEach(0..<min(max(buffer?.columnCount ?? 0, 0), 80), id: \.self) { col in
                        Button(String(format: String(localized: "Column %lld ↑"), col + 1)) {
                            sortColumn = col
                            sortAscending = true
                        }
                        Button(String(format: String(localized: "Column %lld ↓"), col + 1)) {
                            sortColumn = col
                            sortAscending = false
                        }
                    }
                } label: {
                    Label(String(localized: "Sort"), systemImage: "arrow.up.arrow.down")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(String(localized: "Sort data rows by a column; frozen rows stay fixed"))
                .accessibilityIdentifier("spreadsheet.sort.menu")
            }
            if let sortColumn {
                Button {
                    self.sortColumn = nil
                } label: {
                    Label(String(localized: "Clear sort (col \(sortColumn + 1))"), systemImage: "arrow.up.arrow.down")
                        .font(.system(size: 10.5))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
    }

    // MARK: - Worksheet structure (v0.9.48 O-19)

    private func addSheet() {
        performSheetOp(.add(name: nil, after: activeSheetIndex), activeAfter: activeSheetIndex + 1)
    }

    private func duplicateSheet() {
        performSheetOp(.duplicate(activeSheetIndex, name: nil), activeAfter: activeSheetIndex + 1)
    }

    private var activeSheetRef: XLSXSheetStructureCore.SheetRef? {
        sheetRefs.first { $0.ordinal == activeSheetIndex }
    }

    private var hiddenSheetRefs: [XLSXSheetStructureCore.SheetRef] {
        sheetRefs.filter { $0.visibility != .visible }
    }

    private var canHideActiveSheet: Bool {
        guard let ref = activeSheetRef, ref.visibility == .visible else { return false }
        return sheetRefs.filter { $0.visibility == .visible }.count > 1
    }

    private func moveSheet(by delta: Int) {
        let to = activeSheetIndex + delta
        let total = max(sheetRefs.count, sheets.count)
        guard to >= 1, to <= total else { return }
        performSheetOp(.move(activeSheetIndex, to: to), activeAfter: to)
    }

    private func hideActiveSheet() {
        guard canHideActiveSheet else { return }
        let visible = sheetRefs.filter { $0.visibility == .visible }.map(\.ordinal).sorted()
        let next = visible.first(where: { $0 > activeSheetIndex })
            ?? visible.last(where: { $0 < activeSheetIndex })
            ?? activeSheetIndex
        performSheetOp(.hide(activeSheetIndex), activeAfter: next)
    }

    private func renameSheetPrompt() {
        guard let current = sheets.first(where: { $0.index == activeSheetIndex }) else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Rename Sheet")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = current.name
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Rename"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        performSheetOp(.rename(activeSheetIndex, name: field.stringValue), activeAfter: activeSheetIndex)
    }

    private func deleteSheetPrompt() {
        guard let current = sheets.first(where: { $0.index == activeSheetIndex }) else { return }
        // v0.9.52 O-25：删除前只读预检引用。引用会被改写为 #REF!；图表/透视等
        // 不支持载体直接提示且不删除（fail-closed）。
        var preview: XLSXFormulaRewriteCore.DeletePreview?
        if isXLSX {
            preview = try? XLSXSheetStructureService.previewDelete(path: fileURL.path, ordinal: activeSheetIndex)
        }
        if let preview, preview.unsupported != nil {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(format: String(localized: "Cannot safely delete worksheet “%@”"), current.name)
            alert.informativeText = String(localized: "Charts, pivots or other unsupported parts still reference this worksheet. No changes were made.")
            alert.addButton(withTitle: String(localized: "OK"))
            alert.runModal()
            return
        }
        let alert = NSAlert()
        alert.messageText = String(format: String(localized: "Delete worksheet “%@”?"), current.name)
        if let preview, preview.referenceCount > 0 {
            alert.informativeText = String(
                format: String(localized: "%lld formula reference(s) will be rewritten to #REF!. A backup is kept in Office backup history."),
                Int64(preview.referenceCount))
        } else {
            alert.informativeText = String(localized: "A backup is kept in Office backup history; the other worksheets are not changed.")
        }
        alert.addButton(withTitle: String(localized: "Delete"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let visible = sheetRefs.filter { $0.visibility == .visible }.map(\.ordinal).sorted()
        let remaining = visible.filter { $0 != activeSheetIndex }
        let next = remaining.first(where: { $0 > activeSheetIndex })
            ?? remaining.last(where: { $0 < activeSheetIndex })
            ?? activeSheetIndex
        performSheetOp(.delete(activeSheetIndex), activeAfter: next, rewriteReferences: true)
    }

    private func performSheetOp(_ op: XLSXSheetStructureService.Op, activeAfter: Int,
                                rewriteReferences: Bool = false) {
        if hasUnsavedChanges {
            let result = saveWithResult()
            guard result["ok"] as? Bool == true else { return }
        }
        do {
            let outcome = try XLSXSheetStructureService.perform(
                path: fileURL.path, op: op, rewriteReferences: rewriteReferences)
            let refs = outcome.sheets
            sheetRefs = refs
            let visible = refs.filter { $0.visibility == .visible }
            sheets = visible.map { (index: $0.ordinal, name: $0.name) }
            allSheetsHidden = !refs.isEmpty && visible.isEmpty
            sheetBuffers.removeAll(); originalBuffers.removeAll(); sheetFormulas.removeAll()
            sheetRowNumbers.removeAll(); sheetDisplayRows.removeAll(); sheetStructures.removeAll()
            sheetCalcSettings.removeAll(); sheetConditional.removeAll(); sheetConditionalValues.removeAll()
            dirtySheets.removeAll(); hasUnsavedChanges = false
            if !visible.contains(where: { $0.ordinal == activeAfter }) {
                let nearest = visible.min { abs($0.ordinal - activeAfter) < abs($1.ordinal - activeAfter) }
                activeSheetIndex = nearest?.ordinal ?? refs.first?.ordinal ?? activeAfter
            } else {
                activeSheetIndex = activeAfter
            }
            load()
            if let stats = outcome.formulaRewrite, stats.rewrittenReferences > 0 {
                flash(String(format: String(localized: "Worksheet updated · %lld formula reference(s) rewritten"),
                             Int64(stats.rewrittenReferences)))
            } else {
                flash(String(localized: "Worksheet updated"))
            }
        } catch let failure as XLSXSheetStructureService.Failure {
            flash(failure.message)
        } catch {
            flash(error.localizedDescription)
        }
    }

    private var sheetTabs: some View {
        HStack(spacing: 4) {
            Image(systemName: "rectangle.on.rectangle")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            ForEach(sheets, id: \.index) { sheet in
                Button(sheet.name) {
                    guard activeSheetIndex != sheet.index else { return }
                    // 切表前把当前表的编辑收进缓存；未保存标记不清。
                    if let buffer { sheetBuffers[activeSheetIndex] = buffer }
                    activeSheetIndex = sheet.index
                    sortColumn = nil
                    filterText = ""
                    selectedRow = nil
                    selectionAnchor = nil
                    selectionEnd = nil
                    editingCell = nil
                    load()
                }
                .font(.system(size: 10.5, weight: activeSheetIndex == sheet.index ? .semibold : .regular))
                .buttonStyle(.plain)
                .foregroundStyle(activeSheetIndex == sheet.index ? appAccent : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(activeSheetIndex == sheet.index ? appAccent.opacity(0.12) : Color.secondary.opacity(0.08))
                )
            }
            if isXLSX {
                Menu {
                    Button(String(localized: "Add Sheet")) { addSheet() }
                        .accessibilityIdentifier("spreadsheet.sheet.add")
                    Button(String(localized: "Duplicate Sheet")) { duplicateSheet() }
                        .accessibilityIdentifier("spreadsheet.sheet.duplicate")
                    Button(String(localized: "Rename Sheet…")) { renameSheetPrompt() }
                        .accessibilityIdentifier("spreadsheet.sheet.rename")
                    Divider()
                    Button(String(localized: "Move Left")) { moveSheet(by: -1) }
                        .disabled(activeSheetIndex <= 1)
                        .accessibilityIdentifier("spreadsheet.sheet.moveLeft")
                    Button(String(localized: "Move Right")) { moveSheet(by: 1) }
                        .disabled(activeSheetIndex >= max(sheetRefs.count, sheets.count))
                        .accessibilityIdentifier("spreadsheet.sheet.moveRight")
                    Divider()
                    Button(String(localized: "Hide Sheet")) { hideActiveSheet() }
                        .disabled(!canHideActiveSheet)
                        .accessibilityIdentifier("spreadsheet.sheet.hide")
                    Menu(String(localized: "Unhide Sheet")) {
                        if hiddenSheetRefs.isEmpty {
                            Text(String(localized: "No hidden worksheets"))
                        } else {
                            ForEach(hiddenSheetRefs, id: \.ordinal) { ref in
                                Button(ref.name + (ref.visibility == .veryHidden ? " (Very Hidden)" : " (Hidden)")) {
                                    performSheetOp(.show(ref.ordinal), activeAfter: ref.ordinal)
                                }
                                .accessibilityIdentifier("spreadsheet.sheet.unhide.\(ref.ordinal)")
                            }
                        }
                    }
                    .disabled(hiddenSheetRefs.isEmpty)
                    .accessibilityIdentifier("spreadsheet.sheet.unhide")
                    Divider()
                    Button(String(localized: "Delete Sheet…"), role: .destructive) { deleteSheetPrompt() }
                        .disabled(max(sheetRefs.count, sheets.count) <= 1 || (allSheetsHidden == false && activeSheetRef?.visibility == .visible && sheetRefs.filter { $0.visibility == .visible }.count <= 1))
                        .accessibilityIdentifier("spreadsheet.sheet.delete")
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 11))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(String(localized: "Manage worksheets"))
                .accessibilityIdentifier("spreadsheet.sheet.menu")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }

    private var paneLayoutKey: PaneLayoutKey {
        let rows = buffer?.rows ?? []
        let columns = max(buffer?.columnCount ?? 0, rows.map(\.count).max() ?? 0)
        return PaneLayoutKey(
            path: fileURL.standardizedFileURL.path,
            sheetIndex: activeSheetIndex,
            rowCount: rows.count,
            columnCount: columns,
            isXLSX: isXLSX,
            structure: isXLSX ? activeStructure : nil,
            sortColumn: sortColumn,
            sortAscending: sortAscending,
            filterText: filterText,
            columnWidths: columnWidths,
            rowNumbers: sheetRowNumbers[activeSheetIndex] ?? [],
            revision: paneRevision)
    }

    /// 自动化诊断动作作用于真实 Viewer 状态：排序/筛选/编辑/保存走同一路径。
    private func configurePaneDiagnostics() {
        paneModel.onDiagnosticSort = { column, ascending in
            if let column {
                sortColumn = column
                sortAscending = ascending
            } else {
                sortColumn = nil
            }
        }
        paneModel.onDiagnosticFilter = { text in
            filterText = text
        }
        paneModel.onDiagnosticCommitEdit = { row, col, value in
            commitEditValue(row: row, col: col, value: value)
        }
        paneModel.onDiagnosticSave = {
            saveWithResult()
        }
    }

    /// 组装 Core.Input（原始行下标顺序、隐藏行列、行高/列宽、合并与冻结边界）。
    private func rebuildPaneLayout() {
        // fileURL 切换后闭包必须捕获新 self（否则诊断保存仍指向旧文件/旧视图值）。
        configurePaneDiagnostics()
        paneModel.attach(path: fileURL.standardizedFileURL.path, sheetIndex: activeSheetIndex)
        guard let buffer else {
            paneModel.setInput(nil)
            return
        }
        let rows = buffer.rows
        let rowCount = rows.count
        let columnCount = max(buffer.columnCount, rows.map(\.count).max() ?? 0)
        let structure = isXLSX ? activeStructure : nil
        let requestedRows = isXLSX ? (structure?.frozenRows ?? 0) : (rowCount > 0 ? 1 : 0)
        let requestedCols = isXLSX ? (structure?.frozenColumns ?? 0) : 0
        let frozenRows = min(max(0, requestedRows), rowCount)
        let frozenColumns = min(max(0, requestedCols), columnCount)
        let dataStart = max(frozenRows, 1)
        let filter = filterText.trimmingCharacters(in: .whitespaces)
        let range: [Int] = dataStart < rowCount ? Array(dataStart..<rowCount) : []
        var bodyRows: [Int]
        var hasMatchedBody: Bool
        if !filter.isEmpty {
            bodyRows = range.filter { index in
                rows[index].contains { $0.localizedCaseInsensitiveContains(filter) }
            }
            hasMatchedBody = !bodyRows.isEmpty
        } else if let sortColumn {
            bodyRows = SpreadsheetBuffer.sortedIndices(
                rowCount: rowCount, by: sortColumn, ascending: sortAscending, rows: rows
            ).filter { $0 >= dataStart }
            hasMatchedBody = !bodyRows.isEmpty
        } else {
            bodyRows = range
            hasMatchedBody = !range.isEmpty
        }
        var topRows: [Int] = []
        if isXLSX {
            topRows = Array(0..<frozenRows)
            // R=0：原首行随内容滚动但仍不参与排序/筛选，排在主体最前。
            if frozenRows == 0, rowCount > 0 {
                bodyRows.insert(0, at: 0)
            }
        } else if rowCount > 0 {
            topRows = [0]
        }
        var hiddenColumns: Set<Int> = []
        if let structure {
            for column in structure.columns where column.hidden {
                let index = column.index - 1
                if index >= 0 && index < columnCount { hiddenColumns.insert(index) }
            }
        }
        var rowHeights: [Int: Double] = [:]
        if let structure, !structure.rowHeights.isEmpty, rowCount > 0 {
            let numbers = sheetRowNumbers[activeSheetIndex] ?? []
            var physicalToIndex: [Int: Int] = [:]
            if numbers.count == rowCount {
                for (index, number) in numbers.enumerated() {
                    physicalToIndex[number] = index
                }
            } else {
                for index in 0..<rowCount {
                    physicalToIndex[index + 1] = index
                }
            }
            for (physical, height) in structure.rowHeights where height.isFinite {
                if let index = physicalToIndex[physical] {
                    rowHeights[index] = max(18, Double(height) * 4 / 3)
                }
            }
        }
        var columnWidthMap: [Int: Double] = [:]
        for (index, width) in columnWidths where width.isFinite {
            columnWidthMap[index] = Double(width)
        }
        var merges: [PaneCore.MergeRange] = []
        if let structure, rowCount > 0, columnCount > 0 {
            for merge in structure.merges {
                let firstRow = max(0, merge.firstRow - 1)
                let lastRow = min(rowCount - 1, merge.lastRow - 1)
                let firstCol = max(0, merge.firstCol - 1)
                let lastCol = min(columnCount - 1, merge.lastCol - 1)
                if firstRow <= lastRow, firstCol <= lastCol {
                    merges.append(PaneCore.MergeRange(
                        firstRow: firstRow, lastRow: lastRow,
                        firstCol: firstCol, lastCol: lastCol))
                }
            }
        }
        let input = PaneCore.Input(
            rowCount: rowCount, columnCount: columnCount,
            frozenRows: frozenRows, frozenColumns: frozenColumns,
            topRowIndices: topRows, bodyRowIndices: bodyRows,
            columnIndices: Array(0..<columnCount),
            hiddenRows: [], hiddenColumns: hiddenColumns,
            rowHeights: rowHeights, columnWidths: columnWidthMap,
            defaultRowHeight: 24, defaultColumnWidth: 96,
            rowHeaderWidth: 34, merges: merges)
        if paneHasBodyRows != hasMatchedBody { paneHasBodyRows = hasMatchedBody }
        paneModel.setInput(input)
    }

    private var activeFormulaSummary: SpreadsheetFormulaCore.Summary? {
        guard let buffer, buffer.rows.count > 0 || sheetFormulas[activeSheetIndex] != nil else {
            return nil
        }
        let formulas = sheetFormulas[activeSheetIndex] ?? [:]
        let shared = formulas.values.filter(\.shared).count
        let array = formulas.values.filter(\.array).count
        return SpreadsheetFormulaCore.summarize(
            formulaCount: formulas.count, sharedCount: shared, arrayCount: array,
            calc: sheetCalcSettings[activeSheetIndex] ?? .init())
    }

    private func grid(_ buffer: SpreadsheetBuffer) -> some View {
        GeometryReader { geo in
            let viewport = PaneCore.Size(width: Double(geo.size.width),
                                         height: Double(geo.size.height))
            let frame = paneModel.frame
            let rawX = paneModel.scrollX
            let rawY = paneModel.scrollY
            let contentW = max(CGFloat(frame?.contentWidth ?? 0), max(1, geo.size.width))
            let contentH = max(CGFloat(frame?.contentHeight ?? 0), max(1, geo.size.height))
            ZStack(alignment: .topLeading) {
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .frame(width: contentW, height: contentH)
                        if let frame {
                            paneOverlay(frame, buffer: buffer, rawX: rawX, rawY: rawY,
                                        contentSize: CGSize(width: contentW, height: contentH))
                        }
                    }
                    .frame(width: contentW, height: contentH, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onScrollGeometryChange(for: CGPoint.self) { geometry in
                    CGPoint(x: geometry.contentOffset.x + geometry.contentInsets.leading,
                            y: geometry.contentOffset.y + geometry.contentInsets.top)
                } action: { _, newValue in
                    paneModel.setScrollFromUI(x: Double(newValue.x), y: Double(newValue.y))
                }
                if let frame, frame.fallbackReason != nil {
                    fallbackBanner(frame)
                }
            }
            .frame(width: max(1, geo.size.width), height: max(1, geo.size.height),
                   alignment: .topLeading)
            .onAppear { paneModel.setViewport(viewport) }
            .onChange(of: geo.size) { _, newSize in
                paneModel.setViewport(.init(width: Double(newSize.width),
                                            height: Double(newSize.height)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func paneOverlay(_ frame: PaneCore.Frame, buffer: SpreadsheetBuffer,
                             rawX: Double, rawY: Double,
                             contentSize: CGSize) -> some View {
        let cells = frame.cells
        let headers = frame.rowHeaders
        return ZStack(alignment: .topLeading) {
            paneCellsRegion(frame.regions.topLeft, zone: .topLeft,
                            cells: cells.filter { $0.zone == .topLeft },
                            buffer: buffer, rawX: rawX, rawY: rawY)
            paneCellsRegion(frame.regions.top, zone: .top,
                            cells: cells.filter { $0.zone == .top },
                            buffer: buffer, rawX: rawX, rawY: rawY)
            paneCellsRegion(frame.regions.left, zone: .left,
                            cells: cells.filter { $0.zone == .left },
                            buffer: buffer, rawX: rawX, rawY: rawY)
            paneCellsRegion(frame.regions.main, zone: .main,
                            cells: cells.filter { $0.zone == .main },
                            buffer: buffer, rawX: rawX, rawY: rawY)
            paneHeaderRegion(frame.regions.rowHeaderTop, zone: .top,
                             headers: headers.filter { $0.zone == .top },
                             rawX: rawX, rawY: rawY)
            paneHeaderRegion(frame.regions.rowHeaderBody, zone: .body,
                             headers: headers.filter { $0.zone == .body },
                             rawX: rawX, rawY: rawY)
            if frame.fallbackReason == nil, !paneHasBodyRows,
               !filterText.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(String(localized: "No rows match the filter"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .offset(x: rawX + frame.regions.main.x + 12,
                            y: rawY + frame.regions.main.y + 12)
            }
        }
        .frame(width: contentSize.width, height: contentSize.height, alignment: .topLeading)
    }

    @ViewBuilder
    private func paneCellsRegion(_ region: PaneCore.Rect, zone: PaneCore.Zone,
                                 cells: [PaneCore.CellLayout], buffer: SpreadsheetBuffer,
                                 rawX: Double, rawY: Double) -> some View {
        if region.width > 0.5 && region.height > 0.5 && !cells.isEmpty {
            ZStack(alignment: .topLeading) {
                ForEach(cells, id: \.cellKey) { cell in
                    paneCell(buffer, cell)
                        .offset(x: cell.rect.x - region.x, y: cell.rect.y - region.y)
                }
            }
            .frame(width: region.width, height: region.height, alignment: .topLeading)
            .clipped()
            .offset(x: region.x + rawX, y: region.y + rawY)
            .accessibilityIdentifier("spreadsheet.pane.\(zone.rawValue)")
        }
    }

    @ViewBuilder
    private func paneHeaderRegion(_ region: PaneCore.Rect, zone: PaneCore.RowHeaderZone,
                                  headers: [PaneCore.RowHeaderLayout],
                                  rawX: Double, rawY: Double) -> some View {
        if region.width > 0.5 && region.height > 0.5 && !headers.isEmpty {
            ZStack(alignment: .topLeading) {
                ForEach(Array(headers.enumerated()), id: \.offset) { _, header in
                    paneRowHeader(header)
                        .offset(x: header.rect.x - region.x, y: header.rect.y - region.y)
                }
            }
            .frame(width: region.width, height: region.height, alignment: .topLeading)
            .clipped()
            .offset(x: region.x + rawX, y: region.y + rawY)
            .accessibilityIdentifier("spreadsheet.rowheader.\(zone.rawValue)")
        }
    }

    private func paneRowHeader(_ header: PaneCore.RowHeaderLayout) -> some View {
        Text("\(physicalRow(header.row))")
            .font(.system(size: 9, design: .monospaced))
            .foregroundStyle(.tertiary)
            .padding(.trailing, 4)
            .frame(width: max(1, header.rect.width), height: max(1, header.rect.height),
                   alignment: .trailing)
            .background(Color(nsColor: .controlBackgroundColor))
            .contentShape(Rectangle())
            .onTapGesture {
                selectedRow = header.row
                selectionAnchor = .init(row: header.row, col: 0)
                selectionEnd = nil
            }
    }

    @ViewBuilder
    private func paneCell(_ buffer: SpreadsheetBuffer, _ cell: PaneCore.CellLayout) -> some View {
        if cell.coveredByMerge {
            Color.clear
                .frame(width: max(1, cell.rect.width), height: max(1, cell.rect.height))
        } else if !isXLSX && cell.row == 0 && cell.zone == .top {
            legacyHeaderCell(buffer, cell)
        } else {
            normalPaneCell(buffer, cell)
        }
    }

    @ViewBuilder
    private func legacyHeaderCell(_ buffer: SpreadsheetBuffer, _ cell: PaneCore.CellLayout) -> some View {
        let headers = buffer.headers
        let label = cell.col < headers.count ? headers[cell.col] : ""
        Button {
            if sortColumn == cell.col {
                sortAscending.toggle()
            } else {
                sortColumn = cell.col
                sortAscending = true
            }
        } label: {
            HStack(spacing: 3) {
                Text(label.isEmpty ? " " : label)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: sortColumn == cell.col
                      ? (sortAscending ? "chevron.up" : "chevron.down")
                      : "arrow.up.arrow.down")
                    .font(.system(size: 7.5))
                    .foregroundStyle(sortColumn == cell.col
                                     ? AnyShapeStyle(appAccent) : AnyShapeStyle(.tertiary))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(width: max(1, cell.rect.width), height: max(1, cell.rect.height),
                   alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .trailing) { resizeHandle(cell.col) }
        .overlay(alignment: .bottom) { Divider().opacity(0.3) }
    }

    @ViewBuilder
    private func normalPaneCell(_ buffer: SpreadsheetBuffer, _ cell: PaneCore.CellLayout) -> some View {
        let row = cell.row
        let col = cell.col
        let value = buffer.rows.indices.contains(row) && buffer.rows[row].indices.contains(col)
            ? buffer.rows[row][col] : ""
        let isEditing = editingCell == .init(row: row, col: col)
            && !cell.readOnly && !cell.coveredByMerge && !activeSheetProtected
        let formula = formulaAt(row: row, col: col)
        let link = hyperlink(row: row, col: col)
        let conditional = conditionalStyle(row: row, col: col, raw: value)
        let display = showFormulas
            ? (formula.map { "=" + $0.text } ?? value)
            : displayValue(row: row, col: col, raw: value)
        Group {
            if isEditing {
                TextField("", text: $editingDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .monospaced))
                    .onSubmit { commitEdit(row: row, col: col) }
                    .onExitCommand { editingCell = nil }
            } else if cell.degradedMerge && !cell.showsValue {
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.orange.opacity(0.85))
                }
            } else {
                HStack(spacing: 4) {
                    Text(display)
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                        .textSelection(.enabled)
                        .underline(link != nil)
                        .foregroundStyle(link != nil
                                         ? AnyShapeStyle(appAccent) : AnyShapeStyle(.primary))
                    if formula != nil {
                        Text("fx")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundStyle(appAccent)
                    }
                    if cell.degradedMerge {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(.orange)
                    }
                    if let icon = conditional?.icon {
                        Image(systemName: icon)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(width: max(1, cell.rect.width), height: max(1, cell.rect.height),
               alignment: .leading)
        .help(cell.degradedMerge
              ? String(localized: "Read-only: merged range crosses a frozen boundary")
              : (link?.target ?? (formula != nil
                  ? String(localized: "Cached value shown; Desire does not calculate formulas.")
                  : "")))
        .background {
            ZStack {
                if let fill = conditional?.fill {
                    Color(hex: fill).opacity(0.50)
                }
                if let bar = conditional?.dataBar {
                    GeometryReader { proxy in
                        Rectangle()
                            .fill(Color(hex: bar.color).opacity(0.35))
                            .frame(width: proxy.size.width * bar.fraction)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if isCellSelected(row: row, col: col) {
                    appAccent.opacity(0.18)
                }
            }
        }
        .overlay {
            if cell.degradedMerge {
                Rectangle()
                    .strokeBorder(Color.orange.opacity(0.42),
                                  style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
        .overlay(alignment: .trailing) {
            if row == 0 {
                resizeHandle(col)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            if cell.readOnly || cell.coveredByMerge {
                if cell.degradedMerge {
                    flash(String(localized: "Merged cells crossing a frozen boundary are read-only. Adjust or remove the freeze in Structure…"))
                } else {
                    flash(String(localized: "Shared/array formulas are read-only"))
                }
                return
            }
            if let link, !link.internalLink, let url = URL(string: link.target) {
                NSWorkspace.shared.open(url)
                return
            }
            if let formula, formula.shared || formula.array {
                flash(String(localized: "Shared/array formulas are read-only"))
                return
            }
            editingCell = .init(row: row, col: col)
            editingDraft = formula.map { "=" + $0.text } ?? value
        }
        .onTapGesture {
            selectedRow = row
            handleCellTap(row: row, col: col)
        }
        .accessibilityIdentifier("spreadsheet.cell.\(physicalRow(row))-\(col + 1)")
    }

    private func fallbackBanner(_ frame: PaneCore.Frame) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
            Text(String(format: String(localized: "Frozen panes use too much space — showing normal scrolling (%lld rows, %lld cols frozen)."),
                        frame.frozenRows, frame.frozenColumns))
                .font(.system(size: 10.5))
                .lineLimit(2)
            Spacer(minLength: 6)
            Button(String(localized: "Structure…")) {
                showStructureSheet = true
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(appAccent)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.orange.opacity(0.35), lineWidth: 1))
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .accessibilityIdentifier("spreadsheet.freeze.fallback")
        .accessibilityValue(frame.fallbackReason ?? "")
    }

    // MARK: - 表格结构（v0.9.19 ⑦-1）

    private var activeStructure: SpreadsheetStructureCore.Structure? {
        sheetStructures[activeSheetIndex] ?? nil
    }

    private func hyperlink(row: Int, col: Int) -> SpreadsheetStructureCore.Hyperlink? {
        guard let structure = activeStructure else { return nil }
        let ref = SpreadsheetXLSXWriter.cellRef(row: physicalRow(row), col: col + 1)
        return structure.hyperlinks.first { $0.ref.uppercased() == ref.uppercased() }
    }

    /// 条件格式样式（v0.9.22 ⑦-1）：按物理行列求值；无规则/非数值 = nil。
    private func conditionalStyle(row: Int, col: Int,
                                  raw: String) -> XlsxConditionalCore.Style? {
        guard let rules = sheetConditional[activeSheetIndex], !rules.isEmpty else { return nil }
        return XlsxConditionalCore.style(
            forRow: physicalRow(row), col: col + 1, value: raw,
            rules: rules, values: sheetConditionalValues[activeSheetIndex] ?? [])
    }

    /// 位置索引 → 物理行号（v0.9.19 F8）。
    private func physicalRow(_ row: Int) -> Int {
        let numbers = sheetRowNumbers[activeSheetIndex] ?? []
        return numbers.indices.contains(row) ? numbers[row] : row + 1
    }

    private func formulaAt(row: Int, col: Int) -> SpreadsheetReader.CellFormula? {
        let ref = SpreadsheetXLSXWriter.cellRef(row: physicalRow(row), col: col + 1).uppercased()
        return sheetFormulas[activeSheetIndex]?[ref]
    }

    /// 显示值：有数字格式用格式化文本，编辑预填仍读 `value`（原始值）。
    private func displayValue(row: Int, col: Int, raw: String) -> String {
        guard let rows = sheetDisplayRows[activeSheetIndex],
              rows.indices.contains(row), rows[row].indices.contains(col) else {
            return raw
        }
        return rows[row][col]
    }

    private func commitEdit(row: Int, col: Int) {
        commitEditValue(row: row, col: col, value: editingDraft)
    }

    private func commitEditValue(row: Int, col: Int, value: String) {
        guard let current = buffer, row >= 0, col >= 0 else { return }
        guard !activeSheetProtected else {
            editingCell = nil
            flash(String(localized: "This worksheet is protected — changes are read-only here."))
            return
        }
        if value.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("="),
           SpreadsheetXLSXWriter.formulaText(value) == nil {
            flash(String(localized: "Formula cannot be empty"))
            return
        }
        var b = current
        b.set(row: row, col: col, value: value)
        buffer = b
        sheetBuffers[activeSheetIndex] = b
        // 被编辑的格立即显示用户输入，不保留旧格式化的缓存。
        if var rows = sheetDisplayRows[activeSheetIndex],
           rows.indices.contains(row), rows[row].indices.contains(col) {
            rows[row][col] = value
            sheetDisplayRows[activeSheetIndex] = rows
        }
        dirtySheets.insert(activeSheetIndex)
        canUndo = !b.undoStack.isEmpty
        canRedo = !b.redoStack.isEmpty
        hasUnsavedChanges = true
        editingCell = nil
        paneRevision += 1
    }

    private func doUndo() {
        guard var b = buffer, b.undo() else { return }
        buffer = b
        sheetBuffers[activeSheetIndex] = b
        sheetDisplayRows.removeValue(forKey: activeSheetIndex)
        dirtySheets.insert(activeSheetIndex)
        canUndo = !b.undoStack.isEmpty
        canRedo = !b.redoStack.isEmpty
        hasUnsavedChanges = true
        paneRevision += 1
    }

    private func doRedo() {
        guard var b = buffer, b.redo() else { return }
        buffer = b
        sheetBuffers[activeSheetIndex] = b
        sheetDisplayRows.removeValue(forKey: activeSheetIndex)
        dirtySheets.insert(activeSheetIndex)
        canUndo = !b.undoStack.isEmpty
        canRedo = !b.redoStack.isEmpty
        hasUnsavedChanges = true
        paneRevision += 1
    }

    private func jump() {
        guard let buffer,
              let target = SpreadsheetBuffer.parseA1(jumpText.trimmingCharacters(in: .whitespaces)) else {
            flash(String(localized: "Use A1-style cell reference (e.g. B3)"))
            return
        }
        // A1 是物理行号；位置索引要经映射反查（v0.9.19 F8）。
        let numbers = sheetRowNumbers[activeSheetIndex] ?? []
        if let index = numbers.firstIndex(of: target.row + 1) {
            selectedRow = index
        } else {
            selectedRow = min(target.row, max(0, buffer.rows.count - 1))
        }
        flash(String(localized: "Jumped to \(jumpText.uppercased())"))
        _ = buffer
    }

    // MARK: - 选区画图（v0.8.14 融合：选区 → Agent 白板）

    /// 点击选中单元格；按住 ⇧ 点击把选区从锚点扩展成矩形。
    private func handleCellTap(row: Int, col: Int) {
        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true, selectionAnchor != nil {
            selectionEnd = SpreadsheetBuffer.CellRef(row: row, col: col)
        } else {
            selectionAnchor = SpreadsheetBuffer.CellRef(row: row, col: col)
            selectionEnd = nil
        }
    }

    private func isCellSelected(row: Int, col: Int) -> Bool {
        guard let a = selectionAnchor else { return false }
        let b = selectionEnd ?? a
        return row >= min(a.row, b.row) && row <= max(a.row, b.row)
            && col >= min(a.col, b.col) && col <= max(a.col, b.col)
    }

    /// 选区子矩阵 → TSV → 活 Agent 会话：要求模型用 whiteboard 工具按数据
    /// 形态挑图型出图（图型选择交给模型；超 60 行/12 列在提示词里注明截断）。
    private func chartSelectionWithAI() {
        guard let buffer, let a = selectionAnchor else { return }
        let b = selectionEnd ?? a
        let tsv = SpreadsheetBuffer.tsvSelection(
            rows: buffer.rows,
            rowRange: min(a.row, b.row)...max(a.row, b.row),
            colRange: min(a.col, b.col)...max(a.col, b.col))
        guard !tsv.text.isEmpty else { return }
        let truncation = tsv.truncated ? "（超出 60 行/12 列的部分已截断）" : ""
        let prompt = String(localized: "请把下面这段表格数据（来自文件 \(fileName)）画成图表：用 whiteboard 工具，按数据形态挑合适的图型（趋势选折线、构成选饼图、对比选柱状图），把可视化结果渲染到白板上。数据为 TSV，首行是表头\(truncation)：\n\(tsv.text)")
        guard let session = AgentScheduler.shared.deliveryTarget else {
            flash(String(localized: "No live agent session"))
            return
        }
        session.sendMessage(prompt, recordHistory: true)
        NotificationCenter.default.post(name: .desireShowAgentPanel, object: nil)
        flash(String(localized: "Selection sent to the Agent"))
    }

    /// 结构编辑用选区（v0.9.24 ⑦-1）：1-based 归一化范围；无选区 = nil。
    private var selectedStructureRange: SpreadsheetStructureOps.CellRange? {
        guard let anchor = selectionAnchor else { return nil }
        return SpreadsheetStructureOps.range(
            anchorRow: anchor.row, anchorCol: anchor.col,
            endRow: selectionEnd?.row, endCol: selectionEnd?.col)
    }

    /// 结构写回（v0.9.24 ⑦-1）：原地写（writer 自动 .bak + unzip -t + 重读校验），
    /// 成功后重载显示；有未保存的单元格编辑时先要求保存，避免重载丢编辑。
    private func applyStructureEdit(_ edit: SpreadsheetStructureCore.Edit) -> String? {
        guard isXLSX else { return String(localized: "Structure editing needs an .xlsx file.") }
        if activeSheetProtected {
            return String(localized: "This worksheet is protected — changes are read-only here.")
        }
        if hasUnsavedChanges || dirtySheets.contains(activeSheetIndex) {
            return String(localized: "Save or discard your cell edits first.")
        }
        do {
            _ = try SpreadsheetXLSXWriter.updateStructure(
                file: fileURL, sheetIndex: activeSheetIndex, edits: [edit])
            load()
            flash(String(localized: "Sheet structure saved"))
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// 选中区域的 A1 范围（v0.9.23 ⑦-1 条件格式 sheet 预填用；无选区 = nil）。
    private var selectedRangeSqref: String? {
        guard let anchor = selectionAnchor else { return nil }
        let end = selectionEnd ?? anchor
        let row1 = min(anchor.row, end.row) + 1
        let row2 = max(anchor.row, end.row) + 1
        let col1 = min(anchor.col, end.col) + 1
        let col2 = max(anchor.col, end.col) + 1
        let start = SpreadsheetXLSXWriter.cellRef(row: row1, col: col1)
        let finish = SpreadsheetXLSXWriter.cellRef(row: row2, col: col2)
        return start == finish ? start : "\(start):\(finish)"
    }

    /// 条件格式写回（v0.9.23 ⑦-1）：改写当前 .xlsx → 重读刷新（保留未保存的单元格
    /// 缓冲不清空——写回只动 conditionalFormatting/styles，不动 sheetData）。
    private func applyConditionalFormatting(adding: [XlsxConditionalCore.Rule],
                                            removing: [Int]) -> String? {
        guard isXLSX else {
            return String(localized: "Conditional formatting write-back needs an .xlsx file.")
        }
        if activeSheetProtected {
            return String(localized: "This worksheet is protected — changes are read-only here.")
        }
        do {
            _ = try SpreadsheetXLSXWriter.patchConditional(
                file: fileURL, sheetIndex: activeSheetIndex,
                adding: adding, removing: removing)
            load()
            flash(String(localized: "Conditional formatting saved"))
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// v0.9.17 ⑦-1：选中区域 → 原生 XLSX 图表（输出新文件，不覆盖源）。
    private func insertNativeChart(_ type: String) {
        guard let a = selectionAnchor else {
            flash(String(localized: "Select the cells to chart first"))
            return
        }
        let b = selectionEnd ?? a
        let row1 = min(a.row, b.row) + 1
        let row2 = max(a.row, b.row) + 1
        let col1 = min(a.col, b.col) + 1
        let col2 = max(a.col, b.col) + 1
        guard row2 - row1 >= 1, col2 - col1 >= 1 else {
            flash(String(localized: "Select at least 2 rows and 2 columns (first row = headers)"))
            return
        }
        let range = "\(SpreadsheetXLSXWriter.cellRef(row: row1, col: col1)):\(SpreadsheetXLSXWriter.cellRef(row: row2, col: col2))"
        let sheetName = sheets.first { $0.index == activeSheetIndex }?.name
            ?? "Sheet\(activeSheetIndex)"
        let base = fileURL.deletingPathExtension()
        let stamp = Int(Date().timeIntervalSince1970)
        let output = URL(fileURLWithPath: base.path + "-chart-\(type)-\(stamp).xlsx")
        do {
            let result = try SpreadsheetChartWriter.insertChart(
                from: fileURL, to: output, sheetName: sheetName,
                range: range, type: type, title: nil)
            flash(String(localized: "Chart saved to \(output.lastPathComponent) (\(result.chartCount) chart)"))
        } catch {
            flash(error.localizedDescription)
        }
    }

    // MARK: - 列宽调整与记忆（v0.8.14 基础件：按文件路径哈希 + 工作表）

    private let defaultColumnWidth: CGFloat = 96

    private func columnWidth(_ col: Int) -> CGFloat {
        columnWidths[col] ?? defaultColumnWidth
    }

    /// 表头右缘 6pt 拖拽手柄：拖动调宽、松手落盘；手势吃掉窄条上的点击，
    /// 不会误触排序按钮。
    private func resizeHandle(_ col: Int) -> some View {
        Color.clear
            .frame(width: 6)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if dragColumn != col {
                        dragColumn = col
                        dragBaseWidth = columnWidths[col] ?? defaultColumnWidth
                    }
                    columnWidths[col] = min(640, max(56, dragBaseWidth + value.translation.width))
                }
                .onEnded { _ in
                    dragColumn = nil
                    persistColumnWidths()
                })
    }

    /// 键 = 文件路径 SHA256 前 8 字节（defaults 不落明文路径）；
    /// 值 = { 工作表 index → 列宽表 }（0 = 未调整过，用默认宽）。
    private var layoutDefaultsKey: String {
        let digest = SHA256.hash(data: Data(fileURL.path.utf8))
        let hex = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return "viewer.table.layout.\(hex)"
    }

    private func loadColumnWidths(structureOverride: SpreadsheetStructureCore.Structure? = nil) {
        if let data = AppPrefs.defaults.data(forKey: layoutDefaultsKey),
           let all = try? JSONDecoder().decode([String: [Double]].self, from: data),
           let widths = all[String(activeSheetIndex)] {
            var mapped: [Int: CGFloat] = [:]
            for (index, width) in widths.enumerated() where width > 0 {
                mapped[index] = CGFloat(width)
            }
            columnWidths = mapped
            return
        }
        // 文件里的列宽作初始值（v0.9.19 ⑦-1）；用户拖过表头则以偏好为准。
        var mapped: [Int: CGFloat] = [:]
        let structure = structureOverride ?? (sheetStructures[activeSheetIndex] ?? nil)
        for column in structure?.columns ?? [] {
            guard let width = column.width else { continue }
            // OOXML <col min> 是 1 基；Viewer 列键是 0 基（v0.9.30 ⑦-1 修正错位）。
            mapped[max(0, column.index - 1)] = min(640, max(56, CGFloat(width) * 7 + 12))
        }
        columnWidths = mapped
    }

    private func persistColumnWidths() {
        var all: [String: [Double]] = [:]
        if let data = AppPrefs.defaults.data(forKey: layoutDefaultsKey),
           let decoded = try? JSONDecoder().decode([String: [Double]].self, from: data) {
            all = decoded
        }
        let maxCol = max(buffer?.columnCount ?? 0,
                         columnWidths.keys.max().map { $0 + 1 } ?? 0)
        var widths = [Double](repeating: 0, count: maxCol)
        for (index, width) in columnWidths { widths[index] = Double(width) }
        all[String(activeSheetIndex)] = widths
        if let data = try? JSONEncoder().encode(all) {
            AppPrefs.defaults.set(data, forKey: layoutDefaultsKey)
        }
    }

    private func errorPane(_ message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 24))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            if let buffer {
                Text("\(buffer.rowCount - 1) rows × \(buffer.columnCount) cols")
                    .font(.system(size: 10, design: .monospaced))
                if let summary = activeFormulaSummary, summary.status != .noFormulas {
                    SpreadsheetFormulaStatusView(summary: summary)
                }
                if rowCapHit || columnCapHit {
                    Text(isXLSX
                         ? String(localized: "Showing the first \(SpreadsheetLimitsCore.viewerMaxRows) rows / \(SpreadsheetLimitsCore.viewerMaxCols) cols; the rest is preserved on save")
                         : String(localized: "Showing the first \(SpreadsheetLimitsCore.viewerMaxRows) rows / \(SpreadsheetLimitsCore.viewerMaxCols) cols; editing is read-only for this file"))
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
            Spacer()
            if let statusNote {
                Text(statusNote)
                    .font(.system(size: 10.5))
                    .foregroundStyle(appAccent)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .overlay(alignment: .top) { Divider() }
    }
}
