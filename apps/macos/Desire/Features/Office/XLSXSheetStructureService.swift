import Foundation

/// XLSX 工作表结构操作 IO（v0.9.48 O-19）：解包 → 纯逻辑 XML 变换 → 重打包 →
/// `unzip -t` → 独立回读；原地修改先用 Office 备份历史并支持失败回滚。
enum XLSXSheetStructureService {
    enum Op {
        case add(name: String?, after: Int?)
        case duplicate(Int, name: String?)
        case rename(Int, name: String)
        case delete(Int)
        case move(Int, to: Int)
        case hide(Int)
        case show(Int)
    }

    struct Outcome {
        var outputURL: URL
        var sheets: [XLSXSheetStructureCore.SheetRef]
        var formulaRewrite: XLSXFormulaRewriteCore.Stats? = nil
    }

    struct Failure: LocalizedError {
        var code: String
        var message: String
        var errorDescription: String? { message }
        init(_ code: String, _ message: String) {
            self.code = code
            self.message = message
        }
        init(core: XLSXSheetStructureCore.Failure) {
            let text: String
            switch core {
            case .malformedWorkbook: text = String(localized: "The workbook structure is invalid.")
            case .malformedRels: text = String(localized: "The workbook relationships are invalid.")
            case .invalidIndex: text = String(localized: "That worksheet no longer exists.")
            case .invalidName: text = String(localized: "Sheet names must be 1–31 characters and cannot contain : \\ / ? * [ ].")
            case .duplicateName: text = String(localized: "A worksheet with that name already exists.")
            case .lastSheet: text = String(localized: "A workbook must keep at least one worksheet.")
            case .lastVisibleSheet: text = String(localized: "A workbook must keep at least one visible worksheet.")
            case .sheetNotVisible: text = String(localized: "That worksheet is already hidden.")
            case .sheetNotHidden: text = String(localized: "That worksheet is already visible.")
            case .formulaReference: text = String(localized: "Another sheet or formula references this name; formula rewriting is not supported.")
            case .unsupportedContent: text = String(localized: "This sheet contains drawings, tables, links or other content that cannot be duplicated safely.")
            case .tooManySheets: text = String(localized: "The workbook already has the maximum number of worksheets.")
            case .unsupportedFile: text = String(localized: "Only .xlsx workbooks support worksheet operations.")
            }
            self.code = core.code
            self.message = text
        }
    }

    static func inspect(path: String) throws -> [XLSXSheetStructureCore.SheetRef] {
        try inspectDetailed(path: path).sheets
    }

    static func inspectDetailed(path: String) throws -> (sheets: [XLSXSheetStructureCore.SheetRef], structureProtected: Bool) {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard url.pathExtension.lowercased() == "xlsx" else {
            throw Failure(core: .unsupportedFile)
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw Failure("io-failed", String(localized: "The workbook file was not found."))
        }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xlsx-sheets-inspect-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        guard let unzip = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-q", "-o", url.path, "-d", dir.path], timeout: 30),
              unzip.status == 0 else {
            throw Failure("malformed-package", String(localized: "Could not unpack the workbook."))
        }
        let workbook = try readText(dir.appendingPathComponent("xl/workbook.xml"))
        let rels = try readText(dir.appendingPathComponent("xl/_rels/workbook.xml.rels"))
        switch XLSXSheetStructureCore.parseWorkbook(workbookXML: workbook, relsXML: rels) {
        case .success(var info):
            for idx in info.sheets.indices {
                if let text = try? String(contentsOf: dir.appendingPathComponent(info.sheets[idx].partPath), encoding: .utf8) {
                    info.sheets[idx].protected = XLSXSheetProtectionCore.isSheetProtected(sheetXML: text)
                }
            }
            return (info.sheets, info.structureProtected)
        case .failure(let failure): throw Failure(core: failure)
        }
    }

