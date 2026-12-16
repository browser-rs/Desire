import AppKit
import SwiftUI

/// 冻结窗格离屏快照夹具（v0.9.30 ⑦-1）：使用真实 Core 帧渲染四区与跨界合并降级，
/// 供 `/panel/snapshot?name=sheetfrozenpanes` 在无屏幕/锁屏时也能留下视觉证据。
struct SpreadsheetFrozenPaneSnapshotView: View {
    typealias Core = SpreadsheetPaneLayoutCore

    struct Demo {
        let rows: [[String]]
        let frame: Core.Frame
        let viewportWidth: Double
        let viewportHeight: Double
    }

    let demo: Demo

    static func demo() -> Demo {
        let rowCount = 18
        let columnCount = 7
        var rows: [[String]] = []
        for row in 0..<rowCount {
            var line: [String] = []
            for col in 0..<columnCount {
                if row == 0 {
                    line.append(["Region", "Owner", "Plan", "Q1", "Q2", "Q3", "Q4"][col])
                } else if row == 1 {
                    line.append(["North", "Ada", "Plus", "120", "135", "150", "160"][col])
                } else {
                    line.append("R\(row + 1)C\(col + 1)")
                }
            }
            rows.append(line)
        }
        let topRows = [0, 1]
        let bodyRows = Array(2..<rowCount)
        let merges = [
            Core.MergeRange(firstRow: 0, lastRow: 0, firstCol: 1, lastCol: 2),
            Core.MergeRange(firstRow: 1, lastRow: 2, firstCol: 1, lastCol: 1),
            Core.MergeRange(firstRow: 3, lastRow: 3, firstCol: 3, lastCol: 4),
        ]
        let input = Core.Input(
            rowCount: rowCount, columnCount: columnCount,
            frozenRows: 2, frozenColumns: 2,
            topRowIndices: topRows, bodyRowIndices: bodyRows,
            columnIndices: Array(0..<columnCount),
            hiddenRows: [], hiddenColumns: [],
            rowHeights: [0: 28, 1: 26],
            columnWidths: [0: 106, 1: 96, 2: 92, 3: 96, 4: 92, 5: 88, 6: 90],
            defaultRowHeight: 26, defaultColumnWidth: 96,
            rowHeaderWidth: 34, merges: merges)
        let prepared = Core.prepare(input)
        let frame = Core.frame(prepared: prepared,
                               viewport: .init(width: 580, height: 360),
                               scrollX: 56, scrollY: 62)
        return Demo(rows: rows, frame: frame, viewportWidth: 580, viewportHeight: 360)
    }

    var body: some View {
        let frame = demo.frame
        ZStack(alignment: .topLeading) {
            Color(nsColor: .windowBackgroundColor)
            paneCells(frame.regions.topLeft, zone: .topLeft, cells: frame.cells)
            paneCells(frame.regions.top, zone: .top, cells: frame.cells)
            paneCells(frame.regions.left, zone: .left, cells: frame.cells)
            paneCells(frame.regions.main, zone: .main, cells: frame.cells)
            paneHeaders(frame.regions.rowHeaderTop, zone: .top, headers: frame.rowHeaders)
            paneHeaders(frame.regions.rowHeaderBody, zone: .body, headers: frame.rowHeaders)
        }
        .frame(width: demo.viewportWidth, height: demo.viewportHeight, alignment: .topLeading)
        .clipped()
    }

    @ViewBuilder
    private func paneCells(_ region: Core.Rect, zone: Core.Zone,
                           cells: [Core.CellLayout]) -> some View {
        let matching = cells.filter { $0.zone == zone && !$0.coveredByMerge }
        if region.width > 0.5 && region.height > 0.5 {
            ZStack(alignment: .topLeading) {
                ForEach(matching, id: \.cellKey) { cell in
                    snapshotCell(cell)
                        .offset(x: cell.rect.x - region.x, y: cell.rect.y - region.y)
                }
            }
            .frame(width: region.width, height: region.height, alignment: .topLeading)
            .clipped()
            .offset(x: region.x, y: region.y)
        }
    }

    private func snapshotCell(_ cell: Core.CellLayout) -> some View {
        let value = demo.rows.indices.contains(cell.row)
            && demo.rows[cell.row].indices.contains(cell.col)
            ? demo.rows[cell.row][cell.col] : ""
        return ZStack(alignment: .leading) {
            Rectangle()
                .fill(cellZoneTint(cell.zone))
            if cell.degradedMerge && !cell.showsValue {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
                    .padding(.leading, 8)
            } else {
                Text(value)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
            }
        }
        .frame(width: max(1, cell.rect.width), height: max(1, cell.rect.height),
               alignment: .leading)
        .overlay(alignment: .bottom) { Divider().opacity(0.3) }
        .overlay(alignment: .trailing) { Divider().opacity(0.3) }
        .overlay {
            if cell.degradedMerge {
                Rectangle()
                    .strokeBorder(Color.orange.opacity(0.7),
                                  style: StrokeStyle(lineWidth: 1.2, dash: [4, 2]))
            }
        }
    }

    private func cellZoneTint(_ zone: Core.Zone) -> Color {
        switch zone {
        case .topLeft: return Color(nsColor: .controlAccentColor).opacity(0.07)
        case .top: return Color.blue.opacity(0.035)
        case .left: return Color.green.opacity(0.035)
        case .main: return Color(nsColor: .controlBackgroundColor)
        }
    }

    @ViewBuilder
    private func paneHeaders(_ region: Core.Rect, zone: Core.RowHeaderZone,
                             headers: [Core.RowHeaderLayout]) -> some View {
        let matching = headers.filter { $0.zone == zone }
        if region.width > 0.5 && region.height > 0.5 {
            ZStack(alignment: .topLeading) {
                ForEach(Array(matching.enumerated()), id: \.offset) { _, header in
                    Text("\(header.row + 1)")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .padding(.trailing, 4)
                        .frame(width: max(1, header.rect.width),
                               height: max(1, header.rect.height),
                               alignment: .trailing)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .overlay(alignment: .bottom) { Divider().opacity(0.3) }
                        .offset(x: header.rect.x - region.x, y: header.rect.y - region.y)
                }
            }
            .frame(width: region.width, height: region.height, alignment: .topLeading)
            .clipped()
            .offset(x: region.x, y: region.y)
        }
    }
}
