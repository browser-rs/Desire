import Foundation

/// 办公文档属性预览与脱敏副本服务（v0.9.41 O-14）。
///
/// 只处理 docx/pptx/xlsx 的 docProps core/app/custom 与必要的 rels/Content_Types；
/// 不修改正文/批注/修订/宏，源文件只读，输出必须是新文件（不覆盖源/.bak/历史）。
@MainActor
enum OfficeMetadataService {
    struct Inspection: Equatable, Sendable {
        var path: String
        var kind: String
        var snapshot: OfficeMetadataCore.Snapshot
        var sizeBytes: Int
        var entryCount: Int
    }

    private static func failure(_ error: OfficeMetadataCore.Error,
                                _ message: String? = nil) -> [String: Any] {
        var out: [String: Any] = ["ok": false, "code": error.rawValue,
                                  "error": "Error: \(error.rawValue)"]
        if let message { out["message"] = message }
        return out
    }

    static func message(for error: OfficeMetadataCore.Error) -> String {
        switch error {
        case .invalidInput: return String(localized: "Invalid document metadata input.")
        case .notFound: return String(localized: "The document was not found.")
        case .unsupportedType: return String(localized: "Only .docx, .pptx and .xlsx documents are supported.")
        case .encryptedOrLegacy: return String(localized: "Legacy or encrypted Office files are not supported.")
        case .invalidPackage: return String(localized: "The Office package is invalid or unreadable.")
        case .metadataTooLarge: return String(localized: "A document metadata part is larger than 256 KB.")
        case .invalidOutput: return String(localized: "The output path is invalid or not allowed.")
        case .outputExists: return String(localized: "The output file already exists.")
        case .writeFailed: return String(localized: "Could not write the sanitized copy.")
        case .verificationFailed: return String(localized: "Sanitized copy verification failed.")
        }
    }

