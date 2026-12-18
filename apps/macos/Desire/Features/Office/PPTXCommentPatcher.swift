import Foundation

/// PPTX 批注写回 IO（v0.9.27 ⑦-1）：解包 → 只改批注相关部件
/// （`ppt/commentAuthors.xml`、`ppt/comments/commentN.xml`、slide rels、
/// `[Content_Types].xml`）→ 重打包 → `unzip -t` → `PresentationReader` 回读。
/// 默认原地保存先留 `.pptx.bak`，inPlace=false 写新文件；现代 threaded 批注拒绝写入。
nonisolated enum PPTXCommentPatcher {
    struct Result: Equatable, Sendable {
        var path: String
        var backupPath: String?
        var slideIndex: Int
        var comments: [PPTXCommentCore.Comment]
    }

    enum Failure: LocalizedError, Equatable {
        case unreadableSource
        case noSuchSlide
        case invalidComment(String)
        case noSuchComment
        case modernUnsupported
        case outputExists
        case samePath
        case malformedPackage(String)
        case ioFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadableSource: "Could not read this .pptx"
            case .noSuchSlide: "No such slide in this .pptx"
            case .invalidComment(let message): message
            case .noSuchComment: "No such comment on that slide"
            case .modernUnsupported: "This deck uses modern threaded comments; editing them is not supported"
            case .outputExists: "Output already exists"
            case .samePath: "Output must differ from the source"
            case .malformedPackage(let reason): "This .pptx is missing \(reason)"
            case .ioFailed(let reason): "Could not update comments: \(reason)"
            }
        }
    }

    static func add(from source: URL, slideIndex: Int, text: String, author: String?,
                    inPlace: Bool, output: URL? = nil) throws -> Result {
        if let message = PPTXCommentCore.validate(text: text, author: author) {
            throw Failure.invalidComment(message)
        }
        return try apply(source: source, slideIndex: slideIndex, inPlace: inPlace,
                         output: output, operation: .add(text: text.trimmingCharacters(
                            in: .whitespacesAndNewlines),
                            author: PPTXCommentCore.normalizedAuthor(author)))
    }

    static func delete(from source: URL, slideIndex: Int, idx: Int,
                       inPlace: Bool, output: URL? = nil) throws -> Result {
        guard idx >= 1 else { throw Failure.noSuchComment }
        return try apply(source: source, slideIndex: slideIndex, inPlace: inPlace,
                         output: output, operation: .delete(idx: idx))
    }

    private enum Operation {
        case add(text: String, author: String)
        case delete(idx: Int)
    }

    private static func apply(source: URL, slideIndex: Int, inPlace: Bool, output: URL?,
                              operation: Operation) throws -> Result {
        guard source.pathExtension.lowercased() == "pptx" else { throw Failure.unreadableSource }
        guard slideIndex >= 1 else { throw Failure.noSuchSlide }
        let fm = FileManager.default
        let destination: URL
        if inPlace {
            destination = source
        } else {
            guard let output else { throw Failure.ioFailed("output path required when not in place") }
            guard output.standardizedFileURL != source.standardizedFileURL else { throw Failure.samePath }
            guard !fm.fileExists(atPath: output.path) else { throw Failure.outputExists }
            destination = output
        }
        let work = fm.temporaryDirectory.appendingPathComponent("pptx-comments-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        try run("/usr/bin/unzip", ["-q", "-o", source.path, "-d", work.path])

        // 现代 threaded 批注（modernComment*.xml / p188:cm）不写，保持原字节。
        if hasModernCommentPart(in: work) { throw Failure.modernUnsupported }

        let ordered = PptxTextPatcher.orderedSlideParts(in: work)
        guard ordered.indices.contains(slideIndex - 1) else { throw Failure.noSuchSlide }
        let slidePart = ordered[slideIndex - 1]
        let slideXMLPath = "ppt/slides/slide\(slidePart).xml"
        let slideXML = readText(work.appendingPathComponent(slideXMLPath)) ?? ""
        if PPTXCommentCore.hasModernCommentXML(slideXML) { throw Failure.modernUnsupported }
        let relsRelative = "ppt/slides/_rels/slide\(slidePart).xml.rels"
        let relsURL = work.appendingPathComponent(relsRelative)
        var relsXML = readText(relsURL) ?? ""
        if PPTXCommentCore.hasModernComments(slideXML: slideXML, relsXML: relsXML) {
            throw Failure.modernUnsupported
        }
        var commentPartPath: String?
        if let target = PPTXCommentCore.commentsTarget(inRelsXML: relsXML) {
            if PPTXCommentCore.isModernCommentPart(target) { throw Failure.modernUnsupported }
            commentPartPath = normalizedTarget(target)
        }
        let authorsPath = PPTXCommentCore.authorsPartPath
        let authorsURL = work.appendingPathComponent(authorsPath)
        let existingAuthorsXML = readText(authorsURL)
        let authorsMap = PPTXCommentCore.parseAuthors(existingAuthorsXML ?? "")
        let existingCommentsXML = commentPartPath.flatMap {
            readText(work.appendingPathComponent($0))
        }
        let existingParsed = commentPartPath.flatMap {
            _ in existingCommentsXML.map {
                PPTXCommentCore.parseComments($0, slideIndex: slideIndex, authors: authorsMap)
            }
        }

        var authorsResult: (xml: String, authorID: Int, changed: Bool)?
        switch operation {
        case .add(let text, let author):
            authorsResult = PPTXCommentCore.authorsXML(existing: existingAuthorsXML, name: author)
            let authorID = authorsResult?.authorID ?? 0
            let nextIdx = existingParsed?.nextIdx ?? 1
            let comment = PPTXCommentCore.commentXML(
                id: nextIdx, authorId: authorID, idx: nextIdx, date: nil, text: text)
            let updatedComments = PPTXCommentCore.appendComment(
                to: existingCommentsXML, comment: comment)
            if commentPartPath == nil {
                let existingParts = commentPartPaths(in: work)
                let path = PPTXCommentCore.commentPartPath(slideIndex: slideIndex,
                                                           existing: existingParts)
                commentPartPath = path
                let relsResult = PPTXCommentCore.relsPatch(relsXML: relsXML, commentPart: path)
                relsXML = relsResult.xml
                try write(relsXML, to: relsURL, failure: Failure.ioFailed("Could not write slide relationships"))
            }
            guard let path = commentPartPath else { throw Failure.ioFailed("No comment part path") }
            try write(updatedComments, to: work.appendingPathComponent(path),
                      failure: Failure.ioFailed("Could not write the comment part"))
        case .delete(let idx):
            guard let path = commentPartPath, let existingXML = existingCommentsXML else {
                throw Failure.noSuchComment
            }
            if !(existingParsed?.comments.contains(where: { $0.id == idx }) ?? false) {
                throw Failure.noSuchComment
            }
            guard let updated = PPTXCommentCore.deleteComment(xml: existingXML, idx: idx) else {
                throw Failure.noSuchComment
            }
            try write(updated, to: work.appendingPathComponent(path),
                      failure: Failure.ioFailed("Could not write the comment part"))
        }

        if let authorsResult {
            let shouldWrite = authorsResult.changed || !fm.fileExists(atPath: authorsURL.path)
            if shouldWrite {
                try write(authorsResult.xml, to: authorsURL,
                          failure: Failure.ioFailed("Could not write comment authors"))
            }
        }
        guard let finalCommentPath = commentPartPath else {
            throw Failure.ioFailed("No comment part")
        }
        let contentTypesURL = work.appendingPathComponent("[Content_Types].xml")
        guard let contentTypes = readText(contentTypesURL) else {
            throw Failure.malformedPackage("[Content_Types].xml")
        }
        let updatedTypes = PPTXCommentCore.contentTypesPatch(
            xml: contentTypes, partPaths: [authorsPath, finalCommentPath])
        if updatedTypes != contentTypes {
            try write(updatedTypes, to: contentTypesURL,
                      failure: Failure.ioFailed("Could not update [Content_Types].xml"))
        }

        // 打包到临时 .pptx 并校验；通过后再落位（原地先留 .pptx.bak）。
        let tempOut = fm.temporaryDirectory
            .appendingPathComponent("pptx-comment-out-\(UUID().uuidString).pptx")
        defer { try? fm.removeItem(at: tempOut) }
        let entries = ((try? fm.contentsOfDirectory(atPath: work.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            .sorted()
        guard !entries.isEmpty else { throw Failure.ioFailed("empty package") }
        try run("/usr/bin/zip", ["-q", "-r", tempOut.path] + entries, workingDirectory: work)
        try run("/usr/bin/unzip", ["-t", "-q", tempOut.path])
        let readBack: PresentationDocument
        switch PresentationReader.read(url: tempOut) {
        case .success(let doc):
            readBack = doc
        case .failure(let error):
            throw Failure.ioFailed("the new package did not read back: \(error.message)")
        }
        guard readBack.slides.indices.contains(slideIndex - 1) else {
            throw Failure.noSuchSlide
        }
        let comments = readBack.slides[slideIndex - 1].comments
        switch operation {
        case .add:
            guard !comments.isEmpty else {
                throw Failure.ioFailed("the new comment did not read back")
            }
        case .delete(let idx):
            if comments.contains(where: { $0.id == idx }) {
                throw Failure.ioFailed("the deleted comment still reads back")
            }
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        var backupPath: String?
        if inPlace {
            let receipt: OfficeBackupHistoryService.BackupReceipt
            switch OfficeBackupHistoryService.beginBackup(for: source) {
            case .failure(let error):
                throw Failure.ioFailed(error.rawValue)
            case .success(let value):
                receipt = value
            }
            do {
                _ = try fm.replaceItemAt(source, withItemAt: tempOut)
                OfficeBackupHistoryService.commitBackup(receipt)
                backupPath = receipt.backup.path
            } catch {
                if fm.fileExists(atPath: receipt.backup.path) {
                    try? fm.removeItem(at: source)
                    try? fm.copyItem(atPath: receipt.backup.path, toPath: source.path)
                }
                OfficeBackupHistoryService.rollbackBackup(receipt)
                throw Failure.ioFailed(error.localizedDescription)
            }
        } else {
            do {
                try fm.moveItem(at: tempOut, to: destination)
            } catch {
                throw Failure.ioFailed(error.localizedDescription)
            }
        }
        return Result(path: destination.path, backupPath: backupPath,
                      slideIndex: slideIndex, comments: comments)
    }

    // MARK: - 辅助

    private static func hasModernCommentPart(in work: URL) -> Bool {
        let fm = FileManager.default
        let commentsDir = work.appendingPathComponent("ppt/comments")
        if let names = try? fm.contentsOfDirectory(atPath: commentsDir.path) {
            if names.contains(where: { PPTXCommentCore.isModernCommentPart("ppt/comments/\($0)") }) {
                return true
            }
        }
        let authors = work.appendingPathComponent(PPTXCommentCore.authorsPartPath)
        if let text = try? String(contentsOf: authors, encoding: .utf8),
           PPTXCommentCore.hasModernCommentXML(text) {
            return true
        }
        return false
    }

    private static func commentPartPaths(in work: URL) -> [String] {
        let fm = FileManager.default
        let commentsDir = work.appendingPathComponent("ppt/comments")
        let names = (try? fm.contentsOfDirectory(atPath: commentsDir.path)) ?? []
        return names.filter { name in
            let lower = name.lowercased()
            return lower.hasPrefix("comment") && lower.hasSuffix(".xml")
        }.map { "ppt/comments/\($0)" }
    }

    private static func normalizedTarget(_ target: String) -> String? {
        var path = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return nil }
        if path.hasPrefix("/") {
            path.removeFirst()
            return path.hasPrefix("ppt/") ? path : "ppt/" + path
        }
        if path.hasPrefix("ppt/") { return path }
        var parts = ["ppt", "slides"]
        for component in path.split(separator: "/") {
            switch component {
            case ".": continue
            case "..": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(String(component))
            }
        }
        return parts.joined(separator: "/")
    }

    private static func readText(_ url: URL) -> String? {
        (try? String(contentsOf: url, encoding: .utf8))
            ?? (try? String(contentsOf: url, encoding: .utf16))
    }

    private static func write(_ text: String, to url: URL, failure: Failure) throws {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw failure
        }
    }

    private static func run(_ executable: String, _ arguments: [String],
                            workingDirectory: URL? = nil) throws {
        do {
            let output = try ProcessTimeout.run(
                executable: URL(fileURLWithPath: executable),
                arguments: arguments, timeout: 60,
                workingDirectory: workingDirectory)
            guard output.status == 0 else {
                throw Failure.ioFailed(output.stderr.isEmpty
                    ? "\(executable) exited \(output.status)"
                    : String(output.stderr.prefix(240)))
            }
        } catch let error as Failure {
            throw error
        } catch {
            throw Failure.ioFailed(error.localizedDescription)
        }
    }
}