    /// `rewriteReferences`（v0.9.52 O-25）：仅为 `delete` 使用；为 true 时把被删工作表
    /// 的引用安全改写为 `#REF!`（字符串/外部引用不动；图表/透视等不支持载体 fail-closed）。
    /// 默认 false 保持旧行为（存在引用即 `formula-reference` 拒绝）。
    static func perform(path: String, op: Op, output: String? = nil,
                        rewriteReferences: Bool = false) throws -> Outcome {
        let fm = FileManager.default
        let source = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard source.pathExtension.lowercased() == "xlsx" else {
            throw Failure(core: .unsupportedFile)
        }
        guard fm.fileExists(atPath: source.path) else {
            throw Failure("io-failed", String(localized: "The workbook file was not found."))
        }
        let destination: URL
        if let output, !output.isEmpty {
            destination = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
            if destination.standardizedFileURL == source.standardizedFileURL {
                throw Failure("same-path", String(localized: "Output must differ from the source workbook."))
            }
            if fm.fileExists(atPath: destination.path) {
                throw Failure("output-exists", String(localized: "The output file already exists."))
            }
        } else {
            destination = source
        }

        let dir = fm.temporaryDirectory.appendingPathComponent("xlsx-sheets-op-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        guard let unzip = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-q", "-o", source.path, "-d", dir.path], timeout: 30),
              unzip.status == 0 else {
            throw Failure("malformed-package", String(localized: "Could not unpack the workbook."))
        }

        let workbookURL = dir.appendingPathComponent("xl/workbook.xml")
        let relsURL = dir.appendingPathComponent("xl/_rels/workbook.xml.rels")
        let typesURL = dir.appendingPathComponent("[Content_Types].xml")
        var workbook = try readText(workbookURL)
        var rels = try readText(relsURL)
        var types = try readText(typesURL)
        var formulaRewriteStats: XLSXFormulaRewriteCore.Stats? = nil

        let info: XLSXSheetStructureCore.WorkbookInfo
        switch XLSXSheetStructureCore.parseWorkbook(workbookXML: workbook, relsXML: rels) {
        case .success(let value): info = value
        case .failure(let failure): throw Failure(core: failure)
        }

        func usedPartPaths() -> Set<String> {
            var used = Set(info.sheets.map(\.partPath))
            let wsDir = dir.appendingPathComponent("xl/worksheets")
            if let files = try? fm.contentsOfDirectory(atPath: wsDir.path) {
                for file in files where file.hasSuffix(".xml") {
                    used.insert("xl/worksheets/\(file)")
                }
            }
            return used
        }

        func allSheetXMLs(excluding ordinal: Int? = nil) throws -> [String] {
            var out: [String] = []
            for (index, ref) in info.sheets.enumerated() {
                if let ordinal, index + 1 == ordinal { continue }
                let p = dir.appendingPathComponent(ref.partPath)
                if let text = try? String(contentsOf: p, encoding: .utf8) { out.append(text) }
            }
            return out
        }

        func allSheetXMLMaps(excluding ordinal: Int? = nil) throws -> [String: String] {
            var out: [String: String] = [:]
            for (index, ref) in info.sheets.enumerated() {
                if let ordinal, index + 1 == ordinal { continue }
                let p = dir.appendingPathComponent(ref.partPath)
                guard let text = try? String(contentsOf: p, encoding: .utf8) else {
                    throw Failure(core: .malformedWorkbook)
                }
                out[ref.partPath] = text
            }
            return out
        }