    private static func kindAndURL(_ path: String) -> Result<(URL, String), OfficeMetadataCore.Error> {
        let raw = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.contains("\0") else { return .failure(.invalidInput) }
        let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return .failure(.notFound)
        }
        if let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]),
           values.isSymbolicLink == true {
            return .failure(.invalidInput)
        }
        let ext = url.pathExtension.lowercased()
        if ["doc", "ppt", "xls"].contains(ext) { return .failure(.encryptedOrLegacy) }
        guard ["docx", "pptx", "xlsx"].contains(ext) else {
            return .failure(.unsupportedType)
        }
        if let handle = try? FileHandle(forReadingFrom: url),
           let magic = try? handle.read(upToCount: 8),
           magic.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) {
            try? handle.close()
            return .failure(.encryptedOrLegacy)
        }
        return .success((url, ext))
    }

    private static func isWellFormed(_ xml: String) -> Bool {
        guard let data = xml.data(using: .utf8) else { return false }
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        return parser.parse()
    }

    private static func inspect(_ rawPath: String) -> Result<(Inspection, [String: String]), OfficeMetadataCore.Error> {
        let url: URL
        let kind: String
        switch kindAndURL(rawPath) {
        case .success(let pair):
            url = pair.0
            kind = pair.1
        case .failure(let error):
            return .failure(error)
        }
        guard let entries = ArchiveKit.listZip(archiveURL: url) else {
            return .failure(.invalidPackage)
        }
        let files = entries.filter { !$0.isDirectory }
        guard !files.isEmpty, files.count <= 5000 else { return .failure(.invalidPackage) }
        let totalBytes = files.reduce(Int64(0)) { $0 + max(0, $1.sizeBytes) }
        guard totalBytes <= 100 * 1024 * 1024 else { return .failure(.invalidPackage) }
        for entry in files {
            guard ArchiveKit.unsafeMemberPath(entry.path) == nil,
                  !entry.isLink else {
                return .failure(.invalidPackage)
            }
        }
        // Verify XML well-formedness for docProps parts and enforce part size cap.
        var xmlByPart: [String: String] = [:]
        for name in ["docProps/core.xml", "docProps/app.xml", "docProps/custom.xml"] {
            guard let entry = files.first(where: { $0.path.lowercased() == name.lowercased() }),
                  entry.sizeBytes > 0 else { continue }
            guard entry.sizeBytes <= Int64(OfficeMetadataCore.maxMetadataPartBytes) else {
                return .failure(.metadataTooLarge)
            }
            guard let data = ArchiveKit.read(archiveURL: url, entryPath: entry.path),
                  data.count <= OfficeMetadataCore.maxMetadataPartBytes,
                  let text = String(data: data, encoding: .utf8) else {
                return .failure(.invalidPackage)
            }
            xmlByPart[name] = text
        }

        var warnings: [String] = []
        var allFields: [OfficeMetadataCore.Field] = []
        if let coreXML = xmlByPart["docProps/core.xml"] {
            if !isWellFormed(coreXML) {
                warnings.append("malformed-core")
            }
            let parsed = OfficeMetadataCore.parseCore(coreXML, kind: kind)
            allFields.append(contentsOf: parsed.fields)
            for warning in parsed.warnings where !warnings.contains(warning) {
                warnings.append(warning)
            }
        } else {
            let parsed = OfficeMetadataCore.parseCore("", kind: kind)
            allFields.append(contentsOf: parsed.fields)
        }
        if let appXML = xmlByPart["docProps/app.xml"] {
            if !isWellFormed(appXML) {
                warnings.append("malformed-app")
            }
            let parsed = OfficeMetadataCore.parseApp(appXML)
            allFields.append(contentsOf: parsed.fields)
            for warning in parsed.warnings where !warnings.contains(warning) {
                warnings.append(warning)
            }
        } else {
            let parsed = OfficeMetadataCore.parseApp("")
            allFields.append(contentsOf: parsed.fields)
        }
        var customProps: [OfficeMetadataCore.CustomProperty] = []
        if let customXML = xmlByPart["docProps/custom.xml"] {
            if !isWellFormed(customXML) {
                warnings.append("malformed-custom")
            }
            let parsed = OfficeMetadataCore.parseCustom(customXML)
            customProps = parsed.properties
            for warning in parsed.warnings where !warnings.contains(warning) {
                warnings.append(warning)
            }
            if !warnings.contains("custom-xml-present") { warnings.append("custom-xml-present") }
        }
        allFields.append(OfficeMetadataCore.Field(
            key: "custom", label: "custom",
            valuePreview: String(customProps.map(\.name).joined(separator: ", ")
                .prefix(OfficeMetadataCore.maxPreviewChars)),
            present: !customProps.isEmpty))
        let hasPersonal = OfficeMetadataCore.hasPersonalMetadata(
            fields: allFields.filter { $0.key != "custom" }, customProperties: customProps)
        let snapshot = OfficeMetadataCore.Snapshot(
            kind: kind, fields: allFields, customProperties: customProps,
            hasPersonalMetadata: hasPersonal, warnings: warnings)
        return .success((Inspection(path: url.path, kind: kind, snapshot: snapshot,
                                    sizeBytes: Int(max(0, totalBytes)),
                                    entryCount: files.count), xmlByPart))
    }

    static func inspectSnapshot(path: String) -> Result<Inspection, OfficeMetadataCore.Error> {
        switch inspect(path) {
        case .success(let pair): return .success(pair.0)
        case .failure(let error): return .failure(error)
        }
    }

    static func inspectPayload(path: String) -> [String: Any] {
        switch inspect(path) {
        case .success(let pair):
            let info = pair.0
            return [
                "ok": true, "path": info.path, "kind": info.kind,
                "readOnly": true, "sizeBytes": info.sizeBytes,
                "entryCount": info.entryCount,
                "fields": info.snapshot.fields.map(fieldJSON),
                "customProperties": info.snapshot.customProperties.map { p -> [String: Any] in
                    ["name": p.name, "valueLength": p.valueLength]
                },
                "hasPersonalMetadata": info.snapshot.hasPersonalMetadata,
                "warnings": info.snapshot.warnings,
            ]
        case .failure(let error):
            return failure(error, message(for: error))
        }
    }

    private static func fieldJSON(_ field: OfficeMetadataCore.Field) -> [String: Any] {
        ["key": field.key, "label": field.label, "present": field.present,
         "valuePreview": field.valuePreview]
    }

    static func messageForSanitize(_ error: OfficeMetadataCore.Error) -> String {
        message(for: error)
    }

    private static func repack(dir: URL, to file: URL) -> Bool {
        let fm = FileManager.default
        let entries = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            .sorted()
        guard !entries.isEmpty,
              let zip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/zip"),
                arguments: ["-q", "-r", file.path] + entries,
                timeout: 30, workingDirectory: dir), zip.status == 0,
              let test = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-t", "-q", file.path], timeout: 30, discardStdout: true),
              test.status == 0 else { return false }
        return true
    }

    private static func removeCustomRelationship(_ xml: String) -> String {
        let pattern = #"<(?:(?:[A-Za-z_][\w.-]*):)?Relationship\b[^>]*(?:custom-properties|docProps/custom\.xml)[^>]*/?>(?:</(?:(?:[A-Za-z_][\w.-]*):)?Relationship\s*>)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return xml
        }
        let ns = xml as NSString
        return regex.stringByReplacingMatches(in: xml, range: NSRange(location: 0, length: ns.length),
                                              withTemplate: "")
    }

    private static func removeCustomContentType(_ xml: String) -> String {
        let pattern = #"<(?:(?:[A-Za-z_][\w.-]*):)?Override\b[^>]*docProps/custom\.xml[^>]*/?>"#
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return xml
        }
        let ns = xml as NSString
        return regex.stringByReplacingMatches(in: xml, range: NSRange(location: 0, length: ns.length),
                                              withTemplate: "")
    }

    static func sanitizePayload(path: String, output: String, overwrite: Bool,
                                options: OfficeMetadataCore.SanitizeOptions) -> [String: Any] {
        let sourceURL: URL
        let kind: String
        switch kindAndURL(path) {
        case .success(let pair):
            sourceURL = pair.0
            kind = pair.1
        case .failure(let error):
            return failure(error, message(for: error))
        }
        let sourceInspection: Inspection
        switch inspect(path) {
        case .success(let pair): sourceInspection = pair.0
        case .failure(let error): return failure(error, message(for: error))
        }
        let sourceWarnings = sourceInspection.snapshot.warnings
        if sourceWarnings.contains(where: {
            ["malformed-core", "malformed-app", "malformed-custom"].contains($0)
        }) {
            return failure(.invalidPackage, message(for: .invalidPackage))
        }
        let rawOutput = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawOutput.isEmpty, !rawOutput.contains("\0") else {
            return failure(.invalidOutput, message(for: .invalidOutput))
        }
        let outputCandidate = URL(fileURLWithPath: (rawOutput as NSString).expandingTildeInPath)
            .standardizedFileURL
        let outputURL: URL
        switch OfficeMetadataCore.validateOutput(source: sourceURL, output: outputCandidate,
                                                 overwrite: overwrite) {
        case .success(let url): outputURL = url
        case .failure(let error): return failure(error, message(for: error))
        }
        let fm = FileManager.default
        let parent = outputURL.deletingLastPathComponent()
        let work = parent.appendingPathComponent(".office-meta-\(UUID().uuidString)", isDirectory: true)
        let tempZip = parent.appendingPathComponent(".\(outputURL.lastPathComponent).\(UUID().uuidString).tmp.\(outputURL.pathExtension)")
        defer {
            try? fm.removeItem(at: work)
            try? fm.removeItem(at: tempZip)
        }
        do {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
            _ = try ArchiveKit.extractZip(archiveURL: sourceURL, to: work)
        } catch {
            return failure(.writeFailed, message(for: .writeFailed))
        }
        // Rewrite/remove metadata parts.
        let coreFile = work.appendingPathComponent("docProps/core.xml")
        if let xml = try? String(contentsOf: coreFile, encoding: .utf8) {
            let cleaned = OfficeMetadataCore.sanitizeCoreXML(xml, kind: kind, options: options)
            guard (try? cleaned.write(to: coreFile, atomically: true, encoding: .utf8)) != nil else {
                return failure(.writeFailed, message(for: .writeFailed))
            }
        }
        let appFile = work.appendingPathComponent("docProps/app.xml")
        if let xml = try? String(contentsOf: appFile, encoding: .utf8) {
            let cleaned = OfficeMetadataCore.sanitizeAppXML(xml)
            guard (try? cleaned.write(to: appFile, atomically: true, encoding: .utf8)) != nil else {
                return failure(.writeFailed, message(for: .writeFailed))
            }
        }
        let customFile = work.appendingPathComponent("docProps/custom.xml")
        if fm.fileExists(atPath: customFile.path) {
            try? fm.removeItem(at: customFile)
        }
        let relsFile = work.appendingPathComponent("_rels/.rels")
        if let xml = try? String(contentsOf: relsFile, encoding: .utf8) {
            let cleaned = removeCustomRelationship(xml)
            if cleaned != xml {
                guard (try? cleaned.write(to: relsFile, atomically: true, encoding: .utf8)) != nil else {
                    return failure(.writeFailed, message(for: .writeFailed))
                }
            }
        }
        let typesFile = work.appendingPathComponent("[Content_Types].xml")
        if let xml = try? String(contentsOf: typesFile, encoding: .utf8) {
            let cleaned = removeCustomContentType(xml)
            if cleaned != xml {
                guard (try? cleaned.write(to: typesFile, atomically: true, encoding: .utf8)) != nil else {
                    return failure(.writeFailed, message(for: .writeFailed))
                }
            }
        }
        guard repack(dir: work, to: tempZip) else {
            return failure(.writeFailed, message(for: .writeFailed))
        }
        // Verify temp output before replacing any existing output.
        let verify: Inspection
        switch inspect(tempZip.path) {
        case .success(let pair): verify = pair.0
        case .failure: return failure(.verificationFailed, message(for: .verificationFailed))
        }
        let keptTitle = options.keepTitle
        let keptSubject = options.keepSubject
        let titlePresent = verify.snapshot.fields.first(where: { $0.key == "title" })?.present ?? false
        let subjectPresent = verify.snapshot.fields.first(where: { $0.key == "subject" })?.present ?? false
        guard !verify.snapshot.hasPersonalMetadata,
              verify.snapshot.customProperties.isEmpty,
              !(sourceInspection.snapshot.fields.first(where: { $0.key == "title" })?.present == true && keptTitle && !titlePresent),
              !(sourceInspection.snapshot.fields.first(where: { $0.key == "subject" })?.present == true && keptSubject && !subjectPresent) else {
            return failure(.verificationFailed, message(for: .verificationFailed))
        }
        do {
            if fm.fileExists(atPath: outputURL.path) {
                _ = try fm.replaceItemAt(outputURL, withItemAt: tempZip)
            } else {
                try fm.moveItem(at: tempZip, to: outputURL)
            }
        } catch {
            return failure(.writeFailed, message(for: .writeFailed))
        }
        var warnings = sourceWarnings.filter { !$0.hasPrefix("malformed") && $0 != "custom-xml-present" }
        if !verify.snapshot.warnings.contains("malformed-core") { /* keep clean */ }
        let partNames = (ArchiveKit.listZip(archiveURL: sourceURL) ?? []).map(\.path)
        if partNames.contains(where: { $0.lowercased().contains("vbaproject.bin") }) {
            warnings.append("macros-preserved")
        }
        if partNames.contains(where: { $0.lowercased().contains("_xmlsignatures/") }) {
            warnings.append("signature-invalidated")
        }
        let removedFields = sourceInspection.snapshot.fields.filter {
            OfficeMetadataCore.personalFieldKeys.contains($0.key) && $0.present
        }.map(\.key)
        let outputData = (try? Data(contentsOf: outputURL)) ?? Data()
        return [
            "ok": true,
            "path": sourceURL.path,
            "output": outputURL.path,
            "kind": kind,
            "removedFields": removedFields,
            "removedCustomCount": sourceInspection.snapshot.customProperties.count,
            "keptTitle": options.keepTitle && titlePresent,
            "keptSubject": options.keepSubject && subjectPresent,
            "bytes": outputData.count,
            "sha256": VideoProjectSaveCore.sha256Hex(outputData),
            "warnings": warnings,
        ]
    }
}
