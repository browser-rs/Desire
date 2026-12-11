import AppKit
import Foundation

/// `NSSpellChecker` 的宿主适配（v0.9.15 ①-2）。纯逻辑在 `SpellCheckCore`。
@MainActor
enum SpellCheckService {
    static func check(_ text: String, language: String? = nil) -> [SpellCheckCore.Misspelling] {
        let checker = NSSpellChecker.shared
        return SpellCheckCore.check(
            text: text,
            isMisspelled: { word in
                let range = checker.checkSpelling(
                    of: word, startingAt: 0, language: language,
                    wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
                return range.location != NSNotFound && range.length > 0
            },
            suggestions: { word in
                let range = NSRange(location: 0, length: (word as NSString).length)
                return checker.guesses(forWordRange: range, in: word,
                                       language: language,
                                       inSpellDocumentWithTag: 0) ?? []
            })
    }

    struct Row: Codable, Equatable {
        var word: String
        var location: Int
        var length: Int
        var suggestions: [String]
        var occurrences: Int
    }

    static func rows(_ text: String, language: String? = nil) -> [Row] {
        check(text, language: language).map {
            Row(word: $0.word, location: $0.range.location,
                length: $0.range.length, suggestions: $0.suggestions,
                occurrences: $0.occurrences)
        }
    }
}