        func xmlPartMaps() -> (tables: [String: String], others: [String: String]) {
            var tables: [String: String] = [:]
            var others: [String: String] = [:]
            let dirCanonical = dir.resolvingSymlinksInPath()
            let xlDir = dirCanonical.appendingPathComponent("xl")
            guard let enumerator = fm.enumerator(at: xlDir, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else {
                return (tables, others)
            }
            for case let url as URL in enumerator {
                guard url.pathExtension.lowercased() == "xml",
                      let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                      values.isRegularFile == true else { continue }
                let canonicalURL = url.resolvingSymlinksInPath()
                let rel = String(canonicalURL.path.dropFirst(dirCanonical.path.count + 1))
                if rel == "xl/workbook.xml" || rel == "xl/_rels/workbook.xml.rels"
                    || rel.hasPrefix("xl/worksheets/") || rel == "xl/sharedStrings.xml"
                    || rel == "xl/styles.xml" || rel == "xl/theme/theme1.xml" { continue }
                if rel.hasPrefix("xl/tables/") && url.lastPathComponent.hasSuffix(".xml") {
                    if let text = try? String(contentsOf: url, encoding: .utf8) {
                        if (values.fileSize ?? 0) > 32 * 1024 * 1024 { continue }
                        tables[rel] = text
                    }
                } else {
                    if (values.fileSize ?? 0) > 32 * 1024 * 1024 { continue }
                    if let text = try? String(contentsOf: url, encoding: .utf8) {
                        others[rel] = text
                    }
                }
            }
            return (tables, others)
        }

        func sheetRelsText(for partPath: String) -> String? {
            let partURL = URL(fileURLWithPath: partPath)
            let relsPath = dir.appendingPathComponent(
                "xl/worksheets/_rels/\(partURL.lastPathComponent).rels")
            return try? String(contentsOf: relsPath, encoding: .utf8)
        }

        func sheetRelsURL(for partPath: String) -> URL {
            let partURL = URL(fileURLWithPath: partPath)
            return dir.appendingPathComponent(
                "xl/worksheets/_rels/\(partURL.lastPathComponent).rels")
        }

        func write(_ text: String, to url: URL) throws {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }

        func applyRecalc() {
            workbook = SpreadsheetXLSXWriter.workbookXMLWithRecalc(workbook)
        }

        func clearCalcChainIfNeeded() {
            let chain = dir.appendingPathComponent("xl/calcChain.xml")
            if fm.fileExists(atPath: chain.path) { try? fm.removeItem(at: chain) }
            rels = rels.replacingOccurrences(
                of: "<Relationship[^>]*Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/calcChain\"[^>]*/>",
                with: "", options: .regularExpression)
            types = types.replacingOccurrences(
                of: "<Override PartName=\"/xl/calcChain.xml\"[^>]*/>",
                with: "", options: .regularExpression)
        }

        // O-24: 工作表/工作簿保护门禁——在任何写/备份之前 fail-closed。
        let workbookLocked = info.structureProtected
        func sheetIsProtected(_ ordinal: Int) -> Bool {
            guard ordinal >= 1, ordinal <= info.sheets.count else { return false }
            let part = dir.appendingPathComponent(info.sheets[ordinal - 1].partPath)
            guard let text = try? String(contentsOf: part, encoding: .utf8) else { return false }
            return XLSXSheetProtectionCore.isSheetProtected(sheetXML: text)
        }
        func protectedFailure(_ workbookScope: Bool) -> Failure {
            if workbookScope {
                return Failure("sheet-protected",
                               String(localized: "The workbook structure is protected — changes are read-only here."))
            }
            return Failure("sheet-protected",
                           String(localized: "This worksheet is protected — changes are read-only here."))
        }

        switch op {
        case .add(let name, let after):
            if workbookLocked { throw protectedFailure(true) }
            if let after, after != 0, after > info.sheets.count {
                throw Failure(core: .invalidIndex)
            }
            let plan: XLSXSheetStructureCore.AddPlan
            switch XLSXSheetStructureCore.add(
                workbookXML: workbook, relsXML: rels, contentTypesXML: types,
                name: name, afterOrdinal: after, usedPartPaths: usedPartPaths()) {
            case .success(let value): plan = value
            case .failure(let failure): throw Failure(core: failure)
            }
            workbook = plan.workbookXML
            rels = plan.relsXML
            types = plan.contentTypesXML
            try write(XLSXSheetStructureCore.blankSheetXML(),
                      to: dir.appendingPathComponent(plan.newSheet.partPath))
            clearCalcChainIfNeeded()
            applyRecalc()

        case .duplicate(let ordinal, let name):
            guard ordinal >= 1, ordinal <= info.sheets.count else {
                throw Failure(core: .invalidIndex)
            }
            if workbookLocked { throw protectedFailure(true) }
            if sheetIsProtected(ordinal) { throw protectedFailure(false) }
            let sourceRef = info.sheets[ordinal - 1]
            guard let sourceXML = try? String(contentsOf: dir.appendingPathComponent(sourceRef.partPath), encoding: .utf8) else {
                throw Failure(core: .malformedWorkbook)
            }
            let plan: XLSXSheetStructureCore.AddPlan
            switch XLSXSheetStructureCore.duplicate(
                workbookXML: workbook, relsXML: rels, contentTypesXML: types,
                ordinal: ordinal, name: name, usedPartPaths: usedPartPaths(),
                sourceXML: sourceXML, sourceRelsXML: sheetRelsText(for: sourceRef.partPath)) {
            case .success(let value): plan = value
            case .failure(let failure): throw Failure(core: failure)
            }
            workbook = plan.workbookXML
            rels = plan.relsXML
            types = plan.contentTypesXML
            try write(sourceXML, to: dir.appendingPathComponent(plan.newSheet.partPath))
            clearCalcChainIfNeeded()
            applyRecalc()

        case .rename(let ordinal, let name):
            guard ordinal >= 1, ordinal <= info.sheets.count else {
                throw Failure(core: .invalidIndex)
            }
            if workbookLocked { throw protectedFailure(true) }
            if sheetIsProtected(ordinal) { throw protectedFailure(false) }
            let oldName = info.sheets[ordinal - 1].name
            let newWorkbook: String
            switch XLSXSheetStructureCore.rename(
                workbookXML: workbook, relsXML: rels, ordinal: ordinal,
                newName: name, allSheetXMLs: try allSheetXMLs(),
                rewriteFormulaReferences: true) {
            case .success(let value): newWorkbook = value
            case .failure(let failure): throw Failure(core: failure)
            }
            let validNewName = XLSXSheetStructureCore.validName(name) ?? name
            let sheetMap = try allSheetXMLMaps()
            let maps = xmlPartMaps()
            let plan: XLSXFormulaRewriteCore.Plan
            do {
                plan = try XLSXFormulaRewriteCore.rewriteRename(
                    workbookXML: newWorkbook, sheetParts: sheetMap,
                    tableParts: maps.tables, otherParts: maps.others,
                    oldName: oldName, newName: validNewName)
            } catch let failure as XLSXFormulaRewriteCore.Failure {
                switch failure {
                case .formulaUnsupported(let detail):
                    throw Failure("formula-unsupported",
                                  String(localized: "Unsupported formula structure: ") + detail
                                  + String(localized: " — no changes were made."))
                case .formulaSyntax(let detail):
                    throw Failure("formula-syntax",
                                  String(localized: "Formula syntax could not be safely parsed: ") + detail
                                  + String(localized: " — no changes were made."))
                case .formulaRewriteLimit:
                    throw Failure("formula-rewrite-limit",
                                  String(localized: "The workbook exceeds the safe formula rewrite limit — no changes were made."))
                }
            }
            for (part, text) in plan.rewrittenParts {
                try write(text, to: dir.appendingPathComponent(part))
            }
            workbook = plan.workbookXML
            formulaRewriteStats = plan.stats
            clearCalcChainIfNeeded()
            applyRecalc()

        case .delete(let ordinal):
            guard ordinal >= 1, ordinal <= info.sheets.count else {
                throw Failure(core: .invalidIndex)
            }
            if workbookLocked { throw protectedFailure(true) }
            if sheetIsProtected(ordinal) { throw protectedFailure(false) }
            let deletedName = info.sheets[ordinal - 1].name
            // 先算出删除后的工作簿/关系/类型（结构本身）；引用改写以删除后的
            // workbook.xml 为底（definedName 等仍指向被删表名，再由 rewriteDelete
            // 改写为 #REF!），避免用删除前的 workbook 把删表结果盖回去。
            let plan: XLSXSheetStructureCore.DeletePlan
            switch XLSXSheetStructureCore.delete(
                workbookXML: workbook, relsXML: rels, contentTypesXML: types,
                ordinal: ordinal, sheetXMLs: try allSheetXMLs(excluding: ordinal),
                rewriteReferences: rewriteReferences) {
            case .success(let value): plan = value
            case .failure(let failure): throw Failure(core: failure)
            }
            var deleteRewrite: XLSXFormulaRewriteCore.Plan?
            if rewriteReferences {
                let sheetMap = try allSheetXMLMaps(excluding: ordinal)
                let maps = xmlPartMaps()
                do {
                    let rewrite = try XLSXFormulaRewriteCore.rewriteDelete(
                        workbookXML: plan.workbookXML, sheetParts: sheetMap,
                        tableParts: maps.tables, otherParts: maps.others,
                        deletedName: deletedName)
                    deleteRewrite = rewrite
                } catch let failure as XLSXFormulaRewriteCore.Failure {
                    switch failure {
                    case .formulaUnsupported(let detail):
                        throw Failure("formula-unsupported",
                                      String(localized: "Unsupported formula structure: ") + detail
                                      + String(localized: " — no changes were made."))
                    case .formulaSyntax(let detail):
                        throw Failure("formula-syntax",
                                      String(localized: "Formula syntax could not be safely parsed: ") + detail
                                      + String(localized: " — no changes were made."))
                    case .formulaRewriteLimit:
                        throw Failure("formula-rewrite-limit",
                                      String(localized: "The workbook exceeds the safe formula rewrite limit — no changes were made."))
                    }
                }
            }
            if let deleteRewrite {
                for (part, text) in deleteRewrite.rewrittenParts {
                    try write(text, to: dir.appendingPathComponent(part))
                }
                workbook = deleteRewrite.workbookXML
                formulaRewriteStats = deleteRewrite.stats
            } else {
                workbook = plan.workbookXML
            }
            rels = plan.relsXML
            types = plan.contentTypesXML
            let partURL = dir.appendingPathComponent(plan.deletedPartPath)
            try? fm.removeItem(at: partURL)
            try? fm.removeItem(at: sheetRelsURL(for: plan.deletedPartPath))
            clearCalcChainIfNeeded()
            applyRecalc()

        case .move(let ordinal, let to):
            if workbookLocked { throw protectedFailure(true) }
            if sheetIsProtected(ordinal) || sheetIsProtected(to) { throw protectedFailure(false) }
            let newWorkbook: String
            switch XLSXSheetStructureCore.reorder(
                workbookXML: workbook, relsXML: rels, from: ordinal, to: to) {
            case .success(let value): newWorkbook = value
            case .failure(let failure): throw Failure(core: failure)
            }
            workbook = newWorkbook
            clearCalcChainIfNeeded()
            applyRecalc()
        case .hide(let ordinal):
            if workbookLocked { throw protectedFailure(true) }
            if sheetIsProtected(ordinal) { throw protectedFailure(false) }
            switch XLSXSheetStructureCore.hide(workbookXML: workbook, relsXML: rels, ordinal: ordinal) {
            case .success(let value): workbook = value
            case .failure(let failure): throw Failure(core: failure)
            }
        case .show(let ordinal):
            if workbookLocked { throw protectedFailure(true) }
            if sheetIsProtected(ordinal) { throw protectedFailure(false) }
            switch XLSXSheetStructureCore.show(workbookXML: workbook, relsXML: rels, ordinal: ordinal) {
            case .success(let value): workbook = value
            case .failure(let failure): throw Failure(core: failure)
            }
        }

        try write(workbook, to: workbookURL)
        try write(rels, to: relsURL)
        try write(types, to: typesURL)

        // Pack + unzip -t + independent read-back.
        let tempOut = fm.temporaryDirectory.appendingPathComponent("xlsx-sheets-out-\(UUID().uuidString).xlsx")
        defer { try? fm.removeItem(at: tempOut) }
        let entries = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            .sorted()
        guard !entries.isEmpty,
              let zip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/zip"),
                arguments: ["-q", "-r", tempOut.path] + entries,
                timeout: 30, workingDirectory: dir), zip.status == 0,
              let test = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-t", "-q", tempOut.path], timeout: 30, discardStdout: true),
              test.status == 0 else {
            throw Failure("io-failed", String(localized: "Could not rebuild the workbook."))
        }
        let verifyDir = fm.temporaryDirectory.appendingPathComponent("xlsx-sheets-verify-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: verifyDir) }
        try fm.createDirectory(at: verifyDir, withIntermediateDirectories: true)
        guard let unzip2 = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-q", "-o", tempOut.path, "-d", verifyDir.path], timeout: 30),
              unzip2.status == 0 else {
            throw Failure("verify-failed", String(localized: "The rebuilt workbook could not be re-read."))
        }
        let verifyWorkbook = try readText(verifyDir.appendingPathComponent("xl/workbook.xml"))
        let verifyRels = try readText(verifyDir.appendingPathComponent("xl/_rels/workbook.xml.rels"))
        let finalInfo: XLSXSheetStructureCore.WorkbookInfo
        switch XLSXSheetStructureCore.parseWorkbook(workbookXML: verifyWorkbook, relsXML: verifyRels) {
        case .success(let value): finalInfo = value
        case .failure: throw Failure("verify-failed", String(localized: "The rebuilt workbook could not be re-read."))
        }
        for sheet in finalInfo.sheets where !fm.fileExists(atPath: verifyDir.appendingPathComponent(sheet.partPath).path) {
            throw Failure("verify-failed", String(localized: "A worksheet part is missing after the operation."))
        }

        if destination.standardizedFileURL == source.standardizedFileURL {
            let receipt: OfficeBackupHistoryService.BackupReceipt
            switch OfficeBackupHistoryService.beginBackup(for: source) {
            case .failure(let error):
                throw Failure("backup-failed", error.rawValue)
            case .success(let value):
                receipt = value
            }
            do {
                _ = try fm.replaceItemAt(destination, withItemAt: tempOut)
            } catch {
                OfficeBackupHistoryService.rollbackBackup(receipt)
                throw Failure("io-failed", String(localized: "Could not write the workbook."))
            }
            OfficeBackupHistoryService.commitBackup(receipt)
        } else {
            do {
                try fm.copyItem(at: tempOut, to: destination)
            } catch {
                throw Failure("io-failed", String(localized: "Could not write the output workbook."))
            }
        }
        var finalSheets = finalInfo.sheets
        for idx in finalSheets.indices {
            if let text = try? String(contentsOf: verifyDir.appendingPathComponent(finalSheets[idx].partPath), encoding: .utf8) {
                finalSheets[idx].protected = XLSXSheetProtectionCore.isSheetProtected(sheetXML: text)
            }
        }
        return Outcome(outputURL: destination, sheets: finalSheets,
                       formulaRewrite: formulaRewriteStats)
    }

