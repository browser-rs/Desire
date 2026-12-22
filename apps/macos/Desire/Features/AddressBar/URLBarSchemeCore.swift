import Foundation

/// Pure address-bar scheme detection used to highlight the custom `desire://`
/// scheme differently from ordinary protocols.
nonisolated enum URLBarSchemeCore {
    static let desireScheme = "desire://"

    /// Range of the leading `desire://` scheme (case-insensitive, ignoring
    /// leading whitespace), preserving the original casing in the range.
    static func desireSchemePrefixRange(in text: String) -> Range<String.Index>? {
        var start = text.startIndex
        while start < text.endIndex, text[start].isWhitespace {
            start = text.index(after: start)
        }
        guard start < text.endIndex else { return nil }
        let rest = text[start...]
        guard rest.count >= desireScheme.count,
              String(rest.prefix(desireScheme.count)).lowercased() == desireScheme,
              let end = text.index(start, offsetBy: desireScheme.count, limitedBy: text.endIndex) else {
            return nil
        }
        return start..<end
    }
}
