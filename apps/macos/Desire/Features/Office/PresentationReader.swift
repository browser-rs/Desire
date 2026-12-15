import Foundation

/// PPTX 解包读取（v0.8.26 办公增强）：按 `ppt/presentation.xml` 的 sldId 顺序
/// 取幻灯片，逐页解析标题/要点，并顺着 slide rels 找备注页。
/// 只用系统自带 `/usr/bin/unzip`（与 ArchiveKit 同源），零第三方依赖。
nonisolated struct PresentationReadError: Error, Equatable, Sendable {
    var message: String
}

nonisolated struct PresentationDocument: Sendable {
    var title: String
    var slides: [PresentationSlide]
}

nonisolated enum PresentationReader {

    nonisolated static func read(url: URL, maxSlides: Int = 200,
                     includeNotes: Bool = true) -> Result<PresentationDocument, PresentationReadError> {
        let ext = url.pathExtension.lowercased()
        guard ext == "pptx" else {
            if ext == "ppt" {
                return .failure(PresentationReadError(message: "Legacy .ppt (binary) is not supported — save it as .pptx and try again."))
            }
            return .failure(PresentationReadError(message: "Not a PowerPoint presentation (.pptx expected)."))
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .failure(PresentationReadError(message: "File not found."))
        }

        let presentationXML = unzipEntry(url, "ppt/presentation.xml") ?? Data()
        let presentationText = String(data: presentationXML, encoding: .utf8) ?? ""
        let order = slideOrder(presentationText)
        guard !order.isEmpty else {
            return .failure(PresentationReadError(message: "No slides found (not a valid .pptx?)."))
        }
        let rels = relationshipTargets(
            String(data: unzipEntry(url, "ppt/_rels/presentation.xml.rels") ?? Data(),
                   encoding: .utf8) ?? "")
        // 隐藏标记（v0.9.21 ⑦-1a）：规范位置是幻灯片部件根元素的 `show="0"`（逐页读部件时看）。
        // 这里只取 v0.9.20 留在 `<p:sldId>` 上的旧标记，与放映顺序一一对应，只为认旧文件。
        let legacyHidden = PPTXSlideStructureCore.entries(presentationText)?.map(\.hidden) ?? []

        let authorsXML = unzipEntry(url, PPTXCommentCore.authorsPartPath)
            .flatMap { String(data: $0, encoding: .utf8) }
        let authors = authorsXML.map(PPTXCommentCore.parseAuthors) ?? [:]
        var slides: [PresentationSlide] = []
        let limit = min(order.count, max(1, maxSlides))
        for (offset, rID) in order.prefix(limit).enumerated() {
            let target = rels[rID] ?? "slides/slide\(offset + 1).xml"
            let entry = "ppt/" + normalize(target)
            guard let slideData = unzipEntry(url, entry),
                  let slideXML = String(data: slideData, encoding: .utf8) else { continue }
            var slide = PresentationReaderCore.slide(fromXML: slideXML, index: offset + 1)
            slide.hidden = PPTXSlideStructureCore.isHidden(
                legacyFlag: legacyHidden.indices.contains(offset) && legacyHidden[offset],
                slideXML: slideXML)
            var slideRelsXML: String?
            if let relsEntry = relsEntry(forSlideEntry: entry),
               let relsData = unzipEntry(url, relsEntry),
               let relsXML = String(data: relsData, encoding: .utf8) {
                slideRelsXML = relsXML
                slide.images = PPTXImageCore.images(slideXML: slideXML, relsXML: relsXML)
            }
            if PPTXCommentCore.hasModernComments(slideXML: slideXML, relsXML: slideRelsXML) {
                slide.commentsUnsupported = true
            } else if let relsXML = slideRelsXML,
                      let target = PPTXCommentCore.commentsTarget(inRelsXML: relsXML) {
                if PPTXCommentCore.isModernCommentPart(target) {
                    slide.commentsUnsupported = true
                } else {
                    let commentEntry = "ppt/" + normalize(target)
                    if let commentData = unzipEntry(url, commentEntry),
                       let commentXML = String(data: commentData, encoding: .utf8) {
                        if PPTXCommentCore.hasModernCommentXML(commentXML) {
                            slide.commentsUnsupported = true
                        } else {
                            slide.comments = PPTXCommentCore.parseComments(
                                commentXML, slideIndex: offset + 1, authors: authors).comments
                        }
                    }
                }
            }
            if includeNotes, let notesEntry = notesEntry(forSlideEntry: entry, archive: url),
               let notesData = unzipEntry(url, notesEntry),
               let notesXML = String(data: notesData, encoding: .utf8) {
                slide.notes = PresentationReaderCore.notes(fromXML: notesXML)
            }
            slides.append(slide)
        }
        guard !slides.isEmpty else { return .failure(PresentationReadError(message: "Slides could not be parsed.")) }

        let core = String(data: unzipEntry(url, "docProps/core.xml") ?? Data(),
                          encoding: .utf8) ?? ""
        let title = firstMatch(core, pattern: "<dc:title>([^<]*)</dc:title>")
            .flatMap { $0.isEmpty ? nil : $0 }
            ?? url.deletingPathExtension().lastPathComponent
        return .success(PresentationDocument(title: title, slides: slides))
    }

    // MARK: - 内部

    /// sldId 顺序（r:id 列表）。
    /// 放映顺序的 rId 列表（v0.9.19 F10：取捕获组——旧实现把整段
    /// `<p:sldId id="…" r:id="…"` 当 rId，映射永远失败、静默退回部件文件名顺序）。
    static func slideOrder(_ presentationXML: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: "<p:sldId[^>]*r:id=\"([^\"]+)\"") else { return [] }
        let range = NSRange(presentationXML.startIndex..., in: presentationXML)
        return regex.matches(in: presentationXML, range: range).compactMap { match in
            guard match.numberOfRanges >= 2,
                  let idRange = Range(match.range(at: 1), in: presentationXML) else { return nil }
            return String(presentationXML[idRange])
        }
    }

    /// rels 的 Id → Target。
    static func relationshipTargets(_ relsXML: String) -> [String: String] {
        var out: [String: String] = [:]
        for tag in matches(relsXML, pattern: "<Relationship[^>]*>") {
            guard let id = firstMatch(tag, pattern: "Id=\"([^\"]+)\""),
                  let target = firstMatch(tag, pattern: "Target=\"([^\"]+)\"") else { continue }
            out[id] = target
        }
        return out
    }

    private static func relsEntry(forSlideEntry slideEntry: String) -> String? {
        guard let slash = slideEntry.lastIndex(of: "/") else { return nil }
        let dir = String(slideEntry[..<slash])
        let file = String(slideEntry[slideEntry.index(after: slash)...])
        return "\(dir)/_rels/\(file).rels"
    }

    private static func notesEntry(forSlideEntry slideEntry: String,
                                   archive: URL) -> String? {
        // ppt/slides/slide3.xml → ppt/slides/_rels/slide3.xml.rels
        guard let slash = slideEntry.lastIndex(of: "/") else { return nil }
        let dir = String(slideEntry[..<slash])
        let file = String(slideEntry[slideEntry.index(after: slash)...])
        let relsEntry = "\(dir)/_rels/\(file).rels"
        guard let data = unzipEntry(archive, relsEntry),
              let xml = String(data: data, encoding: .utf8) else { return nil }
        guard let target = firstMatch(xml, pattern: "Target=\"([^\"]*notesSlide[^\"]*)\"") else {
            return nil
        }
        return "ppt/" + normalize(target)
    }

    /// v0.9.15 ⑦-2：读包内媒体（图片页预览/再导出保留）。
    static func mediaData(url: URL, path: String) -> Data? {
        unzipEntry(url, path)
    }

    private static func normalize(_ target: String) -> String {
        var path = target
        while path.hasPrefix("../") { path.removeFirst(3) }
        while path.hasPrefix("/") { path.removeFirst() }
        return path
    }

    private static func unzipEntry(_ archive: URL, _ entry: String) -> Data? {
        // 60s 超时（v0.9.19 F3；坏包会卡住 unzip）。
        guard let result = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-p", archive.path, entry],
            timeout: 60, captureStdout: true),
              result.status == 0, !result.stdout.isEmpty else { return nil }
        return result.stdout
    }

    private static func matches(_ text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard let full = Range(match.range, in: text) else { return nil }
            return String(text[full])
        }
    }

    private static func firstMatch(_ text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}