    /// 只读删除前预检（v0.9.52 O-25）：返回引用被删表的 sheet 名、引用数、不支持载体；
    /// 不修改文件、不写备份。保护表/工作簿结构保护也会标出（`protected`）。
    static func previewDelete(path: String, ordinal: Int) throws -> XLSXFormulaRewriteCore.DeletePreview {
        let fm = FileManager.default
        let source = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard source.pathExtension.lowercased() == "xlsx" else {
            throw Failure(core: .unsupportedFile)
        }
        guard fm.fileExists(atPath: source.path) else {
            throw Failure("io-failed", String(localized: "The workbook file was not found."))
        }
        let dir = fm.temporaryDirectory.appendingPathComponent("xlsx-sheets-preview-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        guard let unzip = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-q", "-o", source.path, "-d", dir.path], timeout: 30),
              unzip.status == 0 else {
            throw Failure("malformed-package", String(localized: "Could not unpack the workbook."))
        }
        let workbook = try readText(dir.appendingPathComponent("xl/workbook.xml"))
        let rels = try readText(dir.appendingPathComponent("xl/_rels/workbook.xml.rels"))
        let info: XLSXSheetStructureCore.WorkbookInfo
        switch XLSXSheetStructureCore.parseWorkbook(workbookXML: workbook, relsXML: rels) {
        case .success(let value): info = value
        case .failure(let failure): throw Failure(core: failure)
        }
        guard ordinal >= 1, ordinal <= info.sheets.count else {
            throw Failure(core: .invalidIndex)
        }
        let deletedName = info.sheets[ordinal - 1].name
        var sheetParts: [String: String] = [:]
        for (index, ref) in info.sheets.enumerated() {
            if index + 1 == ordinal { continue }
            if let text = try? String(contentsOf: dir.appendingPathComponent(ref.partPath), encoding: .utf8) {
                sheetParts[ref.partPath] = text
            }
        }
        var tables: [String: String] = [:]
        var others: [String: String] = [:]
        let dirCanonical = dir.resolvingSymlinksInPath()
        let xlDir = dirCanonical.appendingPathComponent("xl")
        if let enumerator = fm.enumerator(at: xlDir, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) {
            for case let url as URL in enumerator {
                guard url.pathExtension.lowercased() == "xml",
                      let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                      values.isRegularFile == true, (values.fileSize ?? 0) <= 32 * 1024 * 1024 else { continue }
                let canonicalURL = url.resolvingSymlinksInPath()
                guard canonicalURL.path.hasPrefix(dirCanonical.path + "/") else { continue }
                let rel = String(canonicalURL.path.dropFirst(dirCanonical.path.count + 1))
                guard rel.hasPrefix("xl/") else { continue }
                if rel == "xl/workbook.xml" || rel == "xl/_rels/workbook.xml.rels"
                    || rel.hasPrefix("xl/worksheets/") || rel == "xl/sharedStrings.xml"
                    || rel == "xl/styles.xml" || rel == "xl/theme/theme1.xml" { continue }
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                if rel.hasPrefix("xl/tables/") { tables[rel] = text } else { others[rel] = text }
            }
        }
        return XLSXFormulaRewriteCore.previewDelete(
            workbookXML: workbook, sheetParts: sheetParts, tableParts: tables,
            otherParts: others, deletedName: deletedName)
    }

    private static func readText(_ url: URL) throws -> String {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw Failure("malformed-package", String(localized: "The workbook package is missing required parts."))
        }
        return text
    }
}
