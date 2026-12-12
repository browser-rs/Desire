import Foundation

/// PPTX 幻灯片顺序（v0.9.19 F10，纯逻辑进 harness）。
///
/// 放映顺序在 `ppt/presentation.xml` 的 `<p:sldIdLst>` 里（每项一个 `r:id`），
/// 部件文件名 `slideN.xml` 与它无关——PowerPoint 重排幻灯片时不改文件名。
/// 查看器按放映顺序编号，而编辑器/图片替换/Rust 读取此前按文件名排序：
/// 在 PowerPoint 里调过顺序的 deck，编辑器改的不是查看器显示的那一页。
nonisolated enum PPTXSlideOrderCore {
    /// `<p:sldId ... r:id="rId2"/>` 的出现顺序（放映顺序）。
    static func slideRelationshipIDs(presentationXML: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: #"<p:sldId\b[^>]*\br:id="([^"]+)""#) else { return [] }
        let ns = presentationXML as NSString
        return regex.matches(in: presentationXML,
                             range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 1))
        }
    }

    /// presentation.xml.rels 里指向 `slides/slideN.xml` 的 rId → 部件号 N。
    static func slideRelationships(_ relsXML: String) -> [String: Int] {
        guard let regex = try? NSRegularExpression(
            pattern: #"<Relationship\b([^>]*)/?>"#) else { return [:] }
        let ns = relsXML as NSString
        var out: [String: Int] = [:]
        for match in regex.matches(in: relsXML, range: NSRange(location: 0, length: ns.length)) {
            let attrs = ns.substring(with: match.range(at: 1))
            guard let id = attribute("Id", attrs),
                  let target = attribute("Target", attrs),
                  let number = slidePartNumber(target) else { continue }
            out[id] = number
        }
        return out
    }

    /// "slides/slide3.xml" / "../slides/slide3.xml" → 3。
    static func slidePartNumber(_ target: String) -> Int? {
        let name = target.split(separator: "/").last.map(String.init) ?? target
        guard name.hasPrefix("slide"), name.hasSuffix(".xml") else { return nil }
        return Int(name.dropFirst(5).dropLast(4))
    }

    /// 放映顺序的部件号；任何一环缺失就退回 `fallback`（文件名顺序）。
    static func orderedSlideParts(presentationXML: String,
                                  relationships: [String: Int],
                                  fallback: [Int]) -> [Int] {
        let ordered = slideRelationshipIDs(presentationXML: presentationXML)
            .compactMap { relationships[$0] }
        return ordered.isEmpty ? fallback : ordered
    }

    private static func attribute(_ name: String, _ attrs: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: "\\b" + name + "=\"([^\"]+)\"") else { return nil }
        let ns = attrs as NSString
        guard let match = regex.firstMatch(in: attrs,
                                           range: NSRange(location: 0, length: ns.length))
        else { return nil }
        return ns.substring(with: match.range(at: 1))
    }
}
