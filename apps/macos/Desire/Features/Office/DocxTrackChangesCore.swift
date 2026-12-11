import Foundation

/// DOCX 作者侧修订（Track Changes）的最小 XML 生成（v0.9.17 ⑦-2，Foundation-only）。
///
/// 只处理简单纯文本段落：把原 run 包进 `<w:del>`（`<w:t>`→`<w:delText>`），
/// 再追加 `<w:ins>` 新文本；保留第一个 run 的 `w:rPr` 作格式。含内容控件/域/
/// 既有修订/文本框的段落拒绝（与 `DocxParagraphCore` 同一口径）。
nonisolated enum DocxTrackChangesCore {
    struct Result: Equatable {
        var xml: String
        var insertedID: Int?
        var deletedIDs: [Int]
    }

    static func nextRevisionID(in xml: String) -> Int {
        let regex = try? NSRegularExpression(pattern: #"w:id="([0-9]+)""#)
        let ns = xml as NSString
        let numbers = regex?.matches(in: xml,
                                     range: NSRange(location: 0, length: ns.length))
            .compactMap { match -> Int? in
                guard match.numberOfRanges > 1 else { return nil }
                return Int(ns.substring(with: match.range(at: 1)))
            } ?? []
        return (numbers.max() ?? 0) + 1
    }

    static func trackedReplacement(xml: String, index: Int, text: String,
                                   author: String, date: Date = Date(),
                                   startID: Int? = nil) -> Result? {
        guard index >= 1,
              let pRegex = try? NSRegularExpression(
                pattern: #"<w:p\b[^>]*>.*?</w:p>"#, options: [.dotMatchesLineSeparators])
        else { return nil }
        guard DocxParagraphCore.paragraphs(in: xml)
            .first(where: { $0.index == index })?.editable == true else { return nil }

        let ns = xml as NSString
        let matches = pRegex.matches(in: xml,
                                     range: NSRange(location: 0, length: ns.length))
        guard matches.indices.contains(index - 1) else { return nil }
        let match = matches[index - 1]
        var block = ns.substring(with: match.range)
        var nextID = startID ?? nextRevisionID(in: xml)
        let dateText = ISO8601DateFormatter().string(from: date)
        let safeAuthor = escapeAttribute(author)

        guard let runRegex = try? NSRegularExpression(
            pattern: #"<w:r\b[^>]*>.*?</w:r>"#, options: [.dotMatchesLineSeparators]) else {
            return nil
        }
        let blockNS = block as NSString
        let runs = runRegex.matches(in: block,
                                    range: NSRange(location: 0, length: blockNS.length))
        var deletedIDs: [Int] = []
        var rPr = ""
        if let firstRun = runs.first(where: {
            blockNS.substring(with: $0.range).contains("<w:t")
        }) {
            let run = blockNS.substring(with: firstRun.range)
            if let rPrRegex = try? NSRegularExpression(
                pattern: #"<w:rPr\b[^>]*>.*?</w:rPr>"#,
                options: [.dotMatchesLineSeparators]),
               let rPrMatch = rPrRegex.firstMatch(
                in: run, range: NSRange(location: 0, length: (run as NSString).length)) {
                rPr = (run as NSString).substring(with: rPrMatch.range)
            }
        }
        for runMatch in runs.reversed() {
            let run = blockNS.substring(with: runMatch.range)
            guard run.contains("<w:t") else { continue }
            let deletion = run
                .replacingOccurrences(of: "<w:t", with: "<w:delText")
                .replacingOccurrences(of: "</w:t>", with: "</w:delText>")
            let id = nextID
            nextID += 1
            deletedIDs.append(id)
            let wrapped = "<w:del w:id=\"\(id)\" w:author=\"\(safeAuthor)\" w:date=\"\(dateText)\">\(deletion)</w:del>"
            block = (block as NSString).replacingCharacters(in: runMatch.range,
                                                            with: wrapped)
        }

        var insertedID: Int?
        if !text.isEmpty {
            let id = nextID
            nextID += 1
            insertedID = id
            let insertion = "<w:ins w:id=\"\(id)\" w:author=\"\(safeAuthor)\" w:date=\"\(dateText)\"><w:r>\(rPr)<w:t xml:space=\"preserve\">\(escapeXML(text))</w:t></w:r></w:ins>"
            block = block.replacingOccurrences(of: "</w:p>",
                                               with: insertion + "</w:p>",
                                               options: .backwards)
        }
        guard !deletedIDs.isEmpty || insertedID != nil else { return nil }
        return Result(xml: ns.replacingCharacters(in: match.range, with: block),
                      insertedID: insertedID, deletedIDs: deletedIDs)
    }

    static func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func escapeAttribute(_ text: String) -> String {
        escapeXML(text).replacingOccurrences(of: "\"", with: "&quot;")
    }
}
