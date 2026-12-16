import Combine
import Foundation

/// 表格四区冻结窗格的活动布局模型（v0.9.30 ⑦-1）：
/// Viewer 把排序/筛选/结构输入交给它，滚动与视口变化重算 Core.Frame；
/// 诊断口读取同一份帧（含合成滚动注入），不另写一套布局算法。
@MainActor
final class SpreadsheetPaneModel: ObservableObject {
    typealias Core = SpreadsheetPaneLayoutCore

    @Published private(set) var frame: Core.Frame?
    private(set) var prepared: Core.Prepared?
    private(set) var input: Core.Input?
    private(set) var viewport = Core.Size.zero
    private(set) var scrollX: Double = 0
    private(set) var scrollY: Double = 0

    private(set) var path: String = ""
    private(set) var sheetIndex: Int = 1
    private var diagnosticScrollOverride = false

    /// Viewer 注入的诊断动作（仅测试/取证使用；不改动 Core 布局算法）。
    var onDiagnosticSort: ((Int?, Bool) -> Void)?
    var onDiagnosticFilter: ((String) -> Void)?
    var onDiagnosticCommitEdit: ((Int, Int, String) -> Void)?
    var onDiagnosticSave: (() -> Void)?

    func attach(path: String, sheetIndex: Int) {
        let changed = self.path != path || self.sheetIndex != sheetIndex
        self.path = path
        self.sheetIndex = sheetIndex
        if changed {
            diagnosticScrollOverride = false
            SpreadsheetPaneRegistry.shared.register(path: path, sheet: sheetIndex, model: self)
        } else {
            SpreadsheetPaneRegistry.shared.register(path: path, sheet: sheetIndex, model: self)
        }
    }

    func setInput(_ input: Core.Input?) {
        guard self.input != input else { return }
        self.input = input
        prepared = input.map { Core.prepare($0) }
        refresh()
    }

    func setViewport(_ size: Core.Size) {
        let clamped = Core.Size(width: max(0, size.width), height: max(0, size.height))
        guard viewport != clamped else { return }
        viewport = clamped
        refresh()
    }

    func setScrollFromUI(x: Double, y: Double) {
        guard !diagnosticScrollOverride else { return }
        let nx = max(0, x.isFinite ? x : 0)
        let ny = max(0, y.isFinite ? y : 0)
        guard scrollX != nx || scrollY != ny else { return }
        scrollX = nx
        scrollY = ny
        refresh()
    }

    /// 自动化诊断：合成滚动偏移，不依赖真实 NSScrollView 的位置。
    func injectScroll(x: Double, y: Double) {
        diagnosticScrollOverride = true
        scrollX = max(0, x.isFinite ? x : 0)
        scrollY = max(0, y.isFinite ? y : 0)
        refresh()
    }

    func clearDiagnosticScrollOverride() {
        guard diagnosticScrollOverride else { return }
        diagnosticScrollOverride = false
        refresh()
    }

    @discardableResult
    func diagnoseSort(column: Int?, ascending: Bool) -> Bool {
        guard let handler = onDiagnosticSort else { return false }
        handler(column, ascending)
        return true
    }

    @discardableResult
    func diagnoseFilter(_ text: String) -> Bool {
        guard let handler = onDiagnosticFilter else { return false }
        handler(text)
        return true
    }

    @discardableResult
    func diagnoseCommitEdit(row: Int, col: Int, value: String) -> Bool {
        guard let handler = onDiagnosticCommitEdit else { return false }
        handler(row, col, value)
        return true
    }

    @discardableResult
    func diagnoseSave() -> Bool {
        guard let handler = onDiagnosticSave else { return false }
        handler()
        return true
    }

    private func refresh() {
        guard let prepared, input != nil else {
            if frame != nil { frame = nil }
            return
        }
        let next = Core.frame(prepared: prepared, viewport: viewport,
                              scrollX: scrollX, scrollY: scrollY)
        if frame != next { frame = next }
    }

