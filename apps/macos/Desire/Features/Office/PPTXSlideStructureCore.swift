import Foundation

/// PPTX 幻灯片结构（v0.9.20 ⑦-1，纯逻辑进 harness）：只动
/// `ppt/presentation.xml` 的 `<p:sldIdLst>` 与属性——放映顺序、删除、复制位、
/// 隐藏标记。部件级操作（复制 slideN.xml、同步 rels 与 Content-Types）在
/// `PresentationSlideStructure`（IO 层）。编号一律**放映顺序**（与 F10 一致）。
nonisolated enum PPTXSlideStructureCore {
    struct Entry: Equatable {
        let slideID: Int
        let relationshipID: String
        var hidden: Bool
    }

    enum StructureError: Error, Equatable {
        case malformed
        case indexOutOfRange(Int)
        case needsTwoSlides
    }

    /// `<p:sldIdLst>` 里的条目（顺序 = 放映顺序）。解析失败返回 nil。
    static func entries(_ presentationXML: String) -> [Entry]? {
        guard let listRange = presentationXML.range(of: "<p:sldIdLst>"),
              let endRange = presentationXML.range(of: "</p:sldIdLst>"),
              listRange.upperBound <= endRange.lowerBound else { return nil }
        let body = String(presentationXML[listRange.upperBound..<endRange.lowerBound])
        guard let regex = try? NSRegularExpression(pattern: "<p:sldId\\b([^>]*)/>") else {
            return nil
        }
        let source = body as NSString
        var out: [Entry] = []
        for match in regex.matches(in: body,
                                   range: NSRange(location: 0, length: source.length)) {
            guard match.numberOfRanges >= 2 else { return nil }
            let attrs = source.substring(with: match.range(at: 1))
            guard let id = attribute("id", attrs).flatMap(Int.init),
                  let relID = attribute("r:id", attrs) else { return nil }
            out.append(Entry(slideID: id, relationshipID: relID,
                             hidden: attribute("show", attrs) == "0"))
        }
        return out
    }

    /// 重建 `<p:sldIdLst>`（保持其余 XML 原样）。
    static func rebuilding(_ presentationXML: String, entries: [Entry]) -> String? {
        guard let listRange = presentationXML.range(of: "<p:sldIdLst>"),
              let endRange = presentationXML.range(of: "</p:sldIdLst>") else { return nil }
        let body = entries.map { entry -> String in
            var attrs = "id=\"\(entry.slideID)\" r:id=\"\(entry.relationshipID)\""
            if entry.hidden { attrs += " show=\"0\"" }
            return "<p:sldId \(attrs)/>"
        }.joined()
        var rebuilt = String(presentationXML[..<listRange.lowerBound])
        rebuilt += "<p:sldIdLst>"
        rebuilt += body
        rebuilt += String(presentationXML.suffix(from: endRange.lowerBound))
        return rebuilt
    }

    static func reorder(_ xml: String, from: Int, to: Int) -> Result<String, StructureError> {
        guard var entries = entries(xml) else { return .failure(.malformed) }
        guard from >= 0, from < entries.count, to >= 0, to < entries.count else {
            return .failure(.indexOutOfRange(max(from, to)))
        }
        let entry = entries.remove(at: from)
        entries.insert(entry, at: to)
        return rebuilding(xml, entries: entries).map { Result.success($0) }
            ?? .failure(.malformed)
    }

    /// 删除第 index 项：返回更新后的 presentation.xml 与被删条目的 r:id
    ///（IO 层据此同步 rels / Content-Types / 删部件）。
    static func removing(_ xml: String, index: Int)
        -> Result<(xml: String, relationshipID: String), StructureError> {
        guard var entries = entries(xml) else { return .failure(.malformed) }
        guard index >= 0, index < entries.count else {
            return .failure(.indexOutOfRange(index))
        }
        let removed = entries.remove(at: index)
        guard entries.count >= 1 else { return .failure(.needsTwoSlides) }
        guard let rebuilt = rebuilding(xml, entries: entries) else {
            return .failure(.malformed)
        }
        return .success((xml: rebuilt, relationshipID: removed.relationshipID))
    }

    /// 复制：在 index 之后插入新条目（id 与 rId 由 IO 层分配）。
    static func inserting(_ xml: String, after index: Int,
                          slideID: Int, relationshipID: String)
        -> Result<String, StructureError> {
        guard var entries = entries(xml) else { return .failure(.malformed) }
        guard index >= 0, index < entries.count else {
            return .failure(.indexOutOfRange(index))
        }
        let position = min(index + 1, entries.count)
        entries.insert(Entry(slideID: slideID, relationshipID: relationshipID,
                             hidden: entries[index].hidden),
                       at: position)
        return rebuilding(xml, entries: entries).map { Result.success($0) }
            ?? .failure(.malformed)
    }

    static func settingHidden(_ xml: String, index: Int, hidden: Bool)
        -> Result<String, StructureError> {
        guard var entries = entries(xml) else { return .failure(.malformed) }
        guard index >= 0, index < entries.count else {
            return .failure(.indexOutOfRange(index))
        }
        entries[index].hidden = hidden
        return rebuilding(xml, entries: entries).map { Result.success($0) }
            ?? .failure(.malformed)
    }

    /// rels 里 r:id → slide 部件路径。
    static func slidePath(for relationshipID: String, in relsXML: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "<Relationship\\b([^>]*)/>") else {
            return nil
        }
        let source = relsXML as NSString
        for match in regex.matches(in: relsXML,
                                   range: NSRange(location: 0, length: source.length)) {
            guard match.numberOfRanges >= 2 else { continue }
            let attrs = source.substring(with: match.range(at: 1))
            guard attribute("Id", attrs) == relationshipID else { continue }
            guard let target = attribute("Target", attrs) else { return nil }
            return target.hasPrefix("/") ? String(target.dropFirst()) : "ppt/" + target
        }
        return nil
    }

    /// 属性取值：先找 `name="`，再找 `r:name="`（r:id 等）；简单扫描，够用。
    private static func attribute(_ name: String, _ attrs: String) -> String? {
        for key in [name, "r:" + name] {
            if let range = attrs.range(of: key + "=\"") {
                let rest = attrs[range.upperBound...]
                if let end = rest.firstIndex(of: "\"") {
                    return String(rest[..<end])
                }
            }
        }
        return nil
    }
}
