import Foundation

/// PPTX 幻灯片结构操作（v0.9.20 ⑦-1，IO 层）：解包 → 只动
/// `ppt/presentation.xml`（+ 删除/复制时同步 rels 与 [Content_Types].xml、
/// 复制 slide 部件；隐藏标记改在幻灯片部件的根元素上）→ 重打包 → `unzip -t` → 读回校验。
/// **输出必须是新文件**。编号一律放映顺序；复制页**不继承备注**（见规划稿开放问题 6）。
nonisolated enum PresentationSlideStructure {
    enum Op: Equatable {
        case reorder(from: Int, to: Int)   // 0 起，放映顺序
        case duplicate(Int)
        case delete(Int)
        case hide(Int)
        case show(Int)
    }

    enum StructureError: LocalizedError, Equatable {
        case unreadableSource
        case outputExists
        case samePath
        case malformedPackage(String)
        case slideIndexOutOfRange(Int)
        case ioFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadableSource: "Could not read this .pptx"
            case .outputExists: "Output already exists"
            case .samePath: "Output must differ from the source"
            case .malformedPackage(let reason): "This .pptx is missing \(reason)"
            case .slideIndexOutOfRange(let index): "Slide \(index + 1) is out of range"
            case .ioFailed(let reason): "Could not restructure the deck: \(reason)"
            }
        }
    }

    struct Result {
        let slides: Int
        let entries: [(path: String, hidden: Bool)]
    }

    /// `op` 里的索引是 0 起的放映顺序；调用方（桥/工具）做 1 起换算。
    static func perform(_ op: Op, source: URL, output: URL) throws -> Result {
        guard source.standardizedFileURL != output.standardizedFileURL else {
            throw StructureError.samePath
        }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw StructureError.outputExists
        }
        guard case .success(let before) = PresentationReader.read(url: source) else {
            throw StructureError.unreadableSource
        }

        let fm = FileManager.default
        let work = fm.temporaryDirectory
            .appendingPathComponent("pptx-structure-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        try run("/usr/bin/unzip", ["-q", "-o", source.path, "-d", work.path],
                workingDirectory: nil)

        let presentationURL = work.appendingPathComponent("ppt/presentation.xml")
        let relsURL = work.appendingPathComponent("ppt/_rels/presentation.xml.rels")
        let typesURL = work.appendingPathComponent("[Content_Types].xml")
        guard var presentation = readText(presentationURL),
              var rels = readText(relsURL),
              var types = readText(typesURL) else {
            throw StructureError.malformedPackage("presentation parts")
        }

        let slidesBefore = before.slides.count
        func slidePath(_ rId: String) throws -> String {
            guard let path = PPTXSlideStructureCore.slidePath(for: rId, in: rels) else {
                throw StructureError.malformedPackage("the slide relationship \(rId)")
            }
            return path
        }
        func removeOverride(for path: String) {
            types = types.replacingOccurrences(
                of: "<Override PartName=\"/\(path)\"[^>]*/>",
                with: "",
                options: .regularExpression)
        }
        // 隐藏标记的规范位置是幻灯片部件的根元素（<p:sld show="0">）。v0.9.20 把它写在了
        // <p:sldId show="0"/> 上——规范里这个元素只有 id 与 r:id，别的应用不认；动文件时把
        // 旧标记迁到部件上（按 r:id 记，重排/复制后仍跟得住那一页）。
        var legacyHidden: [String: Bool] = [:]
        for entry in PPTXSlideStructureCore.entries(presentation) ?? [] where entry.hidden {
            legacyHidden[entry.relationshipID] = true
        }
        // hide / show：目标页（放映顺序，0 起）与它该有的状态。
        var visibilityChange: (index: Int, hidden: Bool)?

        switch op {
        case .reorder(let from, let to):
            guard from < slidesBefore, to < slidesBefore else {
                throw StructureError.slideIndexOutOfRange(max(from, to))
            }
            switch PPTXSlideStructureCore.reorder(presentation, from: from, to: to) {
            case .success(let xml): presentation = xml
            case .failure(let error): throw map(error)
            }
        case .delete(let index):
            guard index < slidesBefore else {
                throw StructureError.slideIndexOutOfRange(index)
            }
            switch PPTXSlideStructureCore.removing(presentation, index: index) {
            case .success(let (xml, rId)):
                presentation = xml
                let path = try slidePath(rId)
                rels = rels.replacingOccurrences(
                    of: "<Relationship[^>]*Id=\"\(rId)\"[^>]*/>",
                    with: "", options: .regularExpression)
                removeOverride(for: path)
                // 删部件本体与其 rels（媒体可能被别页共享，不清理孤儿）。
                try? fm.removeItem(at: work.appendingPathComponent(path))
                let number = path.replacingOccurrences(of: "ppt/slides/slide", with: "")
                    .replacingOccurrences(of: ".xml", with: "")
                try? fm.removeItem(at: work.appendingPathComponent(
                    "ppt/slides/_rels/slide\(number).xml.rels"))
            case .failure(let error): throw map(error)
            }
        case .duplicate(let index):
            guard index < slidesBefore else {
                throw StructureError.slideIndexOutOfRange(index)
            }
            guard let sourceEntries = PPTXSlideStructureCore.entries(presentation) else {
                throw StructureError.malformedPackage("slide list")
            }
            let sourceRId = sourceEntries[index].relationshipID
            let sourcePath = try slidePath(sourceRId)
            let existing = Set(try relativeFiles(in: work))
            let newPath = PPTXImageCore.nextSlidePath(existing: existing)
            let newNumber = newPath.replacingOccurrences(of: "ppt/slides/slide", with: "")
                .replacingOccurrences(of: ".xml", with: "")
            let newRId = PPTXImageCore.nextRelationshipID(presentationRelsXML: rels)
            let newSlideID = PPTXImageCore.nextSlideID(presentationXML: presentation)
            legacyHidden[newRId] = legacyHidden[sourceRId] ?? false

            // 复制 slide 部件与其 rels（布局/母版/媒体关系原样引用，媒体共享）。
            let sourceURL = work.appendingPathComponent(sourcePath)
            let targetURL = work.appendingPathComponent(newPath)
            try? fm.createDirectory(at: targetURL.deletingLastPathComponent(),
                                    withIntermediateDirectories: true)
            try fm.copyItem(at: sourceURL, to: targetURL)
            let sourceRels = work.appendingPathComponent(
                "ppt/slides/_rels/slide\(slideNumber(of: sourcePath)).xml.rels")
            if fm.fileExists(atPath: sourceRels.path) {
                try fm.copyItem(at: sourceRels, to: work.appendingPathComponent(
                    "ppt/slides/_rels/slide\(newNumber).xml.rels"))
            }
            rels = rels.replacingOccurrences(
                of: "</Relationships>",
                with: "<Relationship Id=\"\(newRId)\" "
                    + "Type=\"http://schemas.openxmlformats.org/officeDocument/2006/"
                    + "relationships/slide\" Target=\"slides/slide\(newNumber).xml\"/>"
                    + "</Relationships>")
            // 复制页只需 slide 的 override（媒体是 Default 条目、与源页共享）。
            if !types.contains("PartName=\"/\(newPath)\"") {
                types = types.replacingOccurrences(
                    of: "</Types>",
                    with: "<Override PartName=\"/\(newPath)\" "
                        + "ContentType=\"application/vnd.openxmlformats-officedocument."
                        + "presentationml.slide+xml\"/></Types>")
            }
            switch PPTXSlideStructureCore.inserting(presentation, after: index,
                                                    slideID: newSlideID,
                                                    relationshipID: newRId) {
            case .success(let xml): presentation = xml
            case .failure(let error): throw map(error)
            }
        case .hide(let index):
            guard index < slidesBefore else {
                throw StructureError.slideIndexOutOfRange(index)
            }
            visibilityChange = (index, true)
        case .show(let index):
            guard index < slidesBefore else {
                throw StructureError.slideIndexOutOfRange(index)
            }
            visibilityChange = (index, false)
        }

        // hide / show 不改放映顺序：只有文件里还留着旧标记时才重建 presentation.xml（把它去掉）。
        if visibilityChange != nil, !legacyHidden.isEmpty {
            let cleared = (PPTXSlideStructureCore.entries(presentation) ?? []).map { entry in
                PPTXSlideStructureCore.Entry(slideID: entry.slideID,
                                             relationshipID: entry.relationshipID, hidden: false)
            }
            guard let rebuilt = PPTXSlideStructureCore.rebuilding(presentation, entries: cleared) else {
                throw StructureError.malformedPackage("the slide list")
            }
            presentation = rebuilt
        }

        // 让每一页部件上的标记与它该有的状态一致：目标页按 hide / show 改；带着旧标记的页把
        // 标记落到部件上。状态本来就对得上的部件一个字节都不动。
        var finalEntries: [(path: String, hidden: Bool)] = []
        for (offset, entry) in (PPTXSlideStructureCore.entries(presentation) ?? []).enumerated() {
            let path = PPTXSlideStructureCore.slidePath(for: entry.relationshipID, in: rels)
            let migrating = legacyHidden[entry.relationshipID] ?? false
            let change = visibilityChange.flatMap { $0.index == offset ? $0.hidden : nil }
            // 部件只按 UTF-8 读：写回去的是 UTF-8，别的编码会与 XML 声明不符。
            let part = path.flatMap { readUTF8(work.appendingPathComponent($0)) }
            guard let path, let part else {
                // 部件读不到：这一页的标记动不了。真要写它的操作（hide / show 点名、带旧标记）
                // 报错，不报一个没落地的结果。
                if change != nil || migrating {
                    throw StructureError.malformedPackage("the slide part for slide \(offset + 1)")
                }
                finalEntries.append((path: "?", hidden: false))
                continue
            }
            let flagged = PPTXSlideStructureCore.isHidden(slideXML: part)
            let wanted = change ?? (migrating || flagged)
            if wanted != flagged {
                // 写之前先确认改完的部件真的是目标状态——报出去的 entries 以文件为准，不以意图为准。
                guard let updated = PPTXSlideStructureCore.settingHidden(
                          inSlideXML: part, hidden: wanted),
                      PPTXSlideStructureCore.isHidden(slideXML: updated) == wanted else {
                    throw StructureError.malformedPackage("the slide part \(path)")
                }
                try write(updated, to: work.appendingPathComponent(path))
            }
            finalEntries.append((path: path, hidden: wanted))
        }

        try write(presentation, to: presentationURL)
        try write(rels, to: relsURL)
        try write(types, to: typesURL)

        try fm.createDirectory(at: output.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        let entries = ((try? fm.contentsOfDirectory(atPath: work.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            .sorted()
        guard !entries.isEmpty else { throw StructureError.ioFailed("empty package") }
        try run("/usr/bin/zip", ["-q", "-r", output.path] + entries,
                workingDirectory: work)
        try run("/usr/bin/unzip", ["-t", "-q", output.path], workingDirectory: nil)
        guard case .success(let reread) = PresentationReader.read(url: output) else {
            try? fm.removeItem(at: output)
            throw StructureError.ioFailed("the new package did not read back")
        }
        return Result(slides: reread.slides.count, entries: finalEntries)
    }

    private static func slideNumber(of path: String) -> String {
        path.replacingOccurrences(of: "ppt/slides/slide", with: "")
            .replacingOccurrences(of: ".xml", with: "")
    }

    private static func map(_ error: PPTXSlideStructureCore.StructureError) -> StructureError {
        switch error {
        case .malformed: return .malformedPackage("the slide list")
        case .indexOutOfRange(let index): return .slideIndexOutOfRange(index)
        case .needsTwoSlides: return .ioFailed("a deck needs at least one slide")
        }
    }

    private static func relativeFiles(in root: URL) throws -> Set<String> {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey]) else {
            throw StructureError.ioFailed("could not list the package")
        }
        var files = Set<String>()
        let rootComponents = root.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let components = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
            guard components.starts(with: rootComponents) else { continue }
            files.insert(components.dropFirst(rootComponents.count).joined(separator: "/"))
        }
        return files
    }

    private static func readText(_ url: URL) -> String? {
        (try? String(contentsOf: url, encoding: .utf8))
            ?? (try? String(contentsOf: url, encoding: .utf16))
    }

    private static func readUTF8(_ url: URL) -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }

    private static func write(_ text: String, to url: URL) throws {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw StructureError.ioFailed(error.localizedDescription)
        }
    }

    private static func run(_ executable: String, _ arguments: [String],
                            workingDirectory: URL?) throws {
        do {
            let output = try ProcessTimeout.run(
                executable: URL(fileURLWithPath: executable),
                arguments: arguments, timeout: 30,
                workingDirectory: workingDirectory)
            guard output.status == 0 else {
                throw StructureError.ioFailed(
                    output.stderr.isEmpty ? "\(executable) exited \(output.status)"
                        : String(output.stderr.prefix(240)))
            }
        } catch let error as StructureError {
            throw error
        } catch {
            throw StructureError.ioFailed(error.localizedDescription)
        }
    }
}
