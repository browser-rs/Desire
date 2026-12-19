import Foundation

/// v0.9.44 B-15：过滤订阅规则清洗 Core 的纯逻辑断言。
/// Integration: call `testV0944FilterListCleanup()` from `tests/main.swift` and add
/// `FilterListCleanupCore.swift` + this file to `tests/run.sh` SOURCES.
func testV0944FilterListCleanup() {
    // MARK: 分类与统计真值

    let fixture = """
    ! comment one
    [Adblock Plus 2.0]

    ||ads.example.com^$third-party,script
    ||ads.example.com^$third-party,script
    ##.sponsored
    example.com##.ad
    @@||trusted.example.com^
    ||tracker.example.com^$foo
    /ads[0-9]+/
    """
    let fixtureResult = FilterListCleanupCore.clean(fixture)
    check("B-15 fixture: clean succeeds", {
        if case .success = fixtureResult { return true }
        return false
    }(), "\(fixtureResult)")
    if case .success(let report) = fixtureResult {
        eq("B-15 stats: input/kept/comment/blank/duplicate/unsupported/cosmetic/unknown",
           [report.stats.inputLines, report.stats.kept, report.stats.comments,
            report.stats.blank, report.stats.duplicates, report.stats.unsupported,
            report.stats.customCosmetic, report.stats.unknown],
           [10, 3, 2, 1, 1, 1, 2, 0])
        eq("B-15 cleanedText: keeps valid/exception/regex in order with trailing newline",
           report.cleanedText,
           "||ads.example.com^$third-party,script\n@@||trusted.example.com^\n/ads[0-9]+/\n")
        eq("B-15 samples: dropped lines capped at 7 with stable reasons",
           report.samples.map(\.line), [1, 2, 3, 5, 6, 7, 9])
        eq("B-15 samples: reason labels",
           report.samples.map(\.reason),
           ["comment", "comment", "blank", "duplicate", "cosmetic", "cosmetic", "unsupported-option"])
        let duplicate = report.samples.first { $0.line == 5 }
        eq("B-15 duplicate: records duplicateOf line number",
           duplicate?.duplicateOf ?? 0, 4)
        check("B-15 warnings: high-drop-ratio present and samples not truncated",
              report.warnings.contains("high-drop-ratio") && !report.samplesTruncated,
              "\(report.warnings)")
        check("B-15 cleaned output drops comments/blank/cosmetic/unsupported",
              !report.cleanedText.contains("comment one")
                && !report.cleanedText.contains(".sponsored")
                && !report.cleanedText.contains("$foo")
                && !report.cleanedText.contains("Adblock"))
    }

    // MARK: 注释 / 空白 / 元素隐藏 / 未知行

    eq("B-15 classify: ! comment", FilterListCleanupCore.classifyLine("! hello"), .comment)
    eq("B-15 classify: [Adblock Plus 2.0] header", FilterListCleanupCore.classifyLine("[Adblock Plus 2.0]"), .comment)
    eq("B-15 classify: unknown bracket line", FilterListCleanupCore.classifyLine("[Something]"), .unknown)
    eq("B-15 classify: # comment", FilterListCleanupCore.classifyLine("# hosts note"), .comment)
    eq("B-15 classify: # comment containing ## stays comment", FilterListCleanupCore.classifyLine("# note ##"), .comment)
    eq("B-15 classify: ## cosmetic", FilterListCleanupCore.classifyLine("##.ad"), .cosmetic)
    eq("B-15 classify: #@# exception hiding", FilterListCleanupCore.classifyLine("example.com#@#.ad"), .cosmetic)
    eq("B-15 classify: #?# extended hiding", FilterListCleanupCore.classifyLine("example.com#?#.ad"), .cosmetic)
    eq("B-15 classify: domain## cosmetic", FilterListCleanupCore.classifyLine("example.com,~a.example##.ad"), .cosmetic)
    eq("B-15 classify: empty selector is unknown", FilterListCleanupCore.classifyLine("example.com##"), .unknown)
    eq("B-15 classify: empty domain in cosmetic is unknown", FilterListCleanupCore.classifyLine("example.com,,b.example##.ad"), .unknown)
    eq("B-15 classify: blank", FilterListCleanupCore.classifyLine("   \t "), .blank)

    // MARK: 网络规则与选项白名单

    eq("B-15 classify: ||domain^ valid", FilterListCleanupCore.classifyLine("||a.com^"), .valid)
    eq("B-15 classify: ///regex/// valid", FilterListCleanupCore.classifyLine("/ads[0-9]+/"), .valid)
    eq("B-15 classify: exception kept separately", FilterListCleanupCore.classifyLine("@@||a.com^"), .exception)
    eq("B-15 classify: unknown option unsupportedOption", FilterListCleanupCore.classifyLine("||a.com^$foo"), .unsupportedOption)
    eq("B-15 classify: converter-recognized drop option unsupportedOption", FilterListCleanupCore.classifyLine("||a.com^$popup"), .unsupportedOption)
    eq("B-15 classify: empty option unsupportedOption", FilterListCleanupCore.classifyLine("||a.com^$"), .unsupportedOption)
    eq("B-15 classify: malformed domain option unsupportedOption", FilterListCleanupCore.classifyLine("||a.com^$domain=a|"), .unsupportedOption)
    eq("B-15 classify: domain include-only valid", FilterListCleanupCore.classifyLine("||a.com^$domain=a.com|b.a.com"), .valid)
eq("B-15 classify: domain mixed include/exclude unsupportedOption", FilterListCleanupCore.classifyLine("||a.com^$domain=a.com|~b.a.com"), .unsupportedOption)
    eq("B-15 classify: bare @@ is unknown", FilterListCleanupCore.classifyLine("@@"), .unknown)
    eq("B-15 classify: missing address is unknown", FilterListCleanupCore.classifyLine("$script"), .unknown)
    eq("B-15 classify: empty regex // unknown", FilterListCleanupCore.classifyLine("//"), .unknown)
    eq("B-15 classify: exception with unsupported option", FilterListCleanupCore.classifyLine("@@||a.com^$foo"), .unsupportedOption)

    check("B-15 whitelist: converter-supported scalars and domain= accepted",
          ["third-party", "~third-party", "image", "script", "stylesheet",
           "xmlhttprequest", "media", "font", "subdocument", "important",
           "domain=example.com", "domain=example.com|sub.example.com", "domain=~a.example|~b.example"]
            .allSatisfy { FilterListCleanupCore.isSupportedOption($0) })
    check("B-15 whitelist: unsupported/dropped/unknown options rejected",
          ["foo", "object", "other", "websocket", "popup", "document", "csp",
           "generichide", "elemhide", "~script", "domain=", "domain=a||b", "domain=a|~b", ""]
            .allSatisfy { !FilterListCleanupCore.isSupportedOption($0) })

    // MARK: 重复与顺序

    let caseSensitive = FilterListCleanupCore.clean("||A.example^\n||a.example^\n")
    if case .success(let report) = caseSensitive {
        eq("B-15 duplicate: case-sensitive keys kept separately",
           [report.stats.kept, report.stats.duplicates], [2, 0])
    } else {
        check("B-15 duplicate: case-sensitive clean succeeds", false, "\(caseSensitive)")
    }
    let trimmedDuplicate = FilterListCleanupCore.clean("||a.com^   \n  ||a.com^\n")
    if case .success(let report) = trimmedDuplicate {
        eq("B-15 duplicate: trim-normalized keys dedupe",
           [report.stats.kept, report.stats.duplicates], [1, 1])
        eq("B-15 duplicate: sample duplicateOf first line",
           report.samples.first?.duplicateOf ?? 0, 1)
    } else {
        check("B-15 duplicate: trim-normalized clean succeeds", false, "\(trimmedDuplicate)")
    }
    let ordered = FilterListCleanupCore.clean("||first.example^\n@@||ok.example^\n||last.example^\n")
    if case .success(let report) = ordered {
        eq("B-15 order: exceptions stay in original position",
           report.cleanedText,
           "||first.example^\n@@||ok.example^\n||last.example^\n")
    } else {
        check("B-15 order: clean succeeds", false, "\(ordered)")
    }

    // MARK: 选项开关

    let keepComments = FilterListCleanupCore.clean(
        "! keep me\n||a.com^\n",
        options: FilterListCleanupCore.Options(removeComments: false))
    if case .success(let report) = keepComments {
        eq("B-15 option: removeComments=false keeps comment line",
           report.cleanedText, "! keep me\n||a.com^\n")
        check("B-15 option: kept comment still counted as comment",
              report.stats.comments == 1 && report.stats.kept == 2)
    } else {
        check("B-15 option: keep comments clean succeeds", false, "\(keepComments)")
    }

    let keepBlank = FilterListCleanupCore.clean(
        "\n||a.com^\n\n",
        options: FilterListCleanupCore.Options(removeBlank: false))
    if case .success(let report) = keepBlank {
        eq("B-15 option: removeBlank=false keeps blank lines",
           report.cleanedText, "\n||a.com^\n\n")
        eq("B-15 option: blank count", report.stats.blank, 2)
    } else {
        check("B-15 option: keep blanks clean succeeds", false, "\(keepBlank)")
    }

    let keepDuplicates = FilterListCleanupCore.clean(
        "||a.com^\n||a.com^\n",
        options: FilterListCleanupCore.Options(removeDuplicates: false))
    if case .success(let report) = keepDuplicates {
        eq("B-15 option: removeDuplicates=false keeps both lines",
           [report.stats.kept, report.stats.duplicates], [2, 1])
        eq("B-15 option: kept duplicate output", report.cleanedText,
           "||a.com^\n||a.com^\n")
    } else {
        check("B-15 option: keep duplicates clean succeeds", false, "\(keepDuplicates)")
    }

    let keepUnsupported = FilterListCleanupCore.clean(
        "||a.com^$foo\n",
        options: FilterListCleanupCore.Options(dropUnsupported: false))
    if case .success(let report) = keepUnsupported {
        eq("B-15 option: dropUnsupported=false keeps original line",
           report.cleanedText, "||a.com^$foo\n")
        eq("B-15 option: unsupported counted", report.stats.unsupported, 1)
    } else {
        check("B-15 option: keep unsupported clean succeeds", false, "\(keepUnsupported)")
    }

    let keepCosmetic = FilterListCleanupCore.clean(
        "##.ad\nexample.com##.banner\n",
        options: FilterListCleanupCore.Options(dropCosmetic: false))
    if case .success(let report) = keepCosmetic {
        eq("B-15 option: dropCosmetic=false keeps hiding rules",
           report.cleanedText, "##.ad\nexample.com##.banner\n")
        eq("B-15 option: cosmetic counted", report.stats.customCosmetic, 2)
    } else {
        check("B-15 option: keep cosmetic clean succeeds", false, "\(keepCosmetic)")
    }

    let collapsed = FilterListCleanupCore.clean(
        "  ##div   .ad  \n||a.com^  \n",
        options: FilterListCleanupCore.Options(dropCosmetic: false))
    if case .success(let report) = collapsed {
        eq("B-15 option: normalizeWhitespace trims and collapses",
           report.cleanedText, "##div .ad\n||a.com^\n")
    } else {
        check("B-15 option: normalized clean succeeds", false, "\(collapsed)")
    }
    let preserved = FilterListCleanupCore.clean(
        "  ##div   .ad  \n||a.com^  \n",
        options: FilterListCleanupCore.Options(dropCosmetic: false, normalizeWhitespace: false))
    if case .success(let report) = preserved {
        eq("B-15 option: normalizeWhitespace=false preserves inner spacing",
           report.cleanedText, "##div   .ad\n||a.com^\n")
    } else {
        check("B-15 option: unnormalized clean succeeds", false, "\(preserved)")
    }

    // MARK: no-rules-kept / 空输入 / 超限

    if case .failure(let failure) = FilterListCleanupCore.clean("! only comment\n##.ad\n"),
       case .failure(let failure2) = FilterListCleanupCore.clean("||a.com^$foo\n") {
        check("B-15 no-rules-kept: comments/cosmetic/unsupported-only lists rejected",
              failure == .noRulesKept && failure2 == .noRulesKept)
    } else {
        check("B-15 no-rules-kept: defaults reject all-dropped lists", false)
    }
    check("B-15 empty-input: empty and whitespace inputs rejected",
          FilterListCleanupCore.clean("") == .failure(.emptyInput)
            && FilterListCleanupCore.clean("  \n\t\r\n") == .failure(.emptyInput))
    let huge = String(repeating: "a", count: FilterListCleanupCore.maxInputBytes + 1)
    check("B-15 input-too-large: over 5 MB rejected",
          FilterListCleanupCore.clean(huge) == .failure(.inputTooLarge))
    let tooManyLines = String(repeating: "! c\n", count: FilterListCleanupCore.maxLines + 1)
    check("B-15 input-too-large: over 200000 lines rejected",
          FilterListCleanupCore.clean(tooManyLines) == .failure(.inputTooLarge))
    let longLine = String(repeating: "a", count: FilterListCleanupCore.maxLineBytes + 1)
        + "\n||a.com^\n"
    check("B-15 invalid-input: single line over 8 KB rejected",
          FilterListCleanupCore.clean(longLine) == .failure(.invalidInput))

    // MARK: 行结束符 / BOM / 样本上限 / 预览截断

    let endings = FilterListCleanupCore.clean("||a.com^\r\n||b.com^\r||c.com^\n")
    if case .success(let report) = endings {
        eq("B-15 line endings: CRLF/CR normalize to LF",
           report.cleanedText, "||a.com^\n||b.com^\n||c.com^\n")
        eq("B-15 line endings: line count", report.stats.inputLines, 3)
    } else {
        check("B-15 line endings: clean succeeds", false, "\(endings)")
    }
    if case .success(let report) = FilterListCleanupCore.clean("\u{FEFF}||a.com^\n") {
        eq("B-15 BOM: stripped from first line", report.cleanedText, "||a.com^\n")
    } else {
        check("B-15 BOM: clean succeeds", false)
    }
    eq("B-15 lineCount: helper matches normalized lines",
       FilterListCleanupCore.lineCount(of: "a\r\nb\rc\n"), 3)

    var manyComments = ""
    for index in 0..<150 { manyComments += "! comment \(index)\n" }
    manyComments += "||a.com^\n"
    if case .success(let report) = FilterListCleanupCore.clean(manyComments) {
        check("B-15 samples: capped at 100 with truncation flag",
              report.samples.count == FilterListCleanupCore.maxSamples
                && report.samplesTruncated
                && report.stats.comments == 150
                && report.stats.kept == 1,
              "\(report.samples.count) truncated=\(report.samplesTruncated)")
    } else {
        check("B-15 samples: large comment fixture clean succeeds", false)
    }

    let longComment = "! " + String(repeating: "x", count: 120) + "\n||a.com^\n"
    if case .success(let report) = FilterListCleanupCore.clean(longComment),
       let sample = report.samples.first {
        check("B-15 sample preview: truncated to 80 chars plus ellipsis",
              sample.preview.count == FilterListCleanupCore.maxPreviewChars + 1
                && sample.preview.hasSuffix("…"),
              sample.preview)
    } else {
        check("B-15 sample preview: long comment clean succeeds", false)
    }

    let noWarning = FilterListCleanupCore.clean("||a.com^\n||b.com^\n||c.com^\n! one\n")
    if case .success(let report) = noWarning {
        check("B-15 warnings: no high-drop-ratio when most lines kept",
              report.warnings.isEmpty, "\(report.warnings)")
    } else {
        check("B-15 warnings: majority-kept clean succeeds", false)
    }

    // MARK: options / plan state / naming helpers

    if case .success(let defaults) = FilterListCleanupCore.parseOptions(nil) {
        check("B-15 options parse: defaults all true",
              defaults == FilterListCleanupCore.Options())
    } else {
        check("B-15 options parse: nil defaults", false)
    }
    let partialOptions: [String: Any] = [
        "removeComments": false, "dropCosmetic": false, "normalizeWhitespace": false,
    ]
    if case .success(let parsed) = FilterListCleanupCore.parseOptions(partialOptions) {
        check("B-15 options parse: partial booleans override only named fields",
              parsed.removeComments == false && parsed.dropCosmetic == false
                && parsed.normalizeWhitespace == false
                && parsed.removeBlank == true && parsed.removeDuplicates == true
                && parsed.dropUnsupported == true)
    } else {
        check("B-15 options parse: partial object", false)
    }
    let wrongTypeOptions: [String: Any] = ["removeComments": "no"]
    let numberOptions: [String: Any] = ["dropCosmetic": 1]
    check("B-15 options parse: wrong type / non-object rejected",
          FilterListCleanupCore.parseOptions(wrongTypeOptions) == .failure(.invalidInput)
            && FilterListCleanupCore.parseOptions(numberOptions) == .failure(.invalidInput)
            && FilterListCleanupCore.parseOptions("bad") == .failure(.invalidInput))
    if case .success(let defaults) = FilterListCleanupCore.parseOptions(NSNull()) {
        check("B-15 options parse: NSNull falls back to defaults",
              defaults == FilterListCleanupCore.Options())
    } else {
        check("B-15 options parse: NSNull defaults", false)
    }

    let expires = Date(timeIntervalSince1970: 2_000_000_000)
    eq("B-15 plan state: fresh when hash matches and not expired",
       FilterListCleanupCore.planState(sourceHash: "abc", currentHash: "abc",
                                       expiresAt: expires,
                                       now: expires.addingTimeInterval(-1)), .fresh)
    eq("B-15 plan state: stale when source hash differs",
       FilterListCleanupCore.planState(sourceHash: "abc", currentHash: "def",
                                       expiresAt: expires,
                                       now: expires.addingTimeInterval(-1)), .stale)
    eq("B-15 plan state: stale when source vanished",
       FilterListCleanupCore.planState(sourceHash: "abc", currentHash: nil,
                                       expiresAt: expires,
                                       now: expires.addingTimeInterval(-1)), .stale)
    eq("B-15 plan state: expired after lifetime",
       FilterListCleanupCore.planState(sourceHash: "abc", currentHash: "abc",
                                       expiresAt: expires,
                                       now: expires.addingTimeInterval(1)), .expired)

    eq("B-15 output name: list name suffix",
       FilterListCleanupCore.suggestedOutputName("EasyList China custom"),
       "EasyList China custom-cleaned.txt")
    eq("B-15 output name: file extension stripped",
       FilterListCleanupCore.suggestedOutputName("rules.txt"),
       "rules-cleaned.txt")
    eq("B-15 output name: path components sanitized",
       FilterListCleanupCore.suggestedOutputName("../a/b.abp"),
       "b-cleaned.txt")
    eq("B-15 output name: empty source fallback",
       FilterListCleanupCore.suggestedOutputName("   "),
       "rules-cleaned.txt")

    eq("B-15 unique name: no collision returns normalized base",
       FilterListCleanupCore.uniqueName(base: "  My   List ", existing: ["Other"]),
       "My List")
    eq("B-15 unique name: collision appends 2",
       FilterListCleanupCore.uniqueName(base: "My List", existing: ["my list"]),
       "My List 2")
    eq("B-15 unique name: next free suffix",
       FilterListCleanupCore.uniqueName(base: "My List", existing: ["My List", "My List 2"]),
       "My List 3")
    let longBase = String(repeating: "A", count: 60)
    let longUnique = FilterListCleanupCore.uniqueName(base: longBase, existing: [longBase])
    check("B-15 unique name: long collision stays within 60 chars",
          longUnique.count <= 60 && longUnique != longBase && longUnique.hasSuffix(" 2"),
          longUnique)

    check("B-15 failure codes/messages are stable and contain no rule text",
          FilterListCleanupCore.Failure.noRulesKept.rawValue == "no-rules-kept"
            && FilterListCleanupCore.Failure.outputExists.rawValue == "output-exists"
            && FilterListCleanupCore.Failure.unsupportedEncoding.rawValue == "unsupported-encoding"
            && FilterListCleanupCore.Failure.invalidInput.message.contains("invalid cleanup input"))
}
