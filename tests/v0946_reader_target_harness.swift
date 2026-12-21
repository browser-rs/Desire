import Foundation

/// v0.9.46 B-17：Reader 查找/打印目标路由与索引纯逻辑。
/// 由 `tests/main.swift` 聚合入口调用；`ReaderTargetCore.swift` 已在 SOURCES。
func testV0946ReaderTarget() {
    check("B-17 target raw values",
          ReaderTargetCore.Target.reader.rawValue == "reader"
            && ReaderTargetCore.Target.page.rawValue == "page"
            && ReaderTargetCore.Target.none.rawValue == "none")

    // findTarget 真值表
    check("B-17 findTarget: reading + ready -> reader regardless of hasPage",
          ReaderTargetCore.findTarget(isReadingMode: true, readerReady: true, hasPage: true) == .reader
            && ReaderTargetCore.findTarget(isReadingMode: true, readerReady: true, hasPage: false) == .reader)
    check("B-17 findTarget: reading + not ready -> none (never hidden page)",
          ReaderTargetCore.findTarget(isReadingMode: true, readerReady: false, hasPage: true) == .none
            && ReaderTargetCore.findTarget(isReadingMode: true, readerReady: false, hasPage: false) == .none)
    check("B-17 findTarget: non-reading -> page if page exists else none",
          ReaderTargetCore.findTarget(isReadingMode: false, readerReady: true, hasPage: true) == .page
            && ReaderTargetCore.findTarget(isReadingMode: false, readerReady: false, hasPage: true) == .page
            && ReaderTargetCore.findTarget(isReadingMode: false, readerReady: true, hasPage: false) == .none
            && ReaderTargetCore.findTarget(isReadingMode: false, readerReady: false, hasPage: false) == .none)

    // printTarget 真值表
    check("B-17 printTarget: reading ready + loaded -> reader",
          ReaderTargetCore.printTarget(isReadingMode: true, isLoading: false,
                                       readerReady: true, hasPage: true) == .reader)
    check("B-17 printTarget: reading loading -> none (never fallback to page)",
          ReaderTargetCore.printTarget(isReadingMode: true, isLoading: true,
                                       readerReady: true, hasPage: true) == .none)
    check("B-17 printTarget: reading not ready -> none",
          ReaderTargetCore.printTarget(isReadingMode: true, isLoading: false,
                                       readerReady: false, hasPage: true) == .none)
    check("B-17 printTarget: reading not ready + loading -> none",
          ReaderTargetCore.printTarget(isReadingMode: true, isLoading: true,
                                       readerReady: false, hasPage: false) == .none)
    check("B-17 printTarget: non-reading -> page if page exists else none",
          ReaderTargetCore.printTarget(isReadingMode: false, isLoading: true,
                                       readerReady: false, hasPage: true) == .page
            && ReaderTargetCore.printTarget(isReadingMode: false, isLoading: false,
                                            readerReady: true, hasPage: false) == .none)

    // steppedIndex
    check("B-17 steppedIndex: next wraps and previous wraps",
          ReaderTargetCore.steppedIndex(current: 0, count: 3, backwards: false) == 1
            && ReaderTargetCore.steppedIndex(current: 2, count: 3, backwards: false) == 0
            && ReaderTargetCore.steppedIndex(current: 0, count: 3, backwards: true) == 2
            && ReaderTargetCore.steppedIndex(current: 2, count: 3, backwards: true) == 1)
    check("B-17 steppedIndex: single match stays at 0",
          ReaderTargetCore.steppedIndex(current: 0, count: 1, backwards: false) == 0
            && ReaderTargetCore.steppedIndex(current: 0, count: 1, backwards: true) == 0)
    check("B-17 steppedIndex: count <= 0 -> -1",
          ReaderTargetCore.steppedIndex(current: 0, count: 0, backwards: false) == -1
            && ReaderTargetCore.steppedIndex(current: 5, count: -2, backwards: true) == -1)
    check("B-17 steppedIndex: negative current starts from first/last",
          ReaderTargetCore.steppedIndex(current: -1, count: 4, backwards: false) == 0
            && ReaderTargetCore.steppedIndex(current: -1, count: 4, backwards: true) == 3)
    check("B-17 steppedIndex: out-of-range current clamped",
          ReaderTargetCore.steppedIndex(current: 99, count: 4, backwards: false) == 0
            && ReaderTargetCore.steppedIndex(current: 99, count: 4, backwards: true) == 2)

    // ReaderFindOutcome empty defaults
    let empty = ReaderFindOutcome.empty
    check("B-17 outcome empty: zero count, -1 index, no match, no flags",
          empty.count == 0 && empty.currentIndex == -1 && !empty.hasMatch
            && empty.snippet.isEmpty && !empty.usedWholeWord && !empty.unsupportedWholeWord)
    let custom = ReaderFindOutcome(count: 3, currentIndex: 1, hasMatch: true,
                                   snippet: "…abc…", usedWholeWord: true,
                                   unsupportedWholeWord: false)
    check("B-17 outcome equality/value semantics",
          custom == ReaderFindOutcome(count: 3, currentIndex: 1, hasMatch: true,
                                      snippet: "…abc…", usedWholeWord: true,
                                      unsupportedWholeWord: false)
            && custom != empty)
    check("B-17 outcome unsupported fallback flag distinguishable",
          ReaderFindOutcome(count: 2, currentIndex: 0, hasMatch: true, snippet: "x",
                            usedWholeWord: false, unsupportedWholeWord: true)
            .unsupportedWholeWord)
}
