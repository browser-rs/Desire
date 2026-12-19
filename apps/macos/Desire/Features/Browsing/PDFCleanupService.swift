import CoreGraphics
import Foundation
import PDFKit

/// PDF 文档属性/批注/附件清理副本服务（v0.9.43 O-16）。
///
/// 源 `.pdf` 永远只读：预览只计数；apply 用 PDFKit 逐页重写成新 `PDFDocument`
/// （清 Info/XMP/附件/非 Widget 批注/可选 Widget 与大纲），去掉 Quartz 自动写入的
/// 临时 Info 引用，按需把未选清理的 XMP/附件以增量更新 graft 回输出；临时文件写在
/// 输出目录，回读校验（计数/页框/旋转/文本量/原始哨兵）通过后才安装。
/// 失败清理临时文件，覆盖已有输出时先备份、失败恢复。不记录/不返回任何元数据值、
/// 正文、附件名/内容或批注内容。
@MainActor
enum PDFCleanupService {
    struct PreviewInfo: Sendable {
        var path: String
        var preview: PDFCleanupCore.Preview
    }

    struct Receipt: Sendable {
        var path: String
        var bytes: Int
        var pageCount: Int
        var options: PDFCleanupCore.Options
        var removedMetadataKeys: Int
        var removedAnnotations: Int
        var removedWidgets: Int
        var removedAttachments: Int
        var removedOutline: Int
        var verification: PDFCleanupCore.Verification

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "path": path,
                "output": path,
                "bytes": bytes,
                "pageCount": pageCount,
                "options": options.bridgeJSON,
                "removed": [
                    "metadataKeys": removedMetadataKeys,
                    "annotations": removedAnnotations,
                    "widgets": removedWidgets,
                    "attachments": removedAttachments,
                    "outline": removedOutline,
                ],
                "verification": PDFCleanupCore.verifyBridgeJSON(verification),
                "sourceUnchanged": true,
            ]
        }
    }

    private nonisolated struct EmbeddedAttachment: Sendable {
        var name: String
        var description: String?
        var content: Data
    }

    private nonisolated struct SensitiveTokens: Sendable {
        var metadata: [String] = []
        var annotations: [String] = []
        var widgets: [String] = []
        var attachments: [String] = []
        var outline: [String] = []
    }

    private nonisolated struct ScanOutcome: Sendable {
        var counts: PDFCleanupCore.Counts
        var textLength: Int
        var tokens: SensitiveTokens
        var attachments: [EmbeddedAttachment]
        var xmpPacket: Data?
    }

    private nonisolated static let maxTokenCount = 60
    private nonisolated static let maxAttachmentBytes = 32 * 1024 * 1024
    private nonisolated static let maxAttachmentItems = 100
    private nonisolated static let maxXMPScanBytes = 512 * 1024

    // MARK: - 文案 / 错误

    static func message(for error: PDFCleanupCore.Failure) -> String {
        switch error {
        case .invalidInput: return String(localized: "Invalid cleanup input.")
        case .notFound: return String(localized: "The document was not found.")
        case .notPDF: return String(localized: "The file is not a PDF.")
        case .invalidPDF: return String(localized: "The PDF could not be opened.")
        case .encryptedInput: return String(localized: "Encrypted PDFs cannot be cleaned safely.")
        case .lockedInput:
            return String(localized: "Password-protected PDFs cannot be cleaned. Unlock a copy first.")
        case .sourceEqualsOutput:
            return String(localized: "The output must be a different file from the source PDF.")
        case .outputExists: return String(localized: "The output file already exists.")
        case .scanLimited:
            return String(localized: "The PDF exceeds cleanup scan limits (300 pages / 5,000 annotations / 200 fields).")
        case .writeFailed: return String(localized: "Could not write the cleaned copy.")
        case .verifyFailed: return String(localized: "Cleaned copy verification failed.")
        }
    }

    static func failurePayload(_ error: PDFCleanupCore.Failure) -> [String: Any] {
        [
            "ok": false,
            "code": error.rawValue,
            "error": "Error: \(error.rawValue)",
            "message": message(for: error),
        ]
    }

    // MARK: - 路径守卫

    private nonisolated static func normalizedPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else { return nil }
        return URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
            .standardizedFileURL.path
    }

    private nonisolated static func isSymlink(_ path: String) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil
    }

    private nonisolated static func sourceURL(_ raw: String)
        -> Result<URL, PDFCleanupCore.Failure> {
        guard let path = normalizedPath(raw) else { return .failure(.invalidInput) }
        let url = URL(fileURLWithPath: path)
        let fm = FileManager.default
        if isSymlink(path) { return .failure(.invalidInput) }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
            return .failure(.notFound)
        }
        if (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == false {
            return .failure(.notFound)
        }
        guard url.pathExtension.lowercased() == "pdf" else { return .failure(.notPDF) }
        return .success(url)
    }

    private nonisolated static func outputURL(source: URL, raw: String, overwrite: Bool)
        -> Result<URL, PDFCleanupCore.Failure> {
        guard let path = normalizedPath(raw) else { return .failure(.invalidInput) }
        let url = URL(fileURLWithPath: path)
        guard url.pathExtension.lowercased() == "pdf" else { return .failure(.invalidInput) }
        let fm = FileManager.default
        let parent = url.deletingLastPathComponent()
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &isDir), isDir.boolValue else {
            return .failure(.invalidInput)
        }
        if isSymlink(parent.path) && parent.path != "/tmp" && parent.path != "/var" {
            return .failure(.invalidInput)
        }
        let outputIsSymlink = isSymlink(path)
        let exists = fm.fileExists(atPath: path)
        if exists && !outputIsSymlink {
            var outIsDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &outIsDir), outIsDir.boolValue {
                return .failure(.invalidInput)
            }
        }
        let sourceResolved = source.resolvingSymlinksInPath().standardizedFileURL.path
        let parentResolved = parent.resolvingSymlinksInPath().standardizedFileURL
        let outputResolved = parentResolved
            .appendingPathComponent(url.lastPathComponent).standardizedFileURL.path
        if outputResolved == sourceResolved {
            return .failure(.sourceEqualsOutput)
        }
        switch PDFCleanupCore.validatePaths(
            source: source.path, output: url.path, overwrite: overwrite,
            sourceIsSymlink: false, outputExists: exists || outputIsSymlink,
            outputIsSymlink: outputIsSymlink, parentExists: true) {
        case .failure(let error): return .failure(error)
        case .success: break
        }
        return .success(url)
    }

    // MARK: - 扫描

    private nonisolated static func appendToken(_ raw: String, to tokens: inout [String]) {
        guard tokens.count < maxTokenCount else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.utf8.count >= 4, trimmed.utf8.count <= 300 else { return }
        if !tokens.contains(trimmed) { tokens.append(trimmed) }
    }

    private nonisolated static func metadataStrings(_ value: Any) -> [String] {
        if let string = value as? String { return [string] }
        if let strings = value as? [String] { return strings }
        if let array = value as? [Any] { return array.compactMap { $0 as? String } }
        if let data = value as? Data, let string = String(data: data, encoding: .utf8) {
            return [string]
        }
        return []
    }

    private nonisolated static func pdfText(_ string: CGPDFStringRef) -> String? {
        if let copied = CGPDFStringCopyTextString(string) { return copied as String }
        let length = CGPDFStringGetLength(string)
        guard length > 0, let pointer = CGPDFStringGetBytePtr(string) else { return nil }
        let data = Data(bytes: pointer, count: length)
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
    }

    private nonisolated static func pdfArrayString(_ array: CGPDFArrayRef, at index: Int) -> String? {
        var string: CGPDFStringRef?
        guard CGPDFArrayGetString(array, index, &string), let string else { return nil }
        return pdfText(string)
    }

    private nonisolated static func embeddedFiles(url: URL, collectContent: Bool)
        -> (count: Int?, attachments: [EmbeddedAttachment], tokens: [String]) {
        guard let document = CGPDFDocument(url as CFURL), let catalog = document.catalog else {
            return (nil, [], [])
        }
        var names: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(catalog, "Names", &names), let names else {
            return (0, [], [])
        }
        var embedded: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(names, "EmbeddedFiles", &embedded), let embedded else {
            return (0, [], [])
        }
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(embedded, "Names", &array), let array else {
            return (0, [], [])
        }
        let count = CGPDFArrayGetCount(array) / 2
        guard collectContent else { return (count, [], []) }
        var attachments: [EmbeddedAttachment] = []
        var tokens: [String] = []
        let itemLimit = min(count, maxAttachmentItems)
        for index in 0..<itemLimit {
            let name = pdfArrayString(array, at: index * 2) ?? "attachment-\(index + 1)"
            appendToken(name, to: &tokens)
            var description: String?
            var content = Data()
            var specification: CGPDFDictionaryRef?
            if CGPDFArrayGetDictionary(array, index * 2 + 1, &specification),
               let specification {
                for key in ["F", "UF", "Desc"] {
                    var string: CGPDFStringRef?
                    if CGPDFDictionaryGetString(specification, key, &string),
                       let string, let text = pdfText(string) {
                        if key == "Desc" { description = text }
                        appendToken(text, to: &tokens)
                    }
                }
                var fileDict: CGPDFDictionaryRef?
                if CGPDFDictionaryGetDictionary(specification, "EF", &fileDict), let fileDict {
                    var stream: CGPDFStreamRef?
                    if CGPDFDictionaryGetStream(fileDict, "F", &stream), let stream {
                        var format = CGPDFDataFormat.raw
                        if let copied = CGPDFStreamCopyData(stream, &format) {
                            let data = copied as Data
                            if data.count <= maxAttachmentBytes {
                                content = data
                            } else {
                                content = Data(data.prefix(maxAttachmentBytes))
                            }
                            extractPrintableTokens(from: content, to: &tokens)
                        }
                    }
                }
            }
            attachments.append(EmbeddedAttachment(
                name: name, description: description, content: content))
        }
        return (count, attachments, tokens)
    }

    private nonisolated static func extractPrintableTokens(from data: Data,
                                                           to tokens: inout [String]) {
        var run: [UInt8] = []
        for byte in data.prefix(256 * 1024) {
            if byte >= 32 && byte < 127 {
                run.append(byte)
            } else {
                if run.count >= 6, let text = String(bytes: run, encoding: .ascii) {
                    appendToken(text, to: &tokens)
                }
                run.removeAll(keepingCapacity: true)
            }
        }
        if run.count >= 6, let text = String(bytes: run, encoding: .ascii) {
            appendToken(text, to: &tokens)
        }
    }

    private struct XMPInfo {
        var valueBytes: Int
        var tokens: [String]
        var packet: Data?
    }

    private nonisolated static func xmpInfo(in data: Data) -> XMPInfo? {
        guard let start = data.range(of: Data("<x:xmpmeta".utf8)) else { return nil }
        let limit = data.index(start.lowerBound, offsetBy: maxXMPScanBytes,
                               limitedBy: data.endIndex) ?? data.endIndex
        let slice = data.subdata(in: start.lowerBound..<limit)
        guard let text = String(data: slice, encoding: .isoLatin1) else { return nil }
        var packet = slice
        if let end = slice.range(of: Data("</x:xmpmeta>".utf8)) {
            packet = slice.subdata(in: slice.startIndex..<end.upperBound)
        }
        guard let regex = try? NSRegularExpression(pattern: ">([^<>]+)<") else {
            return XMPInfo(valueBytes: 0, tokens: [], packet: packet)
        }
        let ns = text as NSString
        var bytes = 0
        var tokens: [String] = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let raw = ns.substring(with: match.range(at: 1))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { continue }
            bytes += raw.utf8.count
            appendToken(raw, to: &tokens)
        }
        return XMPInfo(valueBytes: bytes, tokens: tokens, packet: packet)
    }

    private nonisolated static func appendOutlineTokens(_ node: PDFOutline,
                                                        to tokens: inout [String]) {
        guard tokens.count < maxTokenCount else { return }
        for index in 0..<node.numberOfChildren {
            guard let child = node.child(at: index) else { continue }
            if let label = child.label { appendToken(label, to: &tokens) }
            appendOutlineTokens(child, to: &tokens)
        }
    }

    private nonisolated static func normalizedTextLength(_ text: String?) -> Int {
        guard let text, !text.isEmpty else { return 0 }
        var count = 0
        var pendingSpace = false
        var started = false
        for scalar in text.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                if started { pendingSpace = true }
            } else {
                if pendingSpace {
                    count += 1
                    pendingSpace = false
                }
                count += 1
                started = true
            }
        }
        return count
    }

    private nonisolated static func scanSync(url: URL, collectSensitive: Bool)
        -> Result<ScanOutcome, PDFCleanupCore.Failure> {
        guard let document = PDFDocument(url: url) else { return .failure(.invalidPDF) }
        if document.isLocked { return .failure(.lockedInput) }
        if document.isEncrypted { return .failure(.encryptedInput) }
        let pageCount = document.pageCount
        guard pageCount > 0 else { return .failure(.invalidPDF) }

        let scanPages = min(pageCount, PDFCleanupCore.maxScanPages)
        var scanLimited = scanPages < pageCount
        var annotationCounts: [String: Int] = [:]
        var fieldCounts: [String: Int] = [:]
        var widgetCount = 0
        var annotationTotal = 0
        var fieldTotal = 0
        var textLength = 0
        var pageBoxes: [String] = []
        var rotations: [Int] = []
        var tokens = SensitiveTokens()

        var metadataKeyNames: [String] = []
        var metadataValueBytes = 0
        let attributes = document.documentAttributes ?? [:]
        let standardKeys: [(String, String)] = [
            ("Title", "Title"), ("Author", "Author"), ("Subject", "Subject"),
            ("Keywords", "Keywords"), ("Creator", "Creator"), ("Producer", "Producer"),
            ("CreationDate", "CreationDate"), ("ModDate", "ModDate"),
        ]
        for (rawKey, canonical) in standardKeys {
            guard let value = attributes[PDFDocumentAttribute(rawValue: rawKey)] else { continue }
            metadataKeyNames.append(canonical)
            for string in metadataStrings(value) {
                metadataValueBytes += string.utf8.count
                if collectSensitive { appendToken(string, to: &tokens.metadata) }
            }
        }

        let rawData = (try? Data(contentsOf: url, options: .mappedIfSafe)) ?? Data()
        var xmpPacket: Data?
        if let xmp = xmpInfo(in: rawData) {
            metadataValueBytes += xmp.valueBytes
            if collectSensitive {
                for token in xmp.tokens { appendToken(token, to: &tokens.metadata) }
                xmpPacket = xmp.packet
            }
        }

        let embedded = embeddedFiles(url: url, collectContent: collectSensitive)
        if collectSensitive {
            for token in embedded.tokens { appendToken(token, to: &tokens.attachments) }
        }

        if scanPages > 0 {
            pages: for index in 0..<scanPages {
                guard let page = document.page(at: index) else { continue }
                let box = page.bounds(for: .mediaBox)
                let width = (box.width * 100).rounded() / 100
                let height = (box.height * 100).rounded() / 100
                pageBoxes.append("\(width)x\(height)")
                let rotation = ((page.rotation % 360) + 360) % 360
                rotations.append(rotation)
                textLength += normalizedTextLength(page.string)
                for annotation in page.annotations {
                    let type = annotation.type ?? "Unknown"
                    if type == "Widget" {
                        widgetCount += 1
                        if fieldTotal >= PDFCleanupCore.maxFields {
                            scanLimited = true
                        } else {
                            fieldTotal += 1
                            let kind = PDFFormFieldCore.classify(
                                fieldType: annotation.widgetFieldType.rawValue,
                                controlType: annotation.widgetControlType.rawValue)
                            fieldCounts[kind.rawValue, default: 0] += 1
                        }
                        if collectSensitive {
                            if let value = annotation.widgetStringValue {
                                appendToken(value, to: &tokens.widgets)
                            }
                            if let name = annotation.fieldName {
                                appendToken(name, to: &tokens.widgets)
                            }
                        }
                    } else {
                        if annotationTotal >= PDFCleanupCore.maxAnnotations {
                            scanLimited = true
                            break pages
                        }
                        annotationTotal += 1
                        annotationCounts[type, default: 0] += 1
                        if collectSensitive {
                            if let contents = annotation.contents {
                                appendToken(contents, to: &tokens.annotations)
                            }
                            if let action = annotation.action as? PDFActionURL,
                               let urlString = action.url?.absoluteString {
                                appendToken(urlString, to: &tokens.annotations)
                            }
                        }
                    }
                }
                if scanLimited && annotationTotal >= PDFCleanupCore.maxAnnotations { break pages }
            }
        }

        let hasOutline = document.outlineRoot != nil
        if collectSensitive, let root = document.outlineRoot {
            appendOutlineTokens(root, to: &tokens.outline)
        }
        let hasSignature = (fieldCounts["signature"] ?? 0) > 0
        let counts = PDFCleanupCore.Counts(
            pageCount: pageCount,
            scannedPages: scanPages,
            annotationCounts: annotationCounts,
            widgetCount: widgetCount,
            fieldCounts: fieldCounts,
            attachmentCount: embedded.count,
            metadataKeyNames: metadataKeyNames,
            metadataValueBytes: metadataValueBytes,
            hasOutline: hasOutline,
            hasSignatureFields: hasSignature,
            scanLimited: scanLimited,
            pageBoxes: pageBoxes,
            rotations: rotations)
        return .success(ScanOutcome(
            counts: counts, textLength: textLength, tokens: tokens,
            attachments: embedded.attachments, xmpPacket: xmpPacket))
    }

    // MARK: - 重写 / 保留项 graft

    private nonisolated static func copyOutline(from source: PDFDocument, to target: PDFDocument) {
        guard let sourceRoot = source.outlineRoot else { return }
        let newRoot = PDFOutline()
        func copyChildren(_ src: PDFOutline, _ dst: PDFOutline) {
            for index in 0..<src.numberOfChildren {
                guard let child = src.child(at: index) else { continue }
                let item = PDFOutline()
                item.label = child.label
                if let destination = child.destination, let page = destination.page {
                    item.destination = PDFDestination(page: page, at: destination.point)
                } else if let action = child.action {
                    if let urlAction = action as? PDFActionURL, let url = urlAction.url {
                        item.action = PDFActionURL(url: url)
                    } else if let goTo = action as? PDFActionGoTo {
                        let destination = goTo.destination
                        if let page = destination.page {
                            item.destination = PDFDestination(page: page, at: destination.point)
                        }
                    }
                }
                item.isOpen = child.isOpen
                dst.insertChild(item, at: index)
                copyChildren(child, item)
            }
        }
        copyChildren(sourceRoot, newRoot)
        target.outlineRoot = newRoot
    }

    private nonisolated static func rewrite(source: URL, to destination: URL,
                                            options: PDFCleanupCore.Options) -> Bool {
        guard let document = PDFDocument(url: source), document.pageCount > 0 else { return false }
        let sourceAttributes = document.documentAttributes
        let out = PDFDocument()
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { return false }
            for annotation in page.annotations {
                let isWidget = annotation.type == "Widget"
                if isWidget {
                    if options.removeFormFields { page.removeAnnotation(annotation) }
                } else if options.removeAnnotations {
                    page.removeAnnotation(annotation)
                }
            }
            out.insert(page, at: out.pageCount)
        }
        if options.removeMetadata {
            out.documentAttributes = [:]
        } else if let sourceAttributes {
            out.documentAttributes = sourceAttributes
        }
        if options.removeOutline {
            out.outlineRoot = nil
        } else {
            copyOutline(from: document, to: out)
        }
        guard out.pageCount > 0, out.write(to: destination) else { return false }
        return true
    }

    /// Quartz PDFContext 总会写一个 Info 字典（Producer/CreationDate/ModDate）。
    /// 清元数据时从文件尾 trailer 里把 `/Info N 0 R` 引用抹掉（与 xref 偏移无关），
    /// 这样重新打开时 documentAttributes 为空；正文/页结构不动。
    private nonisolated static func stripInfoReference(at url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url) else { return false }
        let bytes = [UInt8](data)
        guard let trailer = lastIndex(of: Array("trailer".utf8), in: bytes) else { return true }
        let tail = Array(bytes[trailer...])
        guard let text = String(bytes: tail, encoding: .isoLatin1) else { return false }
        guard let regex = try? NSRegularExpression(pattern: "/Info\\s+\\d+\\s+0\\s+R") else {
            return false
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(
            in: text, range: NSRange(location: 0, length: ns.length)) else { return true }
        var output = bytes
        let start = trailer + match.range.location
        let length = match.range.length
        guard start >= 0, start + length <= output.count else { return false }
        for offset in 0..<length { output[start + offset] = 0x20 }
        return (try? Data(output).write(to: url, options: .atomic)) != nil
    }

    private nonisolated static func findBytes(_ needle: [UInt8], in haystack: [UInt8],
                                              from start: Int = 0) -> Int? {
        guard !needle.isEmpty, haystack.count >= needle.count else { return nil }
        let last = haystack.count - needle.count
        var index = max(0, start)
        while index <= last {
            if haystack[index] == needle[0] {
                var matched = true
                var offset = 1
                while offset < needle.count {
                    if haystack[index + offset] != needle[offset] {
                        matched = false
                        break
                    }
                    offset += 1
                }
                if matched { return index }
            }
            index += 1
        }
        return nil
    }

    private nonisolated static func lastIndex(of needle: [UInt8], in haystack: [UInt8]) -> Int? {
        guard !needle.isEmpty, haystack.count >= needle.count else { return nil }
        var index = haystack.count - needle.count
        while index >= 0 {
            var matched = true
            var offset = 0
            while offset < needle.count {
                if haystack[index + offset] != needle[offset] {
                    matched = false
                    break
                }
                offset += 1
            }
            if matched { return index }
            index -= 1
        }
        return nil
    }

    private nonisolated static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(
            in: text, range: NSRange(location: 0, length: ns.length)),
            match.numberOfRanges > 1, match.range(at: 1).location != NSNotFound else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }

    private nonisolated static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(
            in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: match.range)
    }

    private nonisolated static func escapePDFLiteral(_ raw: String) -> String {
        var out = ""
        for scalar in raw.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "(": out += "\\("
            case ")": out += "\\)"
            case "\r": out += "\\r"
            case "\n": out += "\\n"
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// 把未选清理的 XMP 与嵌入附件用 PDF 增量更新 graft 回新文档
    /// （PDFKit 没有写 EmbeddedFiles 的公开 API；新文档已无这些 catalog 项）。
    private nonisolated static func graftPreserved(xmp: Data?, attachments: [EmbeddedAttachment],
                                                   into target: URL) -> Bool {
        guard xmp != nil || !attachments.isEmpty else { return true }
        guard let data = try? Data(contentsOf: target) else { return false }
        var bytes = [UInt8](data)
        guard let trailer = lastIndex(of: Array("trailer".utf8), in: bytes) else { return false }
        let tailBytes = Array(bytes[trailer...])
        guard let tail = String(bytes: tailBytes, encoding: .isoLatin1),
              let rootString = firstCapture("/Root\\s+(\\d+)\\s+0\\s+R", in: tail),
              let root = Int(rootString),
              let sizeString = firstCapture("/Size\\s+(\\d+)", in: tail),
              let oldSize = Int(sizeString),
              let prevString = firstCapture("startxref\\s+(\\d+)", in: tail),
              let prevXref = Int(prevString) else {
            return false
        }
        let infoReference = firstMatch("/Info\\s+\\d+\\s+0\\s+R", in: tail)
        let idReference = firstMatch("/ID\\s*\\[[^\\]]*\\]", in: tail)

        let markerWithNewline = Array("\n\(root) 0 obj\n".utf8)
        let markerBare = Array("\(root) 0 obj\n".utf8)
        var dictStart: Int?
        if let found = findBytes(markerWithNewline, in: bytes) {
            dictStart = found + markerWithNewline.count
        } else if let found = findBytes(markerBare, in: bytes) {
            dictStart = found + markerBare.count
        }
        guard let dictStart,
              let endMarker = findBytes(Array("\nendobj".utf8), in: bytes, from: dictStart) else {
            return false
        }
        var catalogLength = endMarker - dictStart
        while catalogLength > 0 {
            let byte = bytes[dictStart + catalogLength - 1]
            if byte == 10 || byte == 13 || byte == 32 || byte == 9 {
                catalogLength -= 1
            } else {
                break
            }
        }
        guard catalogLength >= 4,
              bytes[dictStart + catalogLength - 1] == 62,
              bytes[dictStart + catalogLength - 2] == 62 else {
            return false
        }
        let catalogBody = Array(bytes[dictStart..<(dictStart + catalogLength - 2)])

        var nextObject = oldSize
        var newObjects: [(number: Int, body: [UInt8])] = []
        var catalogAdditions: [UInt8] = []

        if let xmp, !xmp.isEmpty {
            let number = nextObject
            nextObject += 1
            var body = Array("<< /Type /Metadata /Subtype /XML /Length \(xmp.count) >>\nstream\n".utf8)
            body += [UInt8](xmp)
            body += Array("\nendstream".utf8)
            newObjects.append((number: number, body: body))
            catalogAdditions += Array(" /Metadata \(number) 0 R".utf8)
        }

        if !attachments.isEmpty {
            var nameEntries: [UInt8] = []
            for attachment in attachments {
                let fileSpecNumber = nextObject
                let streamNumber = nextObject + 1
                nextObject += 2
                let escapedName = escapePDFLiteral(attachment.name)
                var spec = "<< /Type /Filespec /F (\(escapedName)) /UF (\(escapedName))"
                spec += " /EF << /F \(streamNumber) 0 R >>"
                if let description = attachment.description, !description.isEmpty {
                    spec += " /Desc (\(escapePDFLiteral(description)))"
                }
                spec += " >>"
                newObjects.append((number: fileSpecNumber, body: Array(spec.utf8)))
                var streamBody = Array("<< /Type /EmbeddedFile /Length \(attachment.content.count) >>\nstream\n".utf8)
                streamBody += [UInt8](attachment.content)
                streamBody += Array("\nendstream".utf8)
                newObjects.append((number: streamNumber, body: streamBody))
                nameEntries += Array("(\(escapedName)) \(fileSpecNumber) 0 R ".utf8)
            }
            catalogAdditions += Array(" /Names << /EmbeddedFiles << /Names [ ".utf8)
            catalogAdditions += nameEntries
            catalogAdditions += Array("] >> >>".utf8)
        }
        guard !newObjects.isEmpty else { return true }

        if bytes.last != 10 { bytes.append(10) }
        let rootOffset = bytes.count
        bytes += Array("\(root) 0 obj\n".utf8)
        bytes += catalogBody
        bytes += catalogAdditions
        bytes += Array("\n>>\nendobj\n".utf8)

        var newOffsets: [Int] = []
        for object in newObjects {
            newOffsets.append(bytes.count)
            bytes += Array("\(object.number) 0 obj\n".utf8)
            bytes += object.body
            bytes += Array("\nendobj\n".utf8)
        }

        let xrefOffset = bytes.count
        var xrefSection = Array("xref\n".utf8)
        xrefSection += Array("\(root) 1\n".utf8)
        xrefSection += Array(String(format: "%010lld 00000 n \n", Int64(rootOffset)).utf8)
        xrefSection += Array("\(oldSize) \(newObjects.count)\n".utf8)
        for offset in newOffsets {
            xrefSection += Array(String(format: "%010lld 00000 n \n", Int64(offset)).utf8)
        }
        bytes += xrefSection

        var trailerLine = "trailer\n<< /Size \(nextObject) /Root \(root) 0 R /Prev \(prevXref)"
        if let infoReference { trailerLine += " " + infoReference }
        if let idReference { trailerLine += " " + idReference }
        trailerLine += " >>\nstartxref\n\(xrefOffset)\n%%EOF\n"
        bytes += Array(trailerLine.utf8)
        return (try? Data(bytes).write(to: target, options: .atomic)) != nil
    }

    // MARK: - 原始输出哨兵扫描

    private nonisolated static func rawOutputContainsSensitiveToken(
        url: URL, tokens: SensitiveTokens, options: PDFCleanupCore.Options) -> Bool {
        var selected: [String] = []
        if options.removeMetadata { selected += tokens.metadata }
        if options.removeAnnotations { selected += tokens.annotations }
        if options.removeFormFields { selected += tokens.widgets }
        if options.removeAttachments { selected += tokens.attachments }
        if options.removeOutline { selected += tokens.outline }
        guard !selected.isEmpty,
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return false
        }
        var seen = Set<String>()
        var checked = 0
        for token in selected {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.utf8.count >= 4, trimmed.utf8.count <= 300,
                  seen.insert(trimmed).inserted else { continue }
            checked += 1
            if checked > 120 { break }
            if data.range(of: Data(trimmed.utf8)) != nil { return true }
        }
        return false
    }

    // MARK: - 预览 / 应用

    private nonisolated static func previewSync(_ raw: String)
        -> Result<PreviewInfo, PDFCleanupCore.Failure> {
        let source: URL
        switch sourceURL(raw) {
        case .failure(let error): return .failure(error)
        case .success(let url): source = url
        }
        let outcome: ScanOutcome
        switch scanSync(url: source, collectSensitive: false) {
        case .failure(let error): return .failure(error)
        case .success(let scan): outcome = scan
        }
        let preview = PDFCleanupCore.preview(
            counts: outcome.counts, options: PDFCleanupCore.Options())
        return .success(PreviewInfo(path: source.path, preview: preview))
    }

    private nonisolated static func applySync(
        path: String, output: String, options: PDFCleanupCore.Options, overwrite: Bool)
        -> Result<Receipt, PDFCleanupCore.Failure> {
        let opts = PDFCleanupCore.normalizeOptions(options)
        let source: URL
        switch sourceURL(path) {
        case .failure(let error): return .failure(error)
        case .success(let url): source = url
        }
        let target: URL
        switch outputURL(source: source, raw: output, overwrite: overwrite) {
        case .failure(let error): return .failure(error)
        case .success(let url): target = url
        }
        let input: ScanOutcome
        switch scanSync(url: source, collectSensitive: true) {
        case .failure(let error): return .failure(error)
        case .success(let scan): input = scan
        }
        if input.counts.scanLimited { return .failure(.scanLimited) }
        if !opts.removeAttachments, let count = input.counts.attachmentCount,
           count > input.attachments.count {
            return .failure(.writeFailed)
        }

        let fm = FileManager.default
        let parent = target.deletingLastPathComponent()
        let temp = parent.appendingPathComponent(
            ".\(target.lastPathComponent).tmp-\(UUID().uuidString).pdf")
        defer {
            if fm.fileExists(atPath: temp.path) { try? fm.removeItem(at: temp) }
        }

        guard rewrite(source: source, to: temp, options: opts) else {
            return .failure(.writeFailed)
        }
        if opts.removeMetadata {
            guard stripInfoReference(at: temp) else { return .failure(.writeFailed) }
        }
        if !opts.removeMetadata || !opts.removeAttachments {
            let xmp = opts.removeMetadata ? nil : input.xmpPacket
            let attachments = opts.removeAttachments ? [] : input.attachments
            if xmp != nil || !attachments.isEmpty {
                guard graftPreserved(xmp: xmp, attachments: attachments, into: temp) else {
                    return .failure(.writeFailed)
                }
            }
        }

        let outputScan: ScanOutcome
        switch scanSync(url: temp, collectSensitive: false) {
        case .failure: return .failure(.verifyFailed)
        case .success(let scan): outputScan = scan
        }
        let verification = PDFCleanupCore.verify(
            input: input.counts, output: outputScan.counts, options: opts,
            textLengthInput: input.textLength, textLengthOutput: outputScan.textLength)
        guard verification.ok else { return .failure(.verifyFailed) }
        guard !rawOutputContainsSensitiveToken(url: temp, tokens: input.tokens, options: opts) else {
            return .failure(.verifyFailed)
        }

        // Install: re-check guards, back up existing output, move temp in, restore on failure.
        if isSymlink(target.path) { return .failure(.invalidInput) }
        let existsNow = fm.fileExists(atPath: target.path)
        if existsNow {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: target.path, isDirectory: &isDir), isDir.boolValue {
                return .failure(.invalidInput)
            }
            if !overwrite { return .failure(.outputExists) }
        }
        var backup: URL?
        if existsNow {
            let backupURL = parent.appendingPathComponent(
                ".\(target.lastPathComponent).bak-\(UUID().uuidString)")
            do {
                try fm.moveItem(at: target, to: backupURL)
                backup = backupURL
            } catch {
                return .failure(.writeFailed)
            }
        }
        do {
            try fm.moveItem(at: temp, to: target)
        } catch {
            if let backup { try? fm.moveItem(at: backup, to: target) }
            return .failure(.writeFailed)
        }
        if let backup { try? fm.removeItem(at: backup) }

        let bytes = (try? fm.attributesOfItem(atPath: target.path)[.size] as? Int) ?? 0
        let removedMetadataKeys = opts.removeMetadata ? input.counts.metadataKeyNames.count : 0
        let removedAnnotations = opts.removeAnnotations
            ? input.counts.annotationCounts.values.reduce(0, +) : 0
        let removedWidgets = opts.removeFormFields ? input.counts.widgetCount : 0
        let removedAttachments = opts.removeAttachments
            ? (input.counts.attachmentCount ?? 0) : 0
        let removedOutline = (opts.removeOutline && input.counts.hasOutline) ? 1 : 0
        return .success(Receipt(
            path: target.path, bytes: bytes, pageCount: outputScan.counts.pageCount,
            options: opts, removedMetadataKeys: removedMetadataKeys,
            removedAnnotations: removedAnnotations, removedWidgets: removedWidgets,
            removedAttachments: removedAttachments, removedOutline: removedOutline,
            verification: verification))
    }

    static func preview(path raw: String) async -> [String: Any] {
        let outcome = await Task.detached(priority: .userInitiated) {
            previewSync(raw)
        }.value
        switch outcome {
        case .failure(let error):
            return failurePayload(error)
        case .success(let info):
            var payload = PDFCleanupCore.previewBridgeJSON(info.preview)
            payload["path"] = info.path
            return payload
        }
    }

    static func apply(path: String, output: String, options: PDFCleanupCore.Options,
                      overwrite: Bool, now: Date = Date()) async -> [String: Any] {
        _ = now
        let outcome = await Task.detached(priority: .userInitiated) {
            applySync(path: path, output: output, options: options, overwrite: overwrite)
        }.value
        switch outcome {
        case .failure(let error):
            return failurePayload(error)
        case .success(let receipt):
            return receipt.bridgeJSON
        }
    }
}