    /// 桥诊断快照：仅当前帧的可见 CellRef + 各区几何，供 E2E/取证断言。
    func snapshot(hitX: Double? = nil, hitY: Double? = nil) -> [String: Any] {
        guard let frame else {
            return ["ok": false, "error": "no layout",
                    "path": path, "sheet": sheetIndex,
                    "viewport": ["width": viewport.width, "height": viewport.height]]
        }
        func rect(_ r: Core.Rect) -> [String: Any] {
            ["x": r.x, "y": r.y, "width": r.width, "height": r.height]
        }
        let regions: [String: Any] = [
            "topLeft": rect(frame.regions.topLeft),
            "top": rect(frame.regions.top),
            "left": rect(frame.regions.left),
            "main": rect(frame.regions.main),
            "rowHeaderTop": rect(frame.regions.rowHeaderTop),
            "rowHeaderBody": rect(frame.regions.rowHeaderBody),
        ]
        let cells: [[String: Any]] = frame.cells.map { cell in
            ["row": cell.row, "col": cell.col, "zone": cell.zone.rawValue,
             "rect": rect(cell.rect), "readOnly": cell.readOnly,
             "showsValue": cell.showsValue,
             "coveredByMerge": cell.coveredByMerge,
             "degradedMerge": cell.degradedMerge,
             "mergeSpanColumns": cell.mergeSpanColumns]
        }
        let headers: [[String: Any]] = frame.rowHeaders.map { header in
            ["row": header.row, "zone": header.zone.rawValue,
             "rect": rect(header.rect)]
        }
        let degraded: [[String: Any]] = frame.degradedMerges.map { merge in
            ["firstRow": merge.firstRow, "lastRow": merge.lastRow,
             "firstCol": merge.firstCol, "lastCol": merge.lastCol]
        }
        var result: [String: Any] = [
            "ok": true,
            "path": path,
            "sheet": sheetIndex,
            "legacyHeaderPinned": URL(fileURLWithPath: path).pathExtension.lowercased() != "xlsx",
            "fallbackReason": frame.fallbackReason.map { $0 as Any } ?? NSNull(),
            "fallbackDetail": frame.fallbackDetail.map { $0 as Any } ?? NSNull(),
            "frozenRows": frame.frozenRows,
            "frozenColumns": frame.frozenColumns,
            "topHeight": frame.topHeight,
            "frozenWidth": frame.frozenWidth,
            "rowHeaderWidth": frame.rowHeaderWidth,
            "contentWidth": frame.contentWidth,
            "contentHeight": frame.contentHeight,
            "viewport": ["width": viewport.width, "height": viewport.height],
            "scroll": ["x": scrollX, "y": scrollY],
            "scrollOverride": diagnosticScrollOverride,
            "regions": regions,
            "cells": cells,
            "rowHeaders": headers,
            "degradedMerges": degraded,
            "visibleRowIndices": frame.visibleRowIndices,
            "visibleColumnIndices": frame.visibleColumnIndices,
            "rowCount": input?.rowCount ?? 0,
            "columnCount": input?.columnCount ?? 0,
            "topRowIndices": input?.topRowIndices ?? [],
            "bodyRowIndices": input?.bodyRowIndices ?? [],
            "hiddenColumns": Array(input?.hiddenColumns ?? []).sorted(),
        ]
        if let hitX, let hitY {
            let point = Core.Point(x: hitX, y: hitY)
            if let hit = Core.hitTest(frame: frame, point: point),
               let cell = Core.cell(in: frame, row: hit.row, col: hit.col) {
                result["hit"] = [
                    "x": hitX, "y": hitY,
                    "row": hit.row, "col": hit.col,
                    "zone": cell.zone.rawValue,
                    "readOnly": cell.readOnly,
                    "showsValue": cell.showsValue,
                    "degradedMerge": cell.degradedMerge,
                ] as [String: Any]
            } else {
                result["hit"] = NSNull()
            }
        }
        return result
    }
}

/// 活动 Viewer 的弱引用目录：桥诊断按（标准化文件路径, 工作表）取模型。
@MainActor
final class SpreadsheetPaneRegistry {
    static let shared = SpreadsheetPaneRegistry()

    private struct Entry {
        weak var model: SpreadsheetPaneModel?
    }

    private var entries: [String: Entry] = [:]

    private func key(_ path: String, _ sheet: Int) -> String {
        "\(path)#\(sheet)"
    }

    func register(path: String, sheet: Int, model: SpreadsheetPaneModel) {
        entries = entries.filter { $0.value.model != nil }
        entries[key(path, sheet)] = Entry(model: model)
    }

    func model(path: String, sheet: Int) -> SpreadsheetPaneModel? {
        entries = entries.filter { $0.value.model != nil }
        return entries[key(path, sheet)]?.model
    }
}
