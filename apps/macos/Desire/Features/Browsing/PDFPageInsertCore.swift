import Foundation

/// PDF 工作台插入/追加页面纯逻辑（v0.9.45 O-18，Foundation-only，进 harness）。
///
/// 只做页码范围解析（复用 `PageRangeParser`）、插入槽位换算、数量/结果上限、
/// 撤销范围与页码夹紧计算；PDFKit 加载/加密拒绝/同源校验/保存回滚在
/// `PDFPageInsertService` 与 `PDFWorkbenchModel`。这里不触碰文件系统与 PDFKit。
nonisolated enum PDFPageInsertCore {
    /// 单份文档页数上限（目标与结果都受限）。
    static let maxPagesPerDocument = 2_000
    /// 单次插入选中页数上限。
    static let maxSelectedPages = 300
    /// 源 PDF 文件字节上限（100MB）。
    static let maxSourceFileBytes = 100 * 1024 * 1024

    struct Request: Equatable, Sendable {
        var targetPageCount: Int
        var sourcePageCount: Int
        var spec: String?
        var at: Int?

        init(targetPageCount: Int, sourcePageCount: Int,
             spec: String? = nil, at: Int? = nil) {
            self.targetPageCount = targetPageCount
            self.sourcePageCount = sourcePageCount
            self.spec = spec
            self.at = at
        }
    }

    struct Plan: Equatable, Sendable {
        /// 选中的源页下标（0-based，按 `PageRangeParser` 顺序、已去重）。
        var sourceIndices: [Int]
        var targetPageCount: Int
        var sourcePageCount: Int
        /// 0-based 插入槽位（0 = 第 1 页之前，targetPageCount = 末尾）。
        var insertionIndex: Int
        var resultPageCount: Int
        var warnings: [String]

        init(sourceIndices: [Int], targetPageCount: Int, sourcePageCount: Int,
             insertionIndex: Int, resultPageCount: Int,
             warnings: [String] = []) {
            self.sourceIndices = sourceIndices
            self.targetPageCount = targetPageCount
            self.sourcePageCount = sourcePageCount
            self.insertionIndex = insertionIndex
            self.resultPageCount = resultPageCount
            self.warnings = warnings
        }

        var insertedCount: Int { sourceIndices.count }
        /// 1-based 插入槽位（与 `Request.at` 同口径）。
        var insertionSlot: Int { insertionIndex + 1 }

        var bridgeJSON: [String: Any] {
            [
                "sourceIndices": sourceIndices,
                "inserted": insertedCount,
                "targetPageCount": targetPageCount,
                "sourcePageCount": sourcePageCount,
                "insertionIndex": insertionIndex,
                "insertionSlot": insertionSlot,
                "resultPageCount": resultPageCount,
                "warnings": warnings,
            ]
        }
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidRange = "invalid-range"
        case invalidIndex = "invalid-index"
        case tooManyPages = "too-many-pages"
        case resultTooLarge = "result-too-large"
    }

    // MARK: - 计划

    static func plan(_ request: Request) -> Result<Plan, Failure> {
        plan(targetPageCount: request.targetPageCount,
             sourcePageCount: request.sourcePageCount,
             spec: request.spec, at: request.at)
    }

    /// 校验目标/源页数、页码范围、插入槽位与结果上限，返回纯数据计划。
    static func plan(targetPageCount: Int, sourcePageCount: Int,
                     spec: String? = nil, at: Int? = nil) -> Result<Plan, Failure> {
        guard targetPageCount >= 1, targetPageCount <= maxPagesPerDocument else {
            return .failure(.invalidInput)
        }
        guard sourcePageCount >= 1 else { return .failure(.invalidInput) }

        let indices: [Int]
        let trimmed = (spec ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            guard sourcePageCount <= maxSelectedPages else {
                return .failure(.tooManyPages)
            }
            indices = Array(0..<sourcePageCount)
        } else {
            guard let parsed = PageRangeParser.parse(trimmed, pageCount: sourcePageCount),
                  !parsed.isEmpty else {
                return .failure(.invalidRange)
            }
            guard parsed.count <= maxSelectedPages else {
                return .failure(.tooManyPages)
            }
            indices = parsed
        }

        let insertionIndex: Int
        if let at {
            guard at >= 1, at <= targetPageCount + 1 else {
                return .failure(.invalidIndex)
            }
            insertionIndex = at - 1
        } else {
            // 缺省 = 追加到末尾（1-based slot targetPageCount + 1）。
            insertionIndex = targetPageCount
        }

        let resultPageCount = targetPageCount + indices.count
        guard resultPageCount <= maxPagesPerDocument else {
            return .failure(.resultTooLarge)
        }
        return .success(Plan(
            sourceIndices: indices,
            targetPageCount: targetPageCount,
            sourcePageCount: sourcePageCount,
            insertionIndex: insertionIndex,
            resultPageCount: resultPageCount,
            warnings: []))
    }

    /// 仅解析选页范围（空/缺省 = 全部源页；非法/空结果 = invalid-range）。
    static func selectedIndices(spec: String?, sourcePageCount: Int)
        -> Result<[Int], Failure> {
        guard sourcePageCount >= 1 else { return .failure(.invalidInput) }
        let trimmed = (spec ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            guard sourcePageCount <= maxSelectedPages else {
                return .failure(.tooManyPages)
            }
            return .success(Array(0..<sourcePageCount))
        }
        guard let parsed = PageRangeParser.parse(trimmed, pageCount: sourcePageCount),
              !parsed.isEmpty else {
            return .failure(.invalidRange)
        }
        guard parsed.count <= maxSelectedPages else {
            return .failure(.tooManyPages)
        }
        return .success(parsed)
    }

    /// 把 1-based `at`（缺省末尾）换算为 0-based 插入下标。
    static func insertionIndex(at: Int?, targetPageCount: Int)
        -> Result<Int, Failure> {
        guard targetPageCount >= 1, targetPageCount <= maxPagesPerDocument else {
            return .failure(.invalidInput)
        }
        guard let at else { return .success(targetPageCount) }
        guard at >= 1, at <= targetPageCount + 1 else {
            return .failure(.invalidIndex)
        }
        return .success(at - 1)
    }

    // MARK: - 撤销 / 页码夹紧

    /// 撤销插入时要删除的连续页区间；损坏状态返回 nil（调用方 no-op，不崩溃）。
    static func undoRange(pageCount: Int, count: Int, index: Int) -> Range<Int>? {
        guard count > 0, index >= 0, pageCount > count,
              index <= pageCount - count else { return nil }
        return index..<(index + count)
    }

    /// 插入后当前页的保持公式：插入点在当前页或之前时当前页顺延 n 页。
    static func adjustedPageIndex(current: Int, insertionIndex: Int,
                                  insertedCount: Int, newPageCount: Int) -> Int {
        guard newPageCount > 0 else { return 0 }
        let base = max(current, 0)
        let shifted = base + (insertionIndex <= base ? max(insertedCount, 0) : 0)
        return min(max(shifted, 0), newPageCount - 1)
    }

    /// 删除一段连续页（undo / 回滚）后夹紧当前页下标。
    static func pageIndexAfterRemoval(current: Int, range: Range<Int>,
                                      remainingPageCount: Int) -> Int {
        guard remainingPageCount > 0 else { return 0 }
        let clamped: Int
        if current >= range.upperBound {
            clamped = current - range.count
        } else if current >= range.lowerBound {
            clamped = range.lowerBound
        } else {
            clamped = current
        }
        return min(max(clamped, 0), remainingPageCount - 1)
    }
}
