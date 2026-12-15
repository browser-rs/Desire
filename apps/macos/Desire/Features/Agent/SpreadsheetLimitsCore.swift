import Foundation

/// XLSX 大表查看/保存上限纯逻辑（v0.9.26 ⑦-1，Foundation-only，进 harness）：
/// 20,000 行 / 100 列可编辑视图；xlsx 走按格补丁保存永远允许，CSV/TSV 超限阻止覆盖保存。
nonisolated enum SpreadsheetLimitsCore {
    static let viewerMaxRows = 20_000
    static let viewerMaxCols = 100
    static let maxDisplayFormatCells = 1_000_000

    struct Limits: Equatable, Sendable {
        let maxRows: Int
        let maxCols: Int
    }

    enum SavePolicy: Equatable, Sendable {
        case allowed
        case blockedCSVOverflow
        case blockedColumnOverflow
    }

    enum StatusKind: Equatable, Sendable {
        case complete
        case cappedXLSX
        case cappedCSV
    }

    static func readLimits(isXLSX: Bool) -> Limits {
        _ = isXLSX
        return Limits(maxRows: viewerMaxRows, maxCols: viewerMaxCols)
    }

    static func rowCapHit(rowCount: Int, maxRows: Int = viewerMaxRows) -> Bool {
        rowCount >= maxRows
    }

    static func columnCapHit(columnCount: Int, maxCols: Int = viewerMaxCols) -> Bool {
        columnCount >= maxCols
    }

    static func savePolicy(isXLSX: Bool, rowCapHit: Bool, columnCapHit: Bool) -> SavePolicy {
        if isXLSX { return .allowed }
        if columnCapHit { return .blockedColumnOverflow }
        if rowCapHit { return .blockedCSVOverflow }
        return .allowed
    }

    static func statusKind(rowCapHit: Bool, isXLSX: Bool) -> StatusKind {
        guard rowCapHit else { return .complete }
        return isXLSX ? .cappedXLSX : .cappedCSV
    }
}
