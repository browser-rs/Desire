import Foundation

/// PPTX 幻灯片结构（v0.9.20 ⑦-1，纯逻辑进 harness）：只动
/// `ppt/presentation.xml` 的 `<p:sldIdLst>` 与属性——放映顺序、删除、复制位；隐藏标记
/// 落在**幻灯片部件**的根元素上（`<p:sld show="0">`，规范位置）。部件级操作（复制
/// slideN.xml、同步 rels 与 Content-Types、改部件上的隐藏标记）在
/// `PresentationSlideStructure`（IO 层）。编号一律**放映顺序**（与 F10 一致）。
nonisolated enum PPTXSlideStructureCore {
    struct Entry: Equatable {
        let slideID: Int
        let relationshipID: String
        /// **旧版**隐藏标记：v0.9.20 把它写在了 `<p:sldId show="0"/>` 上——规范里这个元素
        /// 只有 `id` 与 `r:id`，别的应用不认。只为认 v0.9.20 写过的文件；新写出的文件不再有它。
        var hidden: Bool
    }

    enum StructureError: Error, Equatable {
        case malformed
        case indexOutOfRange(Int)
        case needsTwoSlides
    }

    /// `<p:sldIdLst>` 里的条目（顺序 = 放映顺序）。解析失败返回 nil。
    /// `hidden` 只是旧版标记；一页到底隐不隐藏用 `isHidden(legacyFlag:slideXML:)`。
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

    /// 重建 `<p:sldIdLst>`（保持其余 XML 原样）。条目只写 `id` 与 `r:id`——隐藏标记在部件上，
    /// 旧版写在条目上的 `show` 由此去掉（IO 层负责先把旧标记迁到部件上）。
    static func rebuilding(_ presentationXML: String, entries: [Entry]) -> String? {
        guard let listRange = presentationXML.range(of: "<p:sldIdLst>"),
              let endRange = presentationXML.range(of: "</p:sldIdLst>") else { return nil }
        let body = entries.map { entry in
            "<p:sldId id=\"\(entry.slideID)\" r:id=\"\(entry.relationshipID)\"/>"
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
                          slideID: Int, relationshipID: String,
                          hidden: Bool? = nil)
        -> Result<String, StructureError> {
        guard var entries = entries(xml) else { return .failure(.malformed) }
        guard index >= 0, index < entries.count else {
            return .failure(.indexOutOfRange(index))
        }
        let position = min(index + 1, entries.count)
        entries.insert(Entry(slideID: slideID, relationshipID: relationshipID,
                             hidden: hidden ?? entries[index].hidden),
                       at: position)
        return rebuilding(xml, entries: entries).map { Result.success($0) }
            ?? .failure(.malformed)
    }

    // MARK: 隐藏标记——规范位置是幻灯片部件的根元素

    /// 幻灯片部件是否被隐藏。ISO/IEC 29500 的 `CT_Slide`（部件根元素 `<p:sld>`）有一个
    /// `show` 属性："Specifies that the current slide should be shown in slide show. If this
    /// attribute is omitted then a value of true is assumed." 而 `<p:sldIdLst>` 的条目
    /// （`CT_SlideId`）只有 `id` 与 `r:id`——v0.9.20 把标记写在了那里，PowerPoint / Keynote
    /// 既不认、也不把自己的隐藏页写在那里。只认**根元素**上的属性：`showMasterSp`、内层
    /// 元素上的同名属性都不算。
    static func isHidden(slideXML: String) -> Bool {
        guard let range = rootStartRange(of: slideXML),
              let attribute = showAttribute(in: (slideXML as NSString).substring(with: range)) else {
            return false
        }
        return attribute.value == "0" || attribute.value == "false"
    }

    /// 一页到底隐不隐藏：规范位置，或 v0.9.20 留在 `<p:sldId>` 上的旧标记。
    static func isHidden(legacyFlag: Bool, slideXML: String) -> Bool {
        legacyFlag || isHidden(slideXML: slideXML)
    }

    /// 在幻灯片部件根元素上加 / 去 `show="0"`，其余原文不动。找不到 `<p:sld>` 根元素返回 nil。
    /// 属性值用单引号或双引号都认；已有的属性隐藏时规范成 `show="0"`，显示时整个去掉。
    static func settingHidden(inSlideXML xml: String, hidden: Bool) -> String? {
        guard let range = rootStartRange(of: xml) else { return nil }
        let source = xml as NSString
        let tag = source.substring(with: range)
        let replacement: String
        if let attribute = showAttribute(in: tag) {
            // 已有这个属性：隐藏 = 规范成 show="0"；显示是缺省值，连同前面那个空白一起去掉。
            replacement = (tag as NSString).replacingCharacters(
                in: attribute.range, with: hidden ? " show=\"0\"" : "")
        } else {
            guard hidden else { return xml }
            // 插在起始标签的收尾之前：`>` 是普通闭合，`/>` 是自闭合。
            let needsSpace = tag.hasSuffix("/>") ? 2 : 1
            replacement = String(tag.dropLast(needsSpace)) + " show=\"0\""
                + (needsSpace == 2 ? "/>" : ">")
        }
        return source.replacingCharacters(in: range, with: replacement)
    }

    /// 幻灯片部件根元素起始标签 `<p:sld …>` 的范围（到第一个 `>` 为止）。
    private static func rootStartRange(of xml: String) -> NSRange? {
        guard let regex = try? NSRegularExpression(pattern: "<p:sld(?=[\\s/>])[^>]*>") else {
            return nil
        }
        let source = xml as NSString
        return regex.firstMatch(in: xml, range: NSRange(location: 0, length: source.length))?.range
    }

    /// 起始标签里的 `show` 属性：整体范围（含前面的空白，所以 `showMasterSp` 不算）与引号里的值。
    private static func showAttribute(in startTag: String) -> (range: NSRange, value: String)? {
        guard let regex = try? NSRegularExpression(pattern: "\\sshow\\s*=\\s*[\"']([^\"']*)[\"']") else {
            return nil
        }
        let source = startTag as NSString
        guard let match = regex.firstMatch(in: startTag,
                                           range: NSRange(location: 0, length: source.length)),
              match.numberOfRanges >= 2 else { return nil }
        return (match.range, source.substring(with: match.range(at: 1)))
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
