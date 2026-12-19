import Foundation

/// PDF 工作台插入/追加页面纯逻辑单测（v0.9.45 O-18）。
/// 由 `tests/main.swift` 的聚合入口调用（本文件不直接改 main.swift）。
func testV0945PDFPageInsert() {
    func failure(target: Int, source: Int, spec: String? = nil, at: Int? = nil)
        -> PDFPageInsertCore.Failure? {
        switch PDFPageInsertCore.plan(
            targetPageCount: target, sourcePageCount: source, spec: spec, at: at) {
        case .success: return nil
        case .failure(let error): return error
        }
    }

    // MARK: - 常量 / 请求

    check("O-18 limits: 2000 pages / 300 selected / 100MB source",
          PDFPageInsertCore.maxPagesPerDocument == 2_000
            && PDFPageInsertCore.maxSelectedPages == 300
            && PDFPageInsertCore.maxSourceFileBytes == 100 * 1024 * 1024)
    let explicit = PDFPageInsertCore.Request(
        targetPageCount: 3, sourcePageCount: 5, spec: "2-3", at: 2)
    let explicitPlan = try? PDFPageInsertCore.plan(explicit).get()
    check("O-18 request: Request entry matches plan()",
          explicitPlan?.sourceIndices == [1, 2]
            && explicitPlan?.insertionIndex == 1
            && explicitPlan?.resultPageCount == 5)

    // MARK: - 范围解析（复用 PageRangeParser）

    let all = try? PDFPageInsertCore.plan(
        targetPageCount: 3, sourcePageCount: 5, spec: nil, at: nil).get()
    check("O-18 spec nil: all source pages, default append at end",
          all?.sourceIndices == [0, 1, 2, 3, 4]
            && all?.insertionIndex == 3
            && all?.insertionSlot == 4
            && all?.resultPageCount == 8
            && all?.insertedCount == 5
            && all?.warnings == [])
    let blank = try? PDFPageInsertCore.plan(
        targetPageCount: 3, sourcePageCount: 5, spec: "   ", at: 1).get()
    check("O-18 spec blank: all source pages, insertion before first",
          blank?.sourceIndices == [0, 1, 2, 3, 4]
            && blank?.insertionIndex == 0
            && blank?.resultPageCount == 8)
    let single = try? PDFPageInsertCore.plan(
        targetPageCount: 3, sourcePageCount: 5, spec: "2", at: 2).get()
    check("O-18 spec single page",
          single?.sourceIndices == [1] && single?.insertionIndex == 1
            && single?.resultPageCount == 4)
    let multi = try? PDFPageInsertCore.plan(
        targetPageCount: 4, sourcePageCount: 10, spec: "1-3,5,8-9", at: 5).get()
    check("O-18 spec multi ranges preserves spec order",
          multi?.sourceIndices == [0, 1, 2, 4, 7, 8]
            && multi?.resultPageCount == 10
            && multi?.insertionIndex == 4)
    let open = try? PDFPageInsertCore.plan(
        targetPageCount: 2, sourcePageCount: 5, spec: "3-", at: nil).get()
    check("O-18 spec open range to end",
          open?.sourceIndices == [2, 3, 4] && open?.resultPageCount == 5)
    let dup = try? PDFPageInsertCore.plan(
        targetPageCount: 2, sourcePageCount: 5, spec: "2,1,2,1-2", at: 1).get()
    check("O-18 spec duplicate pages dedupe and keep first order",
          dup?.sourceIndices == [1, 0])
    let clipped = try? PDFPageInsertCore.plan(
        targetPageCount: 2, sourcePageCount: 5, spec: "1,99", at: nil).get()
    check("O-18 spec out-of-range token clipped by parser",
          clipped?.sourceIndices == [0] && clipped?.resultPageCount == 3)
    let invalidCases: [(String, String?)] = [
        ("abc", "abc"), ("5-2", "5-2"), ("-3", "-3"), ("1-2-3", "1-2-3"),
        ("50-60", "50-60"), ("0", "0"),
    ]
    check("O-18 spec invalid/empty-result -> invalid-range",
          invalidCases.allSatisfy {
              failure(target: 3, source: 5, spec: $0.1, at: nil) == .invalidRange
          })
    let selected = PDFPageInsertCore.selectedIndices(spec: "4-5", sourcePageCount: 5)
    let selectedFailure = PDFPageInsertCore.selectedIndices(spec: "bad", sourcePageCount: 5)
    check("O-18 selectedIndices helper",
          (try? selected.get()) == [3, 4]
            && (try? selectedFailure.get()) == nil
            && selectedFailure == .failure(.invalidRange)
            && PDFPageInsertCore.selectedIndices(spec: nil, sourcePageCount: 0)
                == .failure(.invalidInput))

    // MARK: - at 槽位换算

    check("O-18 at 1 -> insertionIndex 0",
          failure(target: 3, source: 2, spec: "1", at: 1) == nil
            && (try? PDFPageInsertCore.plan(
                targetPageCount: 3, sourcePageCount: 2, spec: "1", at: 1).get())?
                .insertionIndex == 0)
    check("O-18 at targetPageCount+1 -> append index targetPageCount",
          (try? PDFPageInsertCore.plan(
            targetPageCount: 3, sourcePageCount: 2, spec: "1", at: 4).get())?
                .insertionIndex == 3)
    check("O-18 at nil -> default append",
          failure(target: 3, source: 2, spec: "1", at: nil) == nil
            && (try? PDFPageInsertCore.plan(
                targetPageCount: 3, sourcePageCount: 2, spec: "1", at: nil).get())?
                .insertionIndex == 3)
    check("O-18 at 0 / negative / target+2 -> invalid-index",
          failure(target: 3, source: 2, spec: "1", at: 0) == .invalidIndex
            && failure(target: 3, source: 2, spec: "1", at: -1) == .invalidIndex
            && failure(target: 3, source: 2, spec: "1", at: 5) == .invalidIndex
            && failure(target: 3, source: 2, spec: "1", at: 6) == .invalidIndex)
    let indexHelper = PDFPageInsertCore.insertionIndex(at: nil, targetPageCount: 4)
    let badIndexHelper = PDFPageInsertCore.insertionIndex(at: 6, targetPageCount: 4)
    check("O-18 insertionIndex helper",
          (try? indexHelper.get()) == 4
            && PDFPageInsertCore.insertionIndex(at: 5, targetPageCount: 4)
                == .success(4)
            && badIndexHelper == .failure(.invalidIndex))

    // MARK: - 页数 / 选页 / 结果上限

    check("O-18 target/source count guards -> invalid-input",
          failure(target: 0, source: 1, spec: "1", at: nil) == .invalidInput
            && failure(target: 2_001, source: 1, spec: "1", at: nil) == .invalidInput
            && failure(target: 1, source: 0, spec: "1", at: nil) == .invalidInput
            && failure(target: -1, source: 1, spec: "1", at: nil) == .invalidInput)
    check("O-18 selected 300 allowed, 301 -> too-many-pages",
          failure(target: 1, source: 400, spec: "1-300", at: nil) == nil
            && failure(target: 1, source: 400, spec: "1-301", at: nil) == .tooManyPages
            && failure(target: 1, source: 400, spec: "1-", at: nil) == .tooManyPages
            && failure(target: 1, source: 301, spec: nil, at: nil) == .tooManyPages)
    check("O-18 source > 300 with small selection allowed",
          failure(target: 1, source: 301, spec: "1-300", at: nil) == nil
            && (try? PDFPageInsertCore.plan(
                targetPageCount: 1, sourcePageCount: 301, spec: "1-2", at: nil).get())?
                .sourcePageCount == 301)
    check("O-18 result limit 2000 allowed / 2001 -> result-too-large",
          failure(target: 1_999, source: 2, spec: "1", at: nil) == nil
            && failure(target: 1_998, source: 3, spec: "1-2", at: nil) == nil
            && failure(target: 1_999, source: 2, spec: "1-2", at: nil) == .resultTooLarge
            && failure(target: 2_000, source: 1, spec: "1", at: nil) == .resultTooLarge
            && failure(target: 2_000, source: 1, spec: "1-1", at: 1) == .resultTooLarge)
    let boundary = try? PDFPageInsertCore.plan(
        targetPageCount: 1_998, sourcePageCount: 3, spec: "1,3", at: 1_999).get()
    check("O-18 boundary plan resultPageCount/slot",
          boundary?.resultPageCount == 2_000
            && boundary?.sourceIndices == [0, 2]
            && boundary?.insertionIndex == 1_998
            && boundary?.insertionSlot == 1_999)

    // MARK: - 撤销范围 / 页码夹紧

    func range(_ pageCount: Int, _ count: Int, _ index: Int) -> Range<Int>? {
        PDFPageInsertCore.undoRange(pageCount: pageCount, count: count, index: index)
    }
    check("O-18 undoRange valid boundaries",
          range(5, 2, 1) == 1..<3
            && range(5, 2, 3) == 3..<5
            && range(3, 2, 1) == 1..<3
            && range(2, 1, 1) == 1..<2
            && range(1, 0, 0) == nil)
    check("O-18 undoRange rejects corrupt states",
          range(3, 3, 0) == nil
            && range(3, 2, 2) == nil
            && range(3, 2, -1) == nil
            && range(3, 0, 0) == nil
            && range(0, 0, 0) == nil
            && range(1, 1, 0) == nil
            && range(1, 1, 1) == nil)
    check("O-18 adjustedPageIndex preserves current page when inserting after it",
          PDFPageInsertCore.adjustedPageIndex(
            current: 2, insertionIndex: 3, insertedCount: 2, newPageCount: 7) == 2
            && PDFPageInsertCore.adjustedPageIndex(
                current: 2, insertionIndex: 1, insertedCount: 2, newPageCount: 7) == 4
            && PDFPageInsertCore.adjustedPageIndex(
                current: 0, insertionIndex: 0, insertedCount: 2, newPageCount: 7) == 2
            && PDFPageInsertCore.adjustedPageIndex(
                current: 4, insertionIndex: 0, insertedCount: 2, newPageCount: 5) == 4
            && PDFPageInsertCore.adjustedPageIndex(
                current: 0, insertionIndex: 0, insertedCount: 0, newPageCount: 0) == 0)
    check("O-18 pageIndexAfterRemoval clamps into remaining pages",
          PDFPageInsertCore.pageIndexAfterRemoval(
            current: 4, range: 1..<3, remainingPageCount: 3) == 2
            && PDFPageInsertCore.pageIndexAfterRemoval(
                current: 1, range: 1..<3, remainingPageCount: 3) == 1
            && PDFPageInsertCore.pageIndexAfterRemoval(
                current: 0, range: 1..<3, remainingPageCount: 3) == 0
            && PDFPageInsertCore.pageIndexAfterRemoval(
                current: 4, range: 3..<5, remainingPageCount: 3) == 2
            && PDFPageInsertCore.pageIndexAfterRemoval(
                current: 2, range: 0..<2, remainingPageCount: 0) == 0)

    // MARK: - 桥 JSON 形态

    let planJSON = multi?.bridgeJSON ?? [:]
    check("O-18 plan bridgeJSON counts/indices",
          (planJSON["inserted"] as? Int) == 6
            && (planJSON["sourcePageCount"] as? Int) == 10
            && (planJSON["insertionIndex"] as? Int) == 4
            && (planJSON["insertionSlot"] as? Int) == 5
            && (planJSON["resultPageCount"] as? Int) == 10
            && (planJSON["sourceIndices"] as? [Int]) == [0, 1, 2, 4, 7, 8]
            && (try? JSONSerialization.data(withJSONObject: planJSON)) != nil)
}
