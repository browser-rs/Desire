import CoreGraphics
import Foundation
import ImageIO

/// 向既有 .pptx 追加一页全屏图片，其余部件逐字节保留（v0.9.15 ⑦-2）。
///
/// 做法：解包 → 只新增 `ppt/media/imageN`、`ppt/slides/slideN.xml` 与 rels →
/// 在 presentation.xml/.rels 与 `[Content_Types].xml` 追加最小条目 → 重打包。
/// 不重写未编辑 slide；输出必须是新文件（不原地覆盖）。
nonisolated enum PresentationImageInsert {
    struct Result {
        let slides: Int
        let images: Int
        let slidePath: String
        let mediaPath: String
    }

    enum InsertError: LocalizedError, Equatable {
        case unreadableSource
        case unsupportedImage
        case outputExists
        case samePath
        case malformedPackage(String)
        case ioFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadableSource: "Could not read this .pptx"
            case .unsupportedImage: "Choose a PNG or JPEG image"
            case .outputExists: "Output already exists"
            case .samePath: "Output must differ from the source"
            case .malformedPackage(let reason): "This .pptx is missing \(reason)"
            case .ioFailed(let reason): "Could not insert the image slide: \(reason)"
            }
        }
    }

    static func insert(from source: URL, image: URL,
                       to output: URL) throws -> Result {
        guard source.standardizedFileURL != output.standardizedFileURL else {
            throw InsertError.samePath
        }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw InsertError.outputExists
        }
        guard case .success = PresentationReader.read(url: source) else {
            throw InsertError.unreadableSource
        }
        guard let imageInfo = imageInfo(at: image) else {
            throw InsertError.unsupportedImage
        }

        let fm = FileManager.default
        let work = fm.temporaryDirectory
            .appendingPathComponent("pptx-insert-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        try run("/usr/bin/unzip", ["-q", "-o", source.path, "-d", work.path],
                workingDirectory: nil)

        let existing = try relativeFiles(in: work)
        let slidePath = PPTXImageCore.nextSlidePath(existing: existing)
        let slideNumber = slidePath
            .replacingOccurrences(of: "ppt/slides/slide", with: "")
            .replacingOccurrences(of: ".xml", with: "")
        let mediaPath = PPTXImageCore.nextMediaPath(
            existing: existing, fileExtension: imageInfo.extension)
        let ext = mediaPath.split(separator: ".").last.map(String.init) ?? "png"

        guard let layout = existing
            .filter({ $0.hasPrefix("ppt/slideLayouts/slideLayout")
                && $0.hasSuffix(".xml") })
            .sorted()
            .first else {
            throw InsertError.malformedPackage("a slide layout")
        }

        let presentationURL = work.appendingPathComponent("ppt/presentation.xml")
        let presentationRelsURL = work.appendingPathComponent(
            "ppt/_rels/presentation.xml.rels")
        let contentTypesURL = work.appendingPathComponent("[Content_Types].xml")
        guard let presentation = readText(presentationURL),
              let presentationRels = readText(presentationRelsURL),
              let contentTypes = readText(contentTypesURL) else {
            throw InsertError.malformedPackage("presentation parts")
        }

        let size = PPTXImageCore.slideSize(presentationXML: presentation)
        let relationshipID = PPTXImageCore.nextRelationshipID(
            presentationRelsXML: presentationRels)
        let slideID = PPTXImageCore.nextSlideID(presentationXML: presentation)

        let newSlideXML = PPTXImageCore.imageSlideXML(
            relationshipID: "rId2",
            imageName: image.deletingPathExtension().lastPathComponent,
            imageWidth: imageInfo.width,
            imageHeight: imageInfo.height,
            canvasWidth: size.width,
            canvasHeight: size.height)
        let newRelsXML = PPTXImageCore.imageSlideRelsXML(
            layoutPath: layout, mediaPath: mediaPath)
        let updatedPresentation = PPTXImageCore.appendingSlideID(
            presentation, slideID: slideID, relationshipID: relationshipID)
        let updatedRels = PPTXImageCore.appendingSlideRelationship(
            presentationRels, relationshipID: relationshipID, slidePath: slidePath)
        let updatedTypes = PPTXImageCore.addingSlideContentType(
            contentTypes, slidePath: slidePath, mediaExtension: ext)

        try write(newSlideXML, to: work.appendingPathComponent(slidePath))
        let relsPath = "ppt/slides/_rels/slide\(slideNumber).xml.rels"
        try write(newRelsXML, to: work.appendingPathComponent(relsPath))
        // 没有既有图片的 deck 解包后不存在 ppt/media/——先建目录再复制
        //（否则 copyItem 直接失败：v0.9.18 E2E 用纯文字 deck 抓到）。
        let mediaURL = work.appendingPathComponent(mediaPath)
        try fm.createDirectory(at: mediaURL.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        try fm.copyItem(at: image, to: mediaURL)
        try write(updatedPresentation, to: presentationURL)
        try write(updatedRels, to: presentationRelsURL)
        try write(updatedTypes, to: contentTypesURL)

        try fm.createDirectory(at: output.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        let entries = ((try? fm.contentsOfDirectory(atPath: work.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            .sorted()
        guard !entries.isEmpty else {
            throw InsertError.ioFailed("empty package")
        }
        try run("/usr/bin/zip", ["-q", "-r", output.path] + entries,
                workingDirectory: work)
        try run("/usr/bin/unzip", ["-t", "-q", output.path],
                workingDirectory: nil)
        guard case .success(let reread) = PresentationReader.read(url: output) else {
            try? fm.removeItem(at: output)
            throw InsertError.ioFailed("the new package did not read back")
        }
        return Result(slides: reread.slides.count,
                      images: reread.slides.reduce(0) { $0 + $1.images.count },
                      slidePath: slidePath, mediaPath: mediaPath)
    }

    // MARK: - 文件辅助

    private struct ImageInfo {
        let width: Int
        let height: Int
        let `extension`: String
    }

    private static func imageInfo(at url: URL) -> ImageInfo? {
        let ext = url.pathExtension.lowercased()
        guard ext == "png" || ext == "jpg" || ext == "jpeg" else { return nil }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        return ImageInfo(width: width, height: height,
                         extension: ext == "jpg" ? "jpeg" : ext)
    }

    private static func relativeFiles(in root: URL) throws -> Set<String> {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey]) else {
            throw InsertError.ioFailed("could not list the package")
        }
        var files = Set<String>()
        // /var 是 /private/var 的符号链接：临时目录给的是前者，枚举器可能回
        // 后者——按路径字符串前缀裁剪会一个文件都匹配不到（v0.9.15 E2E 抓到）。
        let rootComponents = root.resolvingSymlinksInPath()
            .standardizedFileURL.pathComponents
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let components = url.resolvingSymlinksInPath()
                .standardizedFileURL.pathComponents
            guard components.starts(with: rootComponents) else { continue }
            files.insert(components.dropFirst(rootComponents.count)
                .joined(separator: "/"))
        }
        return files
    }

    private static func readText(_ url: URL) -> String? {
        (try? String(contentsOf: url, encoding: .utf8))
            ?? (try? String(contentsOf: url, encoding: .utf16))
    }

    private static func write(_ text: String, to url: URL) throws {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw InsertError.ioFailed(error.localizedDescription)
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
