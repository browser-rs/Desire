import Foundation

/// 向既有 .pptx 插入纯文字页（v0.9.47 O-20）：其余部件逐字节保留、输出新文件；
/// 新页显式 hidden=false（不继承插入点隐藏状态）。仿 PresentationImageInsert。
nonisolated enum PresentationTextSlideInsert {
    struct Result {
        let slides: Int
        let slidePath: String
        let position: Int
    }

    enum InsertError: LocalizedError, Equatable {
        case unreadableSource
        case invalidContent(String)
        case outputExists
        case samePath
        case malformedPackage(String)
        case slideIndexOutOfRange(Int)
        case ioFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadableSource: "Could not read this .pptx"
            case .invalidContent(let code): "Invalid text slide: \(code)"
            case .outputExists: "Output already exists"
            case .samePath: "Output must differ from the source"
            case .malformedPackage(let reason): "This .pptx is missing \(reason)"
            case .slideIndexOutOfRange(let index): "Slide \(index) is out of range"
            case .ioFailed(let reason): "Could not insert the text slide: \(reason)"
            }
        }
    }

    /// afterSlideIndex 为 0-based 放映顺序；nil = 追加到末尾。
    static func insert(from source: URL, title: String, body: String,
                       afterSlideIndex: Int?, to output: URL) throws -> Result {
        guard source.standardizedFileURL != output.standardizedFileURL else {
            throw InsertError.samePath
        }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw InsertError.outputExists
        }
        let content: PPTXTextSlideCore.Content
        switch PPTXTextSlideCore.validate(title: title, body: body) {
        case .success(let value): content = value
        case .failure(let failure): throw InsertError.invalidContent(failure.rawValue)
        }
        guard case .success(let before) = PresentationReader.read(url: source) else {
            throw InsertError.unreadableSource
        }
        guard !before.slides.isEmpty else {
            throw InsertError.malformedPackage("a slide")
        }
        let slidesBefore = before.slides.count
        let afterIndex: Int
        if let requested = afterSlideIndex {
            guard requested >= 0, requested < slidesBefore else {
                throw InsertError.slideIndexOutOfRange(requested + 1)
            }
            afterIndex = requested
        } else {
            afterIndex = slidesBefore - 1
        }

        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("pptx-text-slide-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        try run("/usr/bin/unzip", ["-q", "-o", source.path, "-d", work.path], workingDirectory: nil)

        let existing = try relativeFiles(in: work)
        let slidePath = PPTXImageCore.nextSlidePath(existing: existing)
        let number = slidePath
            .replacingOccurrences(of: "ppt/slides/slide", with: "")
            .replacingOccurrences(of: ".xml", with: "")
        guard let layout = existing
            .filter({ $0.hasPrefix("ppt/slideLayouts/slideLayout") && $0.hasSuffix(".xml") })
            .sorted().first else {
            throw InsertError.malformedPackage("a slide layout")
        }
        let presentationURL = work.appendingPathComponent("ppt/presentation.xml")
        let relsURL = work.appendingPathComponent("ppt/_rels/presentation.xml.rels")
        let typesURL = work.appendingPathComponent("[Content_Types].xml")
        guard var presentation = readText(presentationURL),
              let presentationRels = readText(relsURL),
              var contentTypes = readText(typesURL) else {
            throw InsertError.malformedPackage("presentation parts")
        }
        let size = PPTXImageCore.slideSize(presentationXML: presentation)
        let relationshipID = PPTXImageCore.nextRelationshipID(presentationRelsXML: presentationRels)
        let slideID = PPTXImageCore.nextSlideID(presentationXML: presentation)
        let newSlideXML = PPTXTextSlideCore.slideXML(content, canvasWidth: size.width, canvasHeight: size.height)
        let newRelsXML = PPTXTextSlideCore.slideRelsXML(layoutPath: layout)
        switch PPTXSlideStructureCore.inserting(presentation, after: afterIndex,
                                                slideID: slideID, relationshipID: relationshipID,
                                                hidden: false) {
        case .success(let xml): presentation = xml
        case .failure(let error):
            throw error == .malformed ? InsertError.malformedPackage("the slide list")
                : InsertError.slideIndexOutOfRange(afterIndex + 1)
        }
        let updatedRels = PPTXImageCore.appendingSlideRelationship(
            presentationRels, relationshipID: relationshipID, slidePath: slidePath)
        contentTypes = PPTXTextSlideCore.addingSlideContentType(xml: contentTypes, slidePath: slidePath)

        try write(newSlideXML, to: work.appendingPathComponent(slidePath))
        let slideRelsPath = "ppt/slides/_rels/slide\(number).xml.rels"
        try write(newRelsXML, to: work.appendingPathComponent(slideRelsPath))
        try write(presentation, to: presentationURL)
        try write(updatedRels, to: relsURL)
        try write(contentTypes, to: typesURL)

        try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        let entries = ((try? fm.contentsOfDirectory(atPath: work.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }.sorted()
        guard !entries.isEmpty else { throw InsertError.ioFailed("empty package") }
        try run("/usr/bin/zip", ["-q", "-r", output.path] + entries, workingDirectory: work)
        try run("/usr/bin/unzip", ["-t", "-q", output.path], workingDirectory: nil)
        guard case .success(let reread) = PresentationReader.read(url: output) else {
            try? fm.removeItem(at: output)
            throw InsertError.ioFailed("the new package did not read back")
        }
        guard reread.slides.count == slidesBefore + 1 else {
            try? fm.removeItem(at: output)
            throw InsertError.ioFailed("slide count mismatch after insert")
        }
        return Result(slides: reread.slides.count, slidePath: slidePath, position: afterIndex + 2)
    }

    private static func relativeFiles(in root: URL) throws -> Set<String> {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey]) else {
            throw InsertError.ioFailed("could not list the package")
        }
        let rootComponents = root.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        var files = Set<String>()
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

    private static func write(_ text: String, to url: URL) throws {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw InsertError.ioFailed(error.localizedDescription)
        }
    }

    private static func run(_ executable: String, _ arguments: [String],
                            workingDirectory: URL?) throws {
        do {
            let output = try ProcessTimeout.run(
                executable: URL(fileURLWithPath: executable), arguments: arguments,
                timeout: 30, workingDirectory: workingDirectory)
            guard output.status == 0 else {
                throw InsertError.ioFailed(
                    output.stderr.isEmpty ? "\(executable) exited \(output.status)"
                        : String(output.stderr.prefix(240)))
            }
        } catch let error as InsertError {
            throw error
        } catch {
            throw InsertError.ioFailed(error.localizedDescription)
        }
    }
}