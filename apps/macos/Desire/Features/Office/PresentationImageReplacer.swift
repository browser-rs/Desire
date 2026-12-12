import CoreGraphics
import Foundation
import ImageIO

/// PPTX 既有图片替换 / 主题色读取的 IO（v0.9.18 ⑦-1）。
///
/// 解包 → 只改 `ppt/media/*`、必要时 `slideN.xml.rels` 与 `[Content_Types].xml`
/// → 重打包 → `unzip -t` → 重新解析。slide XML 不动（`<p:pic>` 的
/// xfrm/crop/圆角保持原样），输出必须是新文件。
nonisolated enum PresentationImageReplacer {
    struct Result: Equatable, Sendable {
        var slideIndex: Int
        var pictureIndex: Int
        var mediaPath: String
        var overwroteMedia: Bool
        var slidePath: String
    }

    enum ReplaceError: LocalizedError, Equatable {
        case unreadableSource
        case unsupportedImage
        case outputExists
        case samePath
        case noSuchPicture
        case malformedPackage(String)
        case ioFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadableSource: "Could not read this .pptx"
            case .unsupportedImage: "Choose a PNG or JPEG image"
            case .outputExists: "Output already exists"
            case .samePath: "Output must differ from the source"
            case .noSuchPicture: "No matching picture on that slide"
            case .malformedPackage(let reason): "This .pptx is missing \(reason)"
            case .ioFailed(let reason): "Could not replace the image: \(reason)"
            }
        }
    }

    static func replace(from source: URL, image: URL, slideIndex: Int,
                        pictureIndex: Int, pictureName: String? = nil,
                        to output: URL) throws -> Result {
        guard source.standardizedFileURL != output.standardizedFileURL else {
            throw ReplaceError.samePath
        }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw ReplaceError.outputExists
        }
        guard source.pathExtension.lowercased() == "pptx" else {
            throw ReplaceError.unreadableSource
        }
        let ext = normalizedExtension(image.pathExtension)
        guard ext == "png" || ext == "jpeg", imageIsReadable(image) else {
            throw ReplaceError.unsupportedImage
        }

        let fm = FileManager.default
        let work = fm.temporaryDirectory
            .appendingPathComponent("pptx-replace-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        try run("/usr/bin/unzip", ["-q", "-o", source.path, "-d", work.path])
        let existing = try relativeFiles(in: work)
        // 共用 media 检测（v0.9.19 F17）：同一 media 被多个 slide 引用时不能原地覆盖。
        var mediaSlides: [String: Set<String>] = [:]
        for path in existing where path.hasPrefix("ppt/slides/_rels/") && path.hasSuffix(".rels") {
            guard let relsXML = readText(work.appendingPathComponent(path)) else { continue }
            for (_, media) in PPTXImageCore.imageRelationships(relsXML) {
                mediaSlides[media, default: []].insert(path)
            }
        }
        let sharedMedia = Set(mediaSlides.filter { $0.value.count > 1 }.keys)

        // 放映位置 → 部件号（v0.9.19 F10）：PowerPoint 重排幻灯片不改文件名。
        let index = max(1, slideIndex)
        let ordered = PptxTextPatcher.orderedSlideParts(in: work)
        guard ordered.indices.contains(index - 1) else {
            throw ReplaceError.malformedPackage("slide \(index)")
        }
        let part = ordered[index - 1]
        let slidePath = "ppt/slides/slide\(part).xml"
        let relsPath = "ppt/slides/_rels/slide\(part).xml.rels"
        guard let slide = readText(work.appendingPathComponent(slidePath)),
              let rels = readText(work.appendingPathComponent(relsPath)) else {
            throw ReplaceError.malformedPackage("slide \(index)")
        }
        guard let plan = PPTXImageReplaceCore.plan(
            slideIndex: part, pictureIndex: pictureIndex,
            pictureName: pictureName, imageExtension: ext,
            slideXML: slide, relsXML: rels, existingPaths: existing,
            sharedMediaPaths: sharedMedia) else {
            throw ReplaceError.noSuchPicture
        }

        let mediaURL = work.appendingPathComponent(plan.newMediaPath)
        try fm.createDirectory(at: mediaURL.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        do {
            // 同扩展名覆盖时目标 media 已存在（copyItem 会拒绝）；统一走原子写。
            let bytes = try Data(contentsOf: image)
            try bytes.write(to: mediaURL, options: .atomic)
        } catch {
            throw ReplaceError.ioFailed("could not copy the image: \(error.localizedDescription)")
        }
        if !plan.overwrite {
            let updatedRels = PPTXImageReplaceCore.replacingTarget(
                rels, relationshipID: plan.relationshipID,
                mediaPath: plan.newMediaPath)
            try write(updatedRels, to: work.appendingPathComponent(relsPath))
            let typesURL = work.appendingPathComponent("[Content_Types].xml")
            guard let types = readText(typesURL) else {
                throw ReplaceError.malformedPackage("[Content_Types].xml")
            }
            try write(PPTXImageReplaceCore.addingMediaContentType(
                types, extension: plan.newExtension), to: typesURL)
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
        guard case .success = PresentationReader.read(url: output) else {
            try? fm.removeItem(at: output)
            throw ReplaceError.ioFailed("the new package did not read back")
        }
        return Result(slideIndex: index, pictureIndex: pictureIndex,
                      mediaPath: plan.newMediaPath,
                      overwroteMedia: plan.overwrite, slidePath: slidePath)
    }

    /// 读主题色（`theme1`/`theme2`…，取第一个存在且解析出颜色的）。
    static func theme(of source: URL) -> [PPTXImageReplaceCore.ThemeColor] {
        guard source.pathExtension.lowercased() == "pptx" else { return [] }
        for name in ["theme1.xml", "theme2.xml", "theme3.xml"] {
            guard let output = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-p", source.path, "ppt/theme/\(name)"],
                timeout: 30, captureStdout: true),
                output.status == 0,
                let xml = String(data: output.stdout, encoding: .utf8) else { continue }
            let colors = PPTXImageReplaceCore.themeColors(themeXML: xml)
            if !colors.isEmpty { return colors }
        }
        return []
    }

    // MARK: - 文件辅助

    private static func normalizedExtension(_ raw: String) -> String {
        let ext = raw.lowercased()
        return ext == "jpg" ? "jpeg" : ext
    }

    private static func imageIsReadable(_ url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            return false
        }
        return width > 0 && height > 0
    }

    private static func relativeFiles(in root: URL) throws -> Set<String> {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey]) else {
            throw ReplaceError.ioFailed("could not list the package")
        }
        var files = Set<String>()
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
            throw ReplaceError.ioFailed(error.localizedDescription)
        }
    }

    private static func run(_ executable: String, _ arguments: [String],
                            workingDirectory: URL? = nil) throws {
        do {
            let output = try ProcessTimeout.run(
                executable: URL(fileURLWithPath: executable),
                arguments: arguments, timeout: 30,
                workingDirectory: workingDirectory)
            guard output.status == 0 else {
                throw ReplaceError.ioFailed(
                    output.stderr.isEmpty ? "\(executable) exited \(output.status)"
                        : String(output.stderr.prefix(240)))
            }
        } catch let error as ReplaceError {
            throw error
        } catch {
            throw ReplaceError.ioFailed(error.localizedDescription)
        }
    }
}
