import Foundation

/// XLSX/CSV 表格四区冻结窗格布局纯逻辑（v0.9.30 ⑦-1，Foundation-only，进 harness）：
/// - 原始行列坐标：冻结行 [0,R)、冻结列 [0,C)；行号栏独立常驻不计入列数；
/// - 顶部（行<R）/ 左侧（列<C）/ 左上角 / 主体四区 clip 与滚动偏移；
/// - 隐藏行列先按原索引过滤（尺寸与显示），冻结边界仍按原始索引；
/// - 排序/筛选后的 bodyRows 为原始行下标顺序（调用方保存原始 CellRef）；
/// - 20k 行用前缀和 + 二分求可见索引，不逐帧遍历全表；
/// - 跨冻结边界合并降级为只读（仅 anchor 显示值），不改文件 merge；
/// - 冻结区超过可用宽高 50% 或单冻结行/列超视口 → frozen-layout-fallback
///   普通滚动；窗口放大后由调用方以新 viewport 重新求 frame 自动恢复。
nonisolated enum SpreadsheetPaneLayoutCore {
    static let fallbackCode = "frozen-layout-fallback"

    struct Point: Equatable, Sendable {
        var x: Double
        var y: Double
    }

    struct Size: Equatable, Sendable {
        var width: Double
        var height: Double

        static let zero = Size(width: 0, height: 0)
    }

    struct Rect: Equatable, Sendable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double

        static let zero = Rect(x: 0, y: 0, width: 0, height: 0)

        var minX: Double { x }
        var minY: Double { y }
        var maxX: Double { x + width }
        var maxY: Double { y + height }
        var isEmpty: Bool { width <= 0.0001 || height <= 0.0001 }

        func contains(_ point: Point) -> Bool {
            !isEmpty && point.x >= minX && point.x < maxX && point.y >= minY && point.y < maxY
        }

        func intersects(_ other: Rect) -> Bool {
            !isEmpty && !other.isEmpty && maxX > other.minX && other.maxX > minX
                && maxY > other.minY && other.maxY > minY
        }
    }

    enum Zone: String, Equatable, Sendable {
        case topLeft = "top-left"
        case top
        case left
        case main
    }

    enum RowHeaderZone: String, Equatable, Sendable {
        case top
        case body
    }

    /// 0-based 闭区间合并范围（与 CellRef 原始行列一致）。
    struct MergeRange: Equatable, Sendable {
        var firstRow: Int
        var lastRow: Int
        var firstCol: Int
        var lastCol: Int

        func contains(row: Int, col: Int) -> Bool {
            row >= firstRow && row <= lastRow && col >= firstCol && col <= lastCol
        }

        var isSingleCell: Bool { firstRow == lastRow && firstCol == lastCol }
    }

    struct Input: Equatable, Sendable {
        var rowCount: Int
        var columnCount: Int
        var frozenRows: Int = 0
        var frozenColumns: Int = 0
        /// 顶部固定区的原始行下标（按显示顺序；CSV/TSV 传 [0]，XLSX 传 0..<R）。
        var topRowIndices: [Int] = []
        /// 主体区原始行下标（排序/筛选后顺序；R=0 时调用方可把未排序首行放在首位）。
        var bodyRowIndices: [Int] = []
        /// 列显示顺序（原始列下标；通常 0..<columnCount）。
        var columnIndices: [Int] = []
        var hiddenRows: Set<Int> = []
        var hiddenColumns: Set<Int> = []
        var rowHeights: [Int: Double] = [:]
        var columnWidths: [Int: Double] = [:]
        var defaultRowHeight: Double = 24
        var defaultColumnWidth: Double = 96
        var rowHeaderWidth: Double = 34
        var merges: [MergeRange] = []
    }

    struct CellLayout: Equatable, Sendable {
        let row: Int
        let col: Int
        let zone: Zone
        var cellKey: String { "\(row)-\(col)" }
        /// viewport 坐标（已应用滚动偏移；调用方按区域裁剪绘制）。
        var rect: Rect
        var readOnly: Bool
        var showsValue: Bool
        var coveredByMerge: Bool
        var degradedMerge: Bool
        var mergeSpanColumns: Int
    }

    struct RowHeaderLayout: Equatable, Sendable {
        let row: Int
        let zone: RowHeaderZone
        var rect: Rect
    }

    struct Regions: Equatable, Sendable {
        var topLeft: Rect
        var top: Rect
        var left: Rect
        var main: Rect
        var rowHeaderTop: Rect
        var rowHeaderBody: Rect
    }

    struct Frame: Equatable, Sendable {
        let fallbackReason: String?
        let fallbackDetail: String?
        let frozenRows: Int
        let frozenColumns: Int
        let rowHeaderWidth: Double
        let topHeight: Double
        let frozenWidth: Double
        let regions: Regions
        let cells: [CellLayout]
        let rowHeaders: [RowHeaderLayout]
        let degradedMerges: [MergeRange]
        let visibleRowIndices: [Int]
        let visibleColumnIndices: [Int]
        let contentWidth: Double
        let contentHeight: Double
    }

    struct ColumnStrip: Equatable, Sendable {
        var indices: [Int] = []
        var widths: [Double] = []
        var offsets: [Double] = [0]
        var total: Double { offsets.last ?? 0 }
    }

    struct RowStrip: Equatable, Sendable {
        var indices: [Int] = []
        var heights: [Double] = []
        var offsets: [Double] = [0]
        var total: Double { offsets.last ?? 0 }
    }

    struct Prepared: Equatable, Sendable {
        let input: Input
        let frozenRows: Int
        let frozenColumns: Int
        let top: RowStrip
        let body: RowStrip
        let fallbackBody: RowStrip
        let frozenCols: ColumnStrip
        let mainCols: ColumnStrip
        let fallbackCols: ColumnStrip
        let degradedMerges: [MergeRange]

        var rowHeaderWidth: Double { max(0, input.rowHeaderWidth) }
        var topHeight: Double { top.total }
        var frozenWidth: Double { frozenCols.total }
        var frozenRowsShown: Int { top.indices.count }
        var frozenColumnsShown: Int { frozenCols.indices.count }
    }

    private static func rowHeight(_ input: Input, _ row: Int) -> Double {
        if let custom = input.rowHeights[row], custom.isFinite {
            return max(1, custom)
        }
        return max(1, input.defaultRowHeight)
    }

    private static func colWidth(_ input: Input, _ col: Int) -> Double {
        if let custom = input.columnWidths[col], custom.isFinite {
            return max(1, custom)
        }
        return max(1, input.defaultColumnWidth)
    }

    private static func makeRows(_ indices: [Int], input: Input) -> RowStrip {
        var strip = RowStrip()
        strip.indices.reserveCapacity(indices.count)
        strip.heights.reserveCapacity(indices.count)
        strip.offsets.reserveCapacity(indices.count + 1)
        var seen = Set<Int>()
        var total = 0.0
        for row in indices where row >= 0 && row < input.rowCount
                && !input.hiddenRows.contains(row) && seen.insert(row).inserted {
            let height = rowHeight(input, row)
            strip.indices.append(row)
            strip.heights.append(height)
            total += height
            strip.offsets.append(total)
        }
        return strip
    }

    private static func makeCols(_ indices: [Int], input: Input) -> ColumnStrip {
        var strip = ColumnStrip()
        strip.indices.reserveCapacity(indices.count)
        strip.widths.reserveCapacity(indices.count)
        strip.offsets.reserveCapacity(indices.count + 1)
        var seen = Set<Int>()
        var total = 0.0
        for col in indices where col >= 0 && col < input.columnCount
                && !input.hiddenColumns.contains(col) && seen.insert(col).inserted {
            let width = colWidth(input, col)
            strip.indices.append(col)
            strip.widths.append(width)
            total += width
            strip.offsets.append(total)
        }
        return strip
    }

    static func prepare(_ input: Input) -> Prepared {
        let clampedFrozenRows = min(max(0, input.frozenRows), max(0, input.rowCount))
        let clampedFrozenColumns = min(max(0, input.frozenColumns), max(0, input.columnCount))
        let topStrip = makeRows(input.topRowIndices, input: input)
        let bodyStrip = makeRows(input.bodyRowIndices, input: input)
        let fallbackRows = makeRows(input.topRowIndices + input.bodyRowIndices, input: input)
        let columns = input.columnIndices.isEmpty
            ? Array(0..<max(0, input.columnCount)) : input.columnIndices
        let allCols = makeCols(columns, input: input)
        let frozenIndices = allCols.indices.filter { $0 < clampedFrozenColumns }
        let mainIndices = allCols.indices.filter { $0 >= clampedFrozenColumns }
        let frozenStrip = makeCols(frozenIndices, input: input)
        let mainStrip = makeCols(mainIndices, input: input)
        let fallbackCols = makeCols(frozenIndices + mainIndices, input: input)
        let degraded = input.merges.filter { merge in
            !merge.isSingleCell && (
                (clampedFrozenRows > 0 && merge.firstRow < clampedFrozenRows
                    && merge.lastRow >= clampedFrozenRows)
                || (clampedFrozenColumns > 0 && merge.firstCol < clampedFrozenColumns
                    && merge.lastCol >= clampedFrozenColumns)
            )
        }
        return Prepared(input: input, frozenRows: clampedFrozenRows,
                        frozenColumns: clampedFrozenColumns,
                        top: topStrip, body: bodyStrip, fallbackBody: fallbackRows,
                        frozenCols: frozenStrip, mainCols: mainStrip,
                        fallbackCols: fallbackCols, degradedMerges: degraded)
    }

    private static func fallbackCheck(_ prepared: Prepared, viewport: Size)
        -> (code: String, detail: String)? {
        let topHeight = prepared.topHeight
        let frozenWidth = prepared.frozenWidth
        let availableWidth = max(0, viewport.width - prepared.rowHeaderWidth)
        let availableHeight = max(0, viewport.height)
        if topHeight > 0, topHeight > availableHeight * 0.5 {
            return (fallbackCode, "frozen rows occupy more than 50% of the viewport height")
        }
        if frozenWidth > 0, frozenWidth > availableWidth * 0.5 {
            return (fallbackCode, "frozen columns occupy more than 50% of the available width")
        }
        if topHeight > 0, prepared.top.heights.contains(where: { $0 > availableHeight }) {
            return (fallbackCode, "a frozen row is taller than the viewport")
        }
        if frozenWidth > 0, prepared.frozenCols.widths.contains(where: { $0 > availableWidth }) {
            return (fallbackCode, "a frozen column is wider than the available viewport")
        }
        return nil
    }

    private static func visibleSlice(offsets: [Double], scroll: Double, length: Double,
                                     count: Int) -> Range<Int> {
        guard count > 0, offsets.count == count + 1, length > 0 else { return 0..<0 }
        let startScroll = max(0, scroll)
        let endScroll = startScroll + length
        // 仅二分，不遍历表：首个 bottom > startScroll 的行。
        var lo = 0
        var hi = count
        while lo < hi {
            let mid = (lo + hi) / 2
            if offsets[mid + 1] > startScroll { hi = mid } else { lo = mid + 1 }
        }
        let start = lo
        // 首个 top >= endScroll 的行（不含）。
        lo = start
        hi = count
        while lo < hi {
            let mid = (lo + hi) / 2
            if offsets[mid] >= endScroll { hi = mid } else { lo = mid + 1 }
        }
        return start..<max(start, lo)
    }

    private static func mergeContaining(_ merges: [MergeRange], row: Int, col: Int)
        -> MergeRange? {
        merges.first { $0.contains(row: row, col: col) }
    }

    static func frame(prepared: Prepared, viewport: Size, scrollX: Double,
                      scrollY: Double) -> Frame {
        let viewport = Size(width: max(0, viewport.width), height: max(0, viewport.height))
        if let fail = fallbackCheck(prepared, viewport: viewport) {
            return fallbackFrame(prepared: prepared, viewport: viewport,
                                 scrollX: scrollX, scrollY: scrollY, failure: fail)
        }
        let rowHeaderW = prepared.rowHeaderWidth
        let topH = prepared.topHeight
        let frozenW = prepared.frozenWidth
        let mainW = max(0, viewport.width - rowHeaderW - frozenW)
        let mainH = max(0, viewport.height - topH)
        let maxScrollX = max(0, prepared.mainCols.total - mainW)
        let maxScrollY = max(0, prepared.body.total - mainH)
        let effX = min(max(0, scrollX), maxScrollX)
        let effY = min(max(0, scrollY), maxScrollY)
        let regions = Regions(
            topLeft: Rect(x: rowHeaderW, y: 0, width: frozenW, height: topH),
            top: Rect(x: rowHeaderW + frozenW, y: 0, width: mainW, height: topH),
            left: Rect(x: rowHeaderW, y: topH, width: frozenW, height: mainH),
            main: Rect(x: rowHeaderW + frozenW, y: topH, width: mainW, height: mainH),
            rowHeaderTop: Rect(x: 0, y: 0, width: rowHeaderW, height: topH),
            rowHeaderBody: Rect(x: 0, y: topH, width: rowHeaderW, height: mainH))
        let visibleMainCols = visibleSlice(offsets: prepared.mainCols.offsets,
                                           scroll: effX, length: mainW,
                                           count: prepared.mainCols.indices.count)
        let visibleBodyRows = visibleSlice(offsets: prepared.body.offsets,
                                           scroll: effY, length: mainH,
                                           count: prepared.body.indices.count)
        var cells: [CellLayout] = []
        var rowHeaders: [RowHeaderLayout] = []
        let topColsFrozen = prepared.frozenCols.indices
        let mainCols = prepared.mainCols.indices
        let frozenCols = prepared.frozenCols.indices
        let topRows = prepared.top.indices
        let bodyRows = prepared.body.indices
        // 顶部行：冻结列 + 可见主体列
        for row in topRows {
            let ri = prepared.top.indices.firstIndex(of: row) ?? 0
            let y = prepared.top.offsets[ri]
            let h = prepared.top.heights[ri]
            rowHeaders.append(RowHeaderLayout(
                row: row, zone: .top,
                rect: Rect(x: 0, y: y, width: rowHeaderW, height: h)))
            for col in topColsFrozen {
                let ci = prepared.frozenCols.indices.firstIndex(of: col) ?? 0
                let x = rowHeaderW + prepared.frozenCols.offsets[ci]
                let w = prepared.frozenCols.widths[ci]
                var layout = CellLayout(row: row, col: col, zone: .topLeft,
                                        rect: Rect(x: x, y: y, width: w, height: h),
                                        readOnly: false, showsValue: true,
                                        coveredByMerge: false, degradedMerge: false,
                                        mergeSpanColumns: 1)
                layout = annotated(prepared: prepared, layout: layout,
                                   colIndices: topColsFrozen)
                cells.append(layout)
            }
            for col in visibleMainCols.map({ mainCols[$0] }) {
                let ci = prepared.mainCols.indices.firstIndex(of: col) ?? 0
                let x = rowHeaderW + frozenW + prepared.mainCols.offsets[ci] - effX
                let w = prepared.mainCols.widths[ci]
                var layout = CellLayout(row: row, col: col, zone: .top,
                                        rect: Rect(x: x, y: y, width: w, height: h),
                                        readOnly: false, showsValue: true,
                                        coveredByMerge: false, degradedMerge: false,
                                        mergeSpanColumns: 1)
                layout = annotated(prepared: prepared, layout: layout,
                                   colIndices: mainCols)
                if layout.rect.intersects(regions.top)
                    || layout.rect.x < regions.top.maxX && layout.rect.maxX > regions.top.minX {
                    cells.append(layout)
                }
            }
        }
        // 主体行：冻结列 + 可见主体列
        for offset in visibleBodyRows {
            let row = bodyRows[offset]
            let y = topH + prepared.body.offsets[offset] - effY
            let h = prepared.body.heights[offset]
            rowHeaders.append(RowHeaderLayout(
                row: row, zone: .body,
                rect: Rect(x: 0, y: y, width: rowHeaderW, height: h)))
            for col in frozenCols {
                let ci = prepared.frozenCols.indices.firstIndex(of: col) ?? 0
                let x = rowHeaderW + prepared.frozenCols.offsets[ci]
                let w = prepared.frozenCols.widths[ci]
                var layout = CellLayout(row: row, col: col, zone: .left,
                                        rect: Rect(x: x, y: y, width: w, height: h),
                                        readOnly: false, showsValue: true,
                                        coveredByMerge: false, degradedMerge: false,
                                        mergeSpanColumns: 1)
                layout = annotated(prepared: prepared, layout: layout,
                                   colIndices: frozenCols)
                cells.append(layout)
            }
            for col in visibleMainCols.map({ mainCols[$0] }) {
                let ci = prepared.mainCols.indices.firstIndex(of: col) ?? 0
                let x = rowHeaderW + frozenW + prepared.mainCols.offsets[ci] - effX
                let w = prepared.mainCols.widths[ci]
                var layout = CellLayout(row: row, col: col, zone: .main,
                                        rect: Rect(x: x, y: y, width: w, height: h),
                                        readOnly: false, showsValue: true,
                                        coveredByMerge: false, degradedMerge: false,
                                        mergeSpanColumns: 1)
                layout = annotated(prepared: prepared, layout: layout,
                                   colIndices: mainCols)
                if layout.rect.x < regions.main.maxX && layout.rect.maxX > regions.main.minX {
                    cells.append(layout)
                }
            }
        }
        let visibleCols = frozenCols + visibleMainCols.map { mainCols[$0] }
        return Frame(
            fallbackReason: nil, fallbackDetail: nil,
            frozenRows: prepared.frozenRows, frozenColumns: prepared.frozenColumns,
            rowHeaderWidth: rowHeaderW, topHeight: topH, frozenWidth: frozenW,
            regions: regions, cells: cells, rowHeaders: rowHeaders,
            degradedMerges: prepared.degradedMerges,
            visibleRowIndices: Array(Set(cells.map(\.row))).sorted(),
            visibleColumnIndices: Array(Set(visibleCols)).sorted(),
            contentWidth: rowHeaderW + frozenW + prepared.mainCols.total,
            contentHeight: topH + prepared.body.total)
    }

    private static func annotated(prepared: Prepared, layout: CellLayout,
                                  colIndices: [Int]) -> CellLayout {
        guard let merge = mergeContaining(prepared.input.merges,
                                          row: layout.row, col: layout.col) else {
            return layout
        }
        if prepared.degradedMerges.contains(merge) {
            let anchor = layout.row == merge.firstRow && layout.col == merge.firstCol
            var copy = layout
            copy.readOnly = true
            copy.degradedMerge = true
            copy.showsValue = anchor
            copy.coveredByMerge = false
            copy.mergeSpanColumns = 1
            return copy
        }
        let anchor = layout.row == merge.firstRow && layout.col == merge.firstCol
        var copy = layout
        if anchor {
            let matching = colIndices.filter { $0 >= merge.firstCol && $0 <= merge.lastCol }
            copy.mergeSpanColumns = max(1, matching.count)
            copy.rect.width = matching.reduce(0) {
                $0 + colWidth(prepared.input, $1)
            }
        } else {
            copy.coveredByMerge = true
            copy.readOnly = true
            copy.showsValue = false
        }
        return copy
    }

    private static func fallbackFrame(prepared: Prepared, viewport: Size,
                                      scrollX: Double, scrollY: Double,
                                      failure: (code: String, detail: String)) -> Frame {
        let rowHeaderW = prepared.rowHeaderWidth
        let mainW = max(0, viewport.width - rowHeaderW)
        let rows = prepared.fallbackBody
        let cols = prepared.fallbackCols
        let maxScrollX = max(0, cols.total - mainW)
        let maxScrollY = max(0, rows.total - viewport.height)
        let effX = min(max(0, scrollX), maxScrollX)
        let effY = min(max(0, scrollY), maxScrollY)
        let visibleRows = visibleSlice(offsets: rows.offsets, scroll: effY,
                                       length: viewport.height, count: rows.indices.count)
        let visibleCols = visibleSlice(offsets: cols.offsets, scroll: effX,
                                       length: mainW, count: cols.indices.count)
        let regions = Regions(
            topLeft: .zero, top: .zero, left: .zero,
            main: Rect(x: rowHeaderW, y: 0, width: mainW, height: viewport.height),
            rowHeaderTop: .zero,
            rowHeaderBody: Rect(x: 0, y: 0, width: rowHeaderW, height: viewport.height))
        var cells: [CellLayout] = []
        var rowHeaders: [RowHeaderLayout] = []
        for offset in visibleRows {
            let row = rows.indices[offset]
            let y = rows.offsets[offset] - effY
            let h = rows.heights[offset]
            rowHeaders.append(RowHeaderLayout(
                row: row, zone: .body,
                rect: Rect(x: 0, y: y, width: rowHeaderW, height: h)))
            for ci in visibleCols {
                let col = cols.indices[ci]
                let x = rowHeaderW + cols.offsets[ci] - effX
                let w = cols.widths[ci]
                var layout = CellLayout(row: row, col: col, zone: .main,
                                        rect: Rect(x: x, y: y, width: w, height: h),
                                        readOnly: false, showsValue: true,
                                        coveredByMerge: false, degradedMerge: false,
                                        mergeSpanColumns: 1)
                layout = annotated(prepared: prepared, layout: layout,
                                   colIndices: cols.indices)
                cells.append(layout)
            }
        }
        return Frame(
            fallbackReason: failure.code, fallbackDetail: failure.detail,
            frozenRows: prepared.frozenRows, frozenColumns: prepared.frozenColumns,
            rowHeaderWidth: rowHeaderW, topHeight: 0, frozenWidth: 0,
            regions: regions, cells: cells, rowHeaders: rowHeaders,
            degradedMerges: prepared.degradedMerges,
            visibleRowIndices: Array(Set(cells.map(\.row))).sorted(),
            visibleColumnIndices: Array(Set(cells.map(\.col))).sorted(),
            contentWidth: rowHeaderW + cols.total,
            contentHeight: rows.total)
    }

    /// 命中测试：返回原始 (row, col)（覆盖格由 anchor 矩形容纳；降级合并格各自命中）。
    static func hitTest(frame: Frame, point: Point) -> (row: Int, col: Int)? {
        for cell in frame.cells where !cell.coveredByMerge && cell.rect.contains(point) {
            return (cell.row, cell.col)
        }
        return nil
    }

    static func cell(in frame: Frame, row: Int, col: Int) -> CellLayout? {
        frame.cells.first { $0.row == row && $0.col == col }
    }

    static func isReadOnly(_ frame: Frame, row: Int, col: Int) -> Bool {
        cell(in: frame, row: row, col: col)?.readOnly == true
    }
}
