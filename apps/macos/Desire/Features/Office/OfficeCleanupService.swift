import CryptoKit
import Foundation

/// Office 批注/修订/宏清理副本服务（v0.9.42 O-15）。
///
/// 源文件只读；在临时目录解包、做有限 XML 变换、重打包、`unzip -t`、二次解包
/// 逐文件哈希比对并做语义回读；验证通过后才写入新输出（覆盖需 overwrite）。
@MainActor
enum OfficeCleanupService {
    struct PreviewInfo: Equatable, Sendable {
        var path: String
        var kind: String
        var sizeBytes: Int
        var entryCount: Int
        var preview: OfficeCleanupCore.Preview

        var bridgeJSON: [String: Any] {
            var out = preview.bridgeJSON
            out["path"] = path
            out["sizeBytes"] = sizeBytes
            out["entryCount"] = entryCount
            return out
        }
    }

    struct ApplyReceipt: Equatable, Sendable {
        var source: String
        var output: String
        var kind: String
        var removed: OfficeCleanupCore.RemovedCounts
        var bytes: Int
        var sha256: String
        var warnings: [String]

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "source": source,
                "output": output,
                "kind": kind,
                "removed": removed.bridgeJSON,
                "bytes": bytes,
                "sha256": sha256,
                "warnings": warnings,
            ]
        }
    }

    private struct ArchiveSource {
        var url: URL
        var kind: String
        var files: [ArchiveKit.Entry]
        var fileMap: [String: String]
        var presentPaths: [String]
        var totalBytes: Int64
    }

    private enum LocalError: Error {
        case failure(OfficeCleanupCore.Failure)
    }

    static func message(for error: OfficeCleanupCore.Failure) -> String {
        switch error {
        case .invalidInput: return String(localized: "Invalid cleanup input.")
        case .notFound: return String(localized: "The document was not found.")
        case .unsupportedType: return String(localized: "Only .docx, .pptx and .xlsx documents are supported.")
        case .encryptedOrLegacy: return String(localized: "Legacy or encrypted Office files are not supported.")
        case .invalidPackage: return String(localized: "The Office package is invalid or unreadable.")
        case .modernCommentsUnsupported:
            return String(localized: "Modern threaded comments cannot be cleaned safely.")
        case .invalidOutput: return String(localized: "The output path is invalid or not allowed.")
        case .outputExists: return String(localized: "The output file already exists.")
        case .writeFailed: return String(localized: "Could not write the cleaned copy.")
        case .verificationFailed: return String(localized: "Cleaned copy verification failed.")
        }
    }

    private nonisolated static func resolve(_ raw: String) -> URL {
        URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardizedFileURL
    }

    private nonisolated static func source(_ raw: String) -> Result<(URL, String), OfficeCleanupCore.Failure> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else { return .failure(.invalidInput) }
        let url = resolve(trimmed)
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return .failure(.notFound)
        }
        if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            return .failure(.invalidInput)
        }
        let ext = url.pathExtension.lowercased()
        if ["doc", "ppt", "xls"].contains(ext) { return .failure(.encryptedOrLegacy) }
        guard ["docx", "pptx", "xlsx"].contains(ext) else { return .failure(.unsupportedType) }
        if let handle = try? FileHandle(forReadingFrom: url),
           let magic = try? handle.read(upToCount: 4) {
            try? handle.close()
            if magic.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) {
                return .failure(.encryptedOrLegacy)
            }
        }
        return .success((url, ext))
    }

    private nonisolated static let requiredPartByKind: [String: String] = [
        "docx": "word/document.xml",
        "pptx": "ppt/presentation.xml",
        "xlsx": "xl/workbook.xml",
    ]

    private nonisolated static func archiveSource(_ raw: String)
        -> Result<ArchiveSource, OfficeCleanupCore.Failure> {
        let sourceURL: URL
        let kind: String
        switch source(raw) {
        case .failure(let error): return .failure(error)
        case .success(let pair): sourceURL = pair.0; kind = pair.1
        }
        guard let entries = ArchiveKit.listZip(archiveURL: sourceURL) else {
            return .failure(.invalidPackage)
        }
        let files = entries.filter { !$0.isDirectory }
        guard !files.isEmpty, files.count <= OfficeCleanupCore.maxFiles else {
            return .failure(.invalidPackage)
        }
        var total: Int64 = 0
        var fileMap: [String: String] = [:]
        var present: [String] = []
        for entry in files {
            guard ArchiveKit.unsafeMemberPath(entry.path) == nil, !entry.isLink else {
                return .failure(.invalidPackage)
            }
            let components = entry.path.split(separator: "/", omittingEmptySubsequences: false)
            guard !components.isEmpty, components[0] != "__MACOSX" else {
                return .failure(.invalidPackage)
            }
            for component in components {
                if component.isEmpty || component == "." || component == ".."
                    || component.hasPrefix(".") {
                    return .failure(.invalidPackage)
                }
            }
            let lower = entry.path.lowercased()
            guard fileMap[lower] == nil else { return .failure(.invalidPackage) }
            let size = max(0, entry.sizeBytes)
            if size > OfficeCleanupCore.maxTotalBytes
                || total > OfficeCleanupCore.maxTotalBytes - size {
                return .failure(.invalidPackage)
            }
            total += size
            fileMap[lower] = entry.path
            present.append(entry.path)
        }
        guard fileMap["[content_types].xml"] != nil,
              let required = requiredPartByKind[kind],
              fileMap[required] != nil else {
            return .failure(.invalidPackage)
        }
        return .success(ArchiveSource(
            url: sourceURL, kind: kind, files: files, fileMap: fileMap,
            presentPaths: present, totalBytes: total))
    }

    private nonisolated static func readPart(_ archive: ArchiveSource, lower: String,
                                             required: Bool)
        -> Result<String?, OfficeCleanupCore.Failure> {
        guard let actual = archive.fileMap[lower] else {
            return required ? .failure(.invalidPackage) : .success(nil)
        }
        guard let data = ArchiveKit.read(archiveURL: archive.url, entryPath: actual),
              let text = String(data: data, encoding: .utf8) else {
            return .failure(.invalidPackage)
        }
        return .success(text)
    }

    private nonisolated static func buildPreview(_ archive: ArchiveSource)
        -> Result<OfficeCleanupCore.Preview, OfficeCleanupCore.Failure> {
        let macros = OfficeCleanupCore.macroParts(
            kind: archive.kind, presentParts: archive.presentPaths)
        let hasSignatures = OfficeCleanupCore.hasSignatures(partPaths: archive.presentPaths)
        switch archive.kind {
        case "docx":
            let document: String
            switch readPart(archive, lower: "word/document.xml", required: true) {
            case .failure(let error): return .failure(error)
            case .success(let value): document = value ?? ""
            }
            let comments = readPart(archive, lower: "word/comments.xml", required: false)
            let extended = readPart(archive, lower: "word/commentsextended.xml", required: false)
            let ids = readPart(archive, lower: "word/commentsids.xml", required: false)
            let people = readPart(archive, lower: "word/people.xml", required: false)
            let parts: [Result<String?, OfficeCleanupCore.Failure>] = [comments, extended, ids, people]
            for part in parts {
                if case .failure(let error) = part { return .failure(error) }
            }
            func value(_ result: Result<String?, OfficeCleanupCore.Failure>) -> String? {
                if case .success(let text) = result { return text }
                return nil
            }
            return .success(OfficeCleanupCore.previewXML(
                kind: "docx", documentXML: document, commentsXML: value(comments),
                commentsExtendedXML: value(extended), commentsIdsXML: value(ids),
                peopleXML: value(people), pptxCommentFiles: [:],
                macroParts: macros, hasSignatures: hasSignatures))
        case "pptx":
            switch readPart(archive, lower: "ppt/presentation.xml", required: true) {
            case .failure(let error): return .failure(error)
            case .success: break
            }
            var commentFiles: [String: String] = [:]
            for (lower, actual) in archive.fileMap.sorted(by: { $0.key < $1.key }) {
                let include = (lower.hasPrefix("ppt/comments/") && lower.hasSuffix(".xml"))
                    || lower == "ppt/commentauthors.xml"
                    || (lower.hasPrefix("ppt/slides/") && lower.hasSuffix(".xml"))
                    || (lower.hasPrefix("ppt/slides/_rels/") && lower.hasSuffix(".rels"))
                    || lower == "ppt/_rels/presentation.xml.rels"
                    || ((lower.hasSuffix(".xml") || lower.hasSuffix(".rels"))
                        && lower.contains("moderncomment"))
                guard include else { continue }
                switch readPart(archive, lower: lower, required: true) {
                case .failure(let error): return .failure(error)
                case .success(let text):
                    commentFiles[actual] = text ?? ""
                }
            }
            return .success(OfficeCleanupCore.previewXML(
                kind: "pptx", documentXML: nil, commentsXML: nil,
                commentsExtendedXML: nil, commentsIdsXML: nil, peopleXML: nil,
                pptxCommentFiles: commentFiles, macroParts: macros,
                hasSignatures: hasSignatures))
        case "xlsx":
            switch readPart(archive, lower: "xl/workbook.xml", required: true) {
            case .failure(let error): return .failure(error)
            case .success: break
            }
            return .success(OfficeCleanupCore.previewXML(
                kind: "xlsx", documentXML: nil, commentsXML: nil,
                commentsExtendedXML: nil, commentsIdsXML: nil, peopleXML: nil,
                pptxCommentFiles: [:], macroParts: macros,
                hasSignatures: hasSignatures))
        default:
            return .failure(.unsupportedType)
        }
    }

    private nonisolated static func previewSync(_ path: String)
        -> Result<PreviewInfo, OfficeCleanupCore.Failure> {
        let archive: ArchiveSource
        switch archiveSource(path) {
        case .failure(let error): return .failure(error)
        case .success(let value): archive = value
        }
        let preview: OfficeCleanupCore.Preview
        switch buildPreview(archive) {
        case .failure(let error): return .failure(error)
        case .success(let value): preview = value
        }
        return .success(PreviewInfo(
            path: archive.url.path, kind: archive.kind,
            sizeBytes: Int(archive.totalBytes), entryCount: archive.files.count,
            preview: preview))
    }

    // MARK: - 文件快照 / 哈希

    private nonisolated static func sha256File(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        do {
            while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                hasher.update(data: chunk)
            }
        } catch {
            return nil
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func sha256Data(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func containsSymlink(_ root: URL) -> Bool {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: []) else { return true }
        for case let url as URL in enumerator {
            if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
                return true
            }
        }
        return false
    }

    private nonisolated static func snapshotFiles(_ root: URL) -> [String: String]? {
        let fm = FileManager.default
        let rootPath = root.standardizedFileURL.path
        let privateRootPath = "/private" + rootPath
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        let privatePrefix = privateRootPath + "/"
        guard let enumerator = fm.enumerator(
            at: URL(fileURLWithPath: rootPath, isDirectory: true),
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey],
            options: []) else { return nil }
        var out: [String: String] = [:]
        for case let url as URL in enumerator {
            let raw = url.path
            let normalized = raw.hasPrefix(privatePrefix)
                ? String(raw.dropFirst("/private".count)) : raw
            guard normalized.hasPrefix(prefix) else { return nil }
            let relative = String(normalized.dropFirst(prefix.count))
            guard let values = try? url.resourceValues(forKeys: [
                .isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey]) else { return nil }
            if values.isSymbolicLink == true { return nil }
            if values.isDirectory == true { continue }
            guard values.isRegularFile == true else { continue }
            guard let hash = sha256File(url) else { return nil }
            out[relative] = hash
        }
        return out
    }

    // MARK: - 应用

    private nonisolated static func applySync(
        path: String, output: String, options: OfficeCleanupCore.Options, overwrite: Bool)
        -> Result<ApplyReceipt, OfficeCleanupCore.Failure> {
        let cleanPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanOutput = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPath.isEmpty, !cleanOutput.isEmpty,
              !cleanPath.contains("\0"), !cleanOutput.contains("\0") else {
            return .failure(.invalidInput)
        }
        let archive: ArchiveSource
        switch archiveSource(cleanPath) {
        case .failure(let error): return .failure(error)
        case .success(let value): archive = value
        }
        let preview: OfficeCleanupCore.Preview
        switch buildPreview(archive) {
        case .failure(let error): return .failure(error)
        case .success(let value): preview = value
        }
        if let failure = OfficeCleanupCore.validateOptions(
            options, kind: archive.kind, preview: preview) {
            return .failure(failure)
        }
        let outputURL: URL
        let candidateOutput = resolve(cleanOutput)
        switch OfficeCleanupCore.validateOutput(
            source: archive.url, output: candidateOutput, overwrite: overwrite) {
        case .failure(let error): return .failure(error)
        case .success(let url): outputURL = url
        }
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent(
            "office-cleanup-\(UUID().uuidString)", isDirectory: true)
        let verify = fm.temporaryDirectory.appendingPathComponent(
            "office-cleanup-verify-\(UUID().uuidString)", isDirectory: true)
        let parent = outputURL.deletingLastPathComponent()
        let tempZip = parent.appendingPathComponent(
            ".\(outputURL.lastPathComponent).\(UUID().uuidString).tmp.\(outputURL.pathExtension)")
        defer {
            try? fm.removeItem(at: work)
            try? fm.removeItem(at: verify)
            try? fm.removeItem(at: tempZip)
        }
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            _ = try ArchiveKit.extractZip(archiveURL: archive.url, to: work)
        } catch {
            return .failure(.writeFailed)
        }
        if containsSymlink(work) { return .failure(.invalidPackage) }
        guard let baseline = snapshotFiles(work), !baseline.isEmpty else {
            return .failure(.writeFailed)
        }
        let baselineKeys = Set(baseline.keys)
        var actualByLower: [String: String] = [:]
        for rel in baseline.keys { actualByLower[rel.lowercased()] = rel }
        func actualPath(_ name: String) -> String? {
            actualByLower[name.lowercased()]
        }
        var modified = Set<String>()
        var removed = Set<String>()
        var counts = OfficeCleanupCore.RemovedCounts(
            comments: 0, revisionsAccepted: 0, revisionsRejected: 0,
            revisionsSkipped: 0, macros: 0)
        func fullURL(_ relative: String) -> URL {
            work.appendingPathComponent(relative)
        }
        func readWorkText(_ relative: String) -> String? {
            try? String(contentsOf: fullURL(relative), encoding: .utf8)
        }
        func writeWorkText(_ relative: String, _ text: String) -> Bool {
            do {
                try text.write(to: fullURL(relative), atomically: true, encoding: .utf8)
                modified.insert(relative)
                return true
            } catch {
                return false
            }
        }
        func removeWorkPart(_ relative: String) {
            if fm.fileExists(atPath: fullURL(relative).path) {
                try? fm.removeItem(at: fullURL(relative))
            }
            removed.insert(relative)
            modified.remove(relative)
        }
        func updateContentTypes(_ transform: (String) -> String) -> OfficeCleanupCore.Failure? {
            guard let typesRel = actualPath("[Content_Types].xml"),
                  var xml = readWorkText(typesRel) else {
                return .invalidPackage
            }
            let cleaned = transform(xml)
            if cleaned != xml {
                guard writeWorkText(typesRel, cleaned) else { return .writeFailed }
                xml = cleaned
            }
            return nil
        }
        func updateRelationships(_ transform: (String) -> String) -> OfficeCleanupCore.Failure? {
            for rel in baseline.keys.sorted()
            where rel.lowercased().hasSuffix(".rels") && !removed.contains(rel) {
                guard let xml = readWorkText(rel) else { return .writeFailed }
                let cleaned = transform(xml)
                if cleaned != xml, !writeWorkText(rel, cleaned) { return .writeFailed }
            }
            return nil
        }

        if archive.kind == "docx" {
            guard let documentRel = actualPath("word/document.xml"),
                  var documentXML = readWorkText(documentRel) else {
                return .failure(.invalidPackage)
            }
            if options.removeComments {
                let cleaned = OfficeCleanupCore.removeAllDocxCommentMarkup(documentXML: documentXML)
                if cleaned != documentXML {
                    guard writeWorkText(documentRel, cleaned) else {
                        return .failure(.writeFailed)
                    }
                    documentXML = cleaned
                }
                for rel in baseline.keys.sorted()
                where OfficeCleanupCore.isDocxCommentPart(rel)
                    || OfficeCleanupCore.isDocxCommentRelsPart(rel) {
                    removeWorkPart(rel)
                }
                if let failure = updateRelationships(OfficeCleanupCore.removeDocxCommentRelationships) {
                    return .failure(failure)
                }
                if let failure = updateContentTypes(OfficeCleanupCore.removeDocxCommentContentTypes) {
                    return .failure(failure)
                }
                counts.comments = preview.commentCount
            }
            if let mode = options.revisionsMode {
                let result = OfficeCleanupCore.applyRevisions(documentXML: documentXML, mode: mode)
                if result.xml != documentXML {
                    guard writeWorkText(documentRel, result.xml) else {
                        return .failure(.writeFailed)
                    }
                    documentXML = result.xml
                }
                if mode == .accept {
                    counts.revisionsAccepted = result.applied
                } else {
                    counts.revisionsRejected = result.applied
                }
                counts.revisionsSkipped = preview.complexRevisionCount
            }
        } else if archive.kind == "pptx" {
            if options.removeComments {
                if preview.modernCommentCount > 0 {
                    return .failure(.modernCommentsUnsupported)
                }
                for rel in baseline.keys.sorted()
                where OfficeCleanupCore.isPPTXLegacyCommentPart(rel)
                    || OfficeCleanupCore.isPPTXCommentAuthorsPart(rel)
                    || OfficeCleanupCore.isPPTXCommentRelsPart(rel) {
                    removeWorkPart(rel)
                }
                if let failure = updateRelationships(OfficeCleanupCore.removePPTXCommentRelationships) {
                    return .failure(failure)
                }
                if let failure = updateContentTypes(OfficeCleanupCore.removePPTXCommentContentTypes) {
                    return .failure(failure)
                }
                counts.comments = preview.commentCount
            }
        } else if archive.kind == "xlsx" {
            if options.removeComments || options.revisionsMode != nil {
                return .failure(.invalidInput)
            }
        }

        if options.removeMacros {
            let whitelist = Set(OfficeCleanupCore.macroPartWhitelist(kind: archive.kind).map {
                OfficeCleanupCore.normalizedPartPath($0)
            })
            let mainMacroParts = baseline.keys.filter {
                whitelist.contains(OfficeCleanupCore.normalizedPartPath($0))
            }
            var removeTargets = Set(mainMacroParts)
            for canonical in OfficeCleanupCore.macroPartWhitelist(kind: archive.kind) {
                let rels = OfficeCleanupCore.partRelsPath(for: canonical)
                if let actual = actualPath(rels) { removeTargets.insert(actual) }
            }
            for part in mainMacroParts {
                if let actual = actualPath(OfficeCleanupCore.partRelsPath(for: part)) {
                    removeTargets.insert(actual)
                }
            }
            for rel in removeTargets.sorted() { removeWorkPart(rel) }
            counts.macros = mainMacroParts.count
            if let failure = updateRelationships(OfficeCleanupCore.removeMacroRelationships) {
                return .failure(failure)
            }
            if let failure = updateContentTypes({
                OfficeCleanupCore.removeMacroContentTypes($0, kind: archive.kind)
            }) {
                return .failure(failure)
            }
        }

        var warnings: [String] = []
        if preview.modernCommentCount > 0 {
            warnings.append("modern-comments-present")
        }
        if archive.kind == "docx", preview.complexRevisionCount > 0 {
            warnings.append(options.revisionsMode != nil
                ? "complex-revisions-kept" : "complex-revisions-present")
        }
        if preview.hasSignatures { warnings.append("signature-invalidated") }

        // 1) 未改部件字节未变、无新增文件、被删部件确实消失。
        guard let edited = snapshotFiles(work) else { return .failure(.verificationFailed) }
        let editedKeys = Set(edited.keys)
        for rel in removed where editedKeys.contains(rel) { return .failure(.verificationFailed) }
        for rel in baselineKeys where !removed.contains(rel) && !editedKeys.contains(rel) {
            return .failure(.verificationFailed)
        }
        for rel in editedKeys where !baselineKeys.contains(rel) { return .failure(.verificationFailed) }
        for rel in editedKeys where !modified.contains(rel) && !removed.contains(rel) {
            if edited[rel] != baseline[rel] { return .failure(.verificationFailed) }
        }

        // 2) 重打包 + unzip -t，再解包逐文件哈希比对。
        let entries = ((try? fm.contentsOfDirectory(atPath: work.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            .sorted()
        guard !entries.isEmpty, let zip = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/zip"),
            arguments: ["-q", "-r", tempZip.path] + entries,
            timeout: 30, workingDirectory: work), zip.status == 0,
              let test = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-t", "-q", tempZip.path], timeout: 30, discardStdout: true),
              test.status == 0 else {
            return .failure(.writeFailed)
        }
        do {
            try fm.createDirectory(at: verify, withIntermediateDirectories: true)
            _ = try ArchiveKit.extractZip(archiveURL: tempZip, to: verify)
        } catch {
            return .failure(.verificationFailed)
        }
        if containsSymlink(verify) { return .failure(.verificationFailed) }
        guard let readBack = snapshotFiles(verify), readBack == edited else {
            return .failure(.verificationFailed)
        }

        // 3) 语义回读：被请求清理的批注/修订/宏确实消失且未破坏其他部件。
        func verifyText(_ relative: String) -> String? {
            try? String(contentsOf: verify.appendingPathComponent(relative), encoding: .utf8)
        }
        let readBackKeys = Array(readBack.keys)
        if archive.kind == "docx" {
            if options.removeComments {
                if readBackKeys.contains(where: { OfficeCleanupCore.isDocxCommentPart($0) })
                    || readBackKeys.contains(where: { OfficeCleanupCore.isDocxCommentRelsPart($0) }) {
                    return .failure(.verificationFailed)
                }
                guard let docRel = actualPath("word/document.xml"),
                      let docXML = verifyText(docRel),
                      !OfficeCleanupCore.hasCommentMarkers(docXML) else {
                    return .failure(.verificationFailed)
                }
                for rel in readBackKeys where rel.lowercased().hasSuffix(".rels") {
                    guard let xml = verifyText(rel),
                          OfficeCleanupCore.removeDocxCommentRelationships(xml) == xml else {
                        return .failure(.verificationFailed)
                    }
                }
                guard let typesRel = actualPath("[Content_Types].xml"),
                      let types = verifyText(typesRel),
                      OfficeCleanupCore.removeDocxCommentContentTypes(types) == types else {
                    return .failure(.verificationFailed)
                }
            }
            if options.revisionsMode != nil {
                guard let docRel = actualPath("word/document.xml"),
                      let docXML = verifyText(docRel) else {
                    return .failure(.verificationFailed)
                }
                let revisions = DocxRevisionCore.parseRevisions(docXML)
                guard !revisions.contains(where: \.isSimple),
                      revisions.filter({ !$0.isSimple }).count == preview.complexRevisionCount else {
                    return .failure(.verificationFailed)
                }
            }
        } else if archive.kind == "pptx", options.removeComments {
            if readBackKeys.contains(where: {
                OfficeCleanupCore.isPPTXLegacyCommentPart($0)
                    || OfficeCleanupCore.isPPTXCommentAuthorsPart($0)
                    || OfficeCleanupCore.isPPTXCommentRelsPart($0)
            }) { return .failure(.verificationFailed) }
            for rel in readBackKeys where rel.lowercased().hasSuffix(".rels") {
                guard let xml = verifyText(rel),
                      OfficeCleanupCore.removePPTXCommentRelationships(xml) == xml else {
                    return .failure(.verificationFailed)
                }
            }
            guard let typesRel = actualPath("[Content_Types].xml"),
                  let types = verifyText(typesRel),
                  OfficeCleanupCore.removePPTXCommentContentTypes(types) == types else {
                return .failure(.verificationFailed)
            }
        }
        if options.removeMacros {
            if !OfficeCleanupCore.macroParts(kind: archive.kind, presentParts: readBackKeys).isEmpty {
                return .failure(.verificationFailed)
            }
            for rel in readBackKeys where rel.lowercased().hasSuffix(".rels") {
                guard let xml = verifyText(rel),
                      OfficeCleanupCore.removeMacroRelationships(xml) == xml else {
                    return .failure(.verificationFailed)
                }
            }
            guard let typesRel = actualPath("[Content_Types].xml"),
                  let types = verifyText(typesRel),
                  OfficeCleanupCore.removeMacroContentTypes(types, kind: archive.kind) == types else {
                return .failure(.verificationFailed)
            }
        }

        // 4) 安装（已有输出需 overwrite，replaceItemAt 原子替换）。
        do {
            if fm.fileExists(atPath: outputURL.path) {
                _ = try fm.replaceItemAt(outputURL, withItemAt: tempZip)
            } else {
                try fm.moveItem(at: tempZip, to: outputURL)
            }
        } catch {
            return .failure(.writeFailed)
        }
        guard let outputData = try? Data(contentsOf: outputURL) else {
            return .failure(.writeFailed)
        }
        return .success(ApplyReceipt(
            source: archive.url.path, output: outputURL.path, kind: archive.kind,
            removed: counts, bytes: outputData.count, sha256: sha256Data(outputData),
            warnings: warnings))
    }

    static func preview(path: String) async -> Result<PreviewInfo, OfficeCleanupCore.Failure> {
        await Task.detached(priority: .userInitiated) {
            previewSync(path)
        }.value
    }

    static func apply(path: String, output: String, options: OfficeCleanupCore.Options,
                      overwrite: Bool) async -> Result<ApplyReceipt, OfficeCleanupCore.Failure> {
        await Task.detached(priority: .userInitiated) {
            applySync(path: path, output: output, options: options, overwrite: overwrite)
        }.value
    }

    static func failurePayload(_ error: OfficeCleanupCore.Failure) -> [String: Any] {
        ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)",
         "message": message(for: error)]
    }
}
