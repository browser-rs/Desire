import Foundation

/// DOCX 图片 IO（v0.9.19 ⑦-2）：解包 → 读 `word/document.xml` + rels →
/// 替换 `word/media/*`（必要时补 rels / Content-Type）→ 重打包 → `unzip -t`
/// → 重新解析。输出必须是**新文件**，源文件不动。
nonisolated enum DocxImageReplacer {
    struct Result: Equatable, Sendable {
        var mediaPath: String
        var overwroteMedia: Bool
        var images: [DocxImageCore.Image]
    }

    enum ReplaceError: LocalizedError, Equatable {
        case unreadableSource
        case unsupportedImage
        case outputExists
        case samePath
        case noSuchImage
        case malformedPackage(String)
        case ioFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadableSource: "Could not read this .docx"
            case .unsupportedImage: "Choose a PNG, JPEG or GIF image"
            case .outputExists: "Output already exists"
            case .samePath: "Output must differ from the source"
            case .noSuchImage: "No matching image at that index"
            case .malformedPackage(let reason): "This .docx is missing \(reason)"
            case .ioFailed(let reason): "Could not replace the image: \(reason)"
            }
        }
    }

    /// 列出文档图片（不解包到磁盘）。空数组 = 没有图片或不是 docx。
    static func list(from source: URL) -> [DocxImageCore.Image] {
        guard source.pathExtension.lowercased() == "docx",
              let documentXML = entry(source, "word/document.xml"),
              let relsXML = entry(source, "word/_rels/document.xml.rels") else { return [] }
        return DocxImageCore.images(documentXML: documentXML, relsXML: relsXML)
    }

    static func replace(from source: URL, image: URL, index: Int,
                        to output: URL) throws -> Result {
        guard source.standardizedFileURL != output.standardizedFileURL else {
            throw ReplaceError.samePath
        }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw ReplaceError.outputExists
        }
        guard source.pathExtension.lowercased() == "docx" else {
            throw ReplaceError.unreadableSource
        }
        guard let ext = DocxImageCore.normalizedImageExtension(image.pathExtension),
              (try? Data(contentsOf: image)) != nil else {
            throw ReplaceError.unsupportedImage
        }

        let fm = FileManager.default
        let work = fm.temporaryDirectory
            .appendingPathComponent("docx-replace-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        try run("/usr/bin/unzip", ["-q", "-o", source.path, "-d", work.path])

        let documentURL = work.appendingPathComponent("word/document.xml")
        let relsURL = work.appendingPathComponent("word/_rels/document.xml.rels")
        let typesURL = work.appendingPathComponent("[Content_Types].xml")
        guard let documentXML = readText(documentURL),
              let relsXML = readText(relsURL),
              let typesXML = readText(typesURL) else {
            throw ReplaceError.malformedPackage("word/document.xml or its rels")
        }
        let existing = Set(relativeFiles(in: work))
        guard let plan = DocxImageCore.replacementPlan(
            documentXML: documentXML, relsXML: relsXML, contentTypesXML: typesXML,
            imageIndex: index, newExtension: ext, existingPaths: existing) else {
            throw ReplaceError.noSuchImage
        }

        let mediaURL = work.appendingPathComponent(plan.newMediaPath)
        try fm.createDirectory(at: mediaURL.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        do {
            let bytes = try Data(contentsOf: image)
            try bytes.write(to: mediaURL, options: .atomic)
        } catch {
            throw ReplaceError.ioFailed("could not copy the image: \(error.localizedDescription)")
        }
        if !plan.overwrite {
            let updatedRels = plan.updatedRelsXML
            guard let updatedTypes = plan.updatedContentTypesXML else {
                throw ReplaceError.malformedPackage("image relationships")
            }
            try write(updatedRels, to: relsURL)
            try write(updatedTypes, to: typesURL)
        }

        try fm.createDirectory(at: output.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        let entries = ((try? fm.contentsOfDirectory(atPath: work.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            .sorted()
        guard !entries.isEmpty else { throw ReplaceError.ioFailed("empty package") }
        try run("/usr/bin/zip", ["-q", "-r", output.path] + entries,
                workingDirectory: work)
        try run("/usr/bin/unzip", ["-t", "-q", output.path])
        let images = list(from: output)
        guard images.count == DocxImageCore.images(documentXML: documentXML,
                                                   relsXML: relsXML).count else {
            try? fm.removeItem(at: output)
            throw ReplaceError.ioFailed("the new package did not read back")
        }
        return Result(mediaPath: plan.newMediaPath, overwroteMedia: plan.overwrite,
                      images: images)
    }

    // MARK: - 小工具

    private static func entry(_ source: URL, _ path: String) -> String? {
        guard let output = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-p", source.path, path],
            timeout: 30, captureStdout: true),
            output.status == 0,
            let text = String(data: output.stdout, encoding: .utf8), !text.isEmpty else {
            return nil
        }
        return text
    }

    private static func readText(_ url: URL) -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }

    private static func write(_ text: String, to url: URL) throws {
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw ReplaceError.ioFailed("could not write \(url.lastPathComponent)")
        }
    }

    private static func run(_ executable: String, _ arguments: [String],
                            workingDirectory: URL? = nil) throws {
        do {
            let result = try ProcessTimeout.run(
                executable: URL(fileURLWithPath: executable),
                arguments: arguments, timeout: 60,
                workingDirectory: workingDirectory)
            guard result.status == 0 else {
                throw ReplaceError.ioFailed("\(executable) failed")
            }
        } catch let error as ReplaceError {
            throw error
        } catch {
            throw ReplaceError.ioFailed("\(executable) failed")
        }
    }

    private static func relativeFiles(in root: URL) -> [String] {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
        var out: [String] = []
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true
            else { continue }
            out.append(url.path.replacingOccurrences(of: root.path + "/", with: ""))
        }
        return out
    }
}
