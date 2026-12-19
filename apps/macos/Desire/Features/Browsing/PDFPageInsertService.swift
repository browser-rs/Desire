import Foundation
import PDFKit

/// PDF 工作台页面插入服务（v0.9.45 O-18，@MainActor）。
///
/// 解析当前打开的工作台，校验本地源 PDF（普通/可读/≤100MB/.pdf、非加密锁定、
/// 不同源）、复用 `PDFPageInsertCore` 计划并通过 `PDFWorkbenchModel` 修改内存文档；
/// 源 PDF 永远只读。`save:true` 先预检目标并备份，写入后独立回读校验，失败回滚
/// 内存插入并恢复目标（零变化）。撤销走模型现有 `undoPageOperation`。
@MainActor
enum PDFPageInsertService {
    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case noOpenPDF = "no-open-pdf"
        case notFound = "not-found"
        case unsupportedType = "unsupported-type"
        case encryptedOrLocked = "encrypted-or-locked"
        case sameSource = "same-source"
        case invalidRange = "invalid-range"
        case invalidIndex = "invalid-index"
        case tooManyPages = "too-many-pages"
        case resultTooLarge = "result-too-large"
        case tooLarge = "too-large"
        case noTargetFile = "no-target-file"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
        case noUndo = "no-undo"

        init(_ core: PDFPageInsertCore.Failure) {
            switch core {
            case .invalidInput: self = .invalidInput
            case .invalidRange: self = .invalidRange
            case .invalidIndex: self = .invalidIndex
            case .tooManyPages: self = .tooManyPages
            case .resultTooLarge: self = .resultTooLarge
            }
        }

        var message: String {
            switch self {
            case .invalidInput: return "Invalid request or unreadable PDF"
            case .noOpenPDF: return "No PDF is open in the workbench"
            case .notFound: return "Source PDF was not found"
            case .unsupportedType: return "Source must be a .pdf file"
            case .encryptedOrLocked: return "The PDF is encrypted or locked"
            case .sameSource: return "Source must differ from the open PDF"
            case .invalidRange: return "Invalid page range"
            case .invalidIndex: return "Insert position is out of range"
            case .tooManyPages: return "Too many pages selected"
            case .resultTooLarge: return "The resulting PDF has too many pages"
            case .tooLarge: return "The source PDF is too large (maximum 100 MB)"
            case .noTargetFile: return "The open PDF has no target file to save to"
            case .writeFailed: return "Could not write the PDF"
            case .verificationFailed: return "Saved PDF readback verification failed"
            case .noUndo: return "There is no page change to undo"
            }
        }
    }

    struct PlanInfo: Sendable {
        var sourcePath: String
        var plan: PDFPageInsertCore.Plan

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "sourcePath": sourcePath,
                "inserted": plan.insertedCount,
                "sourcePages": plan.sourcePageCount,
                "insertionIndex": plan.insertionIndex,
                "resultPageCount": plan.resultPageCount,
                "warnings": plan.warnings,
            ]
        }
    }

    struct Outcome: Sendable {
        var inserted: Int
        var sourcePages: Int
        var pageCount: Int
        var pageIndex: Int
        var insertionIndex: Int
        var saved: Bool

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "inserted": inserted,
                "sourcePages": sourcePages,
                "pageCount": pageCount,
                "pageIndex": pageIndex,
                "insertionIndex": insertionIndex,
                "saved": saved,
            ]
        }
    }

    struct Status: Sendable {
        var pageCount: Int
        var pageIndex: Int
        var canUndo: Bool
        var hasUnsavedChanges: Bool

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "pageCount": pageCount,
                "pageIndex": pageIndex,
                "canUndo": canUndo,
                "hasUnsavedChanges": hasUnsavedChanges,
            ]
        }
    }

    struct UndoOutcome: Sendable {
        var pageCount: Int
        var pageIndex: Int

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "undone": true,
                "pageCount": pageCount,
                "pageIndex": pageIndex,
            ]
        }
    }

    static func failurePayload(_ error: Failure) -> [String: Any] {
        [
            "ok": false,
            "code": error.rawValue,
            "error": "Error: \(error.rawValue)",
            "message": error.message,
        ]
    }

    // MARK: - 只读状态 / 计划

    static func status() -> Result<Status, Failure> {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return .failure(.noOpenPDF)
        }
        return .success(Status(
            pageCount: model.pageCount,
            pageIndex: model.pageIndex,
            canUndo: model.canUndoPage,
            hasUnsavedChanges: model.hasUnsavedChanges))
    }

    /// 只读预检：校验源文件/加密/同源与范围/槽位/上限，不修改工作台或任何文件。
    static func plan(sourcePath: String, spec: String?, at: Int?)
        -> Result<PlanInfo, Failure> {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return .failure(.noOpenPDF)
        }
        guard !model.isLocked, !model.document.isEncrypted else {
            return .failure(.encryptedOrLocked)
        }
        let targetURL = (model.fileURL ?? PDFWorkbenchRegistry.shared.fileURL)
            .map(canonicalURL)
        let prepared: (sourceURL: URL, document: PDFDocument, plan: PDFPageInsertCore.Plan)
        switch prepareSource(sourcePath: sourcePath, targetURL: targetURL,
                             targetPageCount: model.pageCount, spec: spec, at: at) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): prepared = value
        }
        return .success(PlanInfo(sourcePath: prepared.sourceURL.path,
                                 plan: prepared.plan))
    }

    // MARK: - 应用 / 撤销

    static func apply(sourcePath: String, spec: String?, at: Int?, save: Bool = false)
        -> Result<Outcome, Failure> {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return .failure(.noOpenPDF)
        }
        guard !model.isLocked, !model.document.isEncrypted else {
            return .failure(.encryptedOrLocked)
        }
        let rawTarget = model.fileURL ?? PDFWorkbenchRegistry.shared.fileURL
        let targetURL = rawTarget.map(canonicalURL)
        if save && targetURL == nil {
            return .failure(.noTargetFile)
        }
        let prepared: (sourceURL: URL, document: PDFDocument, plan: PDFPageInsertCore.Plan)
        switch prepareSource(sourcePath: sourcePath, targetURL: targetURL,
                             targetPageCount: model.pageCount, spec: spec, at: at) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let value):
            prepared = value
        }
        let plan = prepared.plan
        let sourceDocument = prepared.document

        guard save else {
            guard let inserted = model.insertPages(
                from: sourceDocument, indices: plan.sourceIndices,
                at: plan.insertionIndex), inserted == plan.insertedCount else {
                return .failure(.invalidInput)
            }
            return .success(Outcome(
                inserted: inserted,
                sourcePages: plan.sourcePageCount,
                pageCount: model.pageCount,
                pageIndex: model.pageIndex,
                insertionIndex: plan.insertionIndex,
                saved: false))
        }

        guard let target = targetURL else { return .failure(.noTargetFile) }
        let backup: TargetBackup
        switch prepareTargetBackup(target) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): backup = value
        }
        guard let inserted = model.insertPages(
            from: sourceDocument, indices: plan.sourceIndices,
            at: plan.insertionIndex), inserted == plan.insertedCount else {
            discardBackup(backup)
            return .failure(.invalidInput)
        }
        let saved = model.save(to: target)
        if !saved {
            _ = model.rollbackLastInsertedPages()
            restoreTarget(backup)
            return .failure(.writeFailed)
        }
        guard verifySaved(target: target, source: sourceDocument, plan: plan) else {
            _ = model.rollbackLastInsertedPages()
            restoreTarget(backup)
            return .failure(.verificationFailed)
        }
        discardBackup(backup)
        return .success(Outcome(
            inserted: inserted,
            sourcePages: plan.sourcePageCount,
            pageCount: model.pageCount,
            pageIndex: model.pageIndex,
            insertionIndex: plan.insertionIndex,
            saved: true))
    }

    static func undo() -> Result<UndoOutcome, Failure> {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return .failure(.noOpenPDF)
        }
        guard model.canUndoPage, model.undoPageOperation() else {
            return .failure(.noUndo)
        }
        return .success(UndoOutcome(pageCount: model.pageCount,
                                    pageIndex: model.pageIndex))
    }

    // MARK: - 源校验 / 计划

    private static func prepareSource(sourcePath: String, targetURL: URL?,
                                      targetPageCount: Int, spec: String?, at: Int?)
        -> Result<(sourceURL: URL, document: PDFDocument, plan: PDFPageInsertCore.Plan),
                  Failure> {
        let sourceURL: URL
        switch validatedSourceURL(sourcePath) {
        case .failure(let failure): return .failure(failure)
        case .success(let url): sourceURL = url
        }
        if let targetURL, sameFile(sourceURL, targetURL) {
            return .failure(.sameSource)
        }
        guard let document = PDFDocument(url: sourceURL) else {
            return .failure(.invalidInput)
        }
        if document.isEncrypted || document.isLocked {
            return .failure(.encryptedOrLocked)
        }
        let sourcePageCount = document.pageCount
        guard sourcePageCount >= 1 else { return .failure(.invalidInput) }
        switch PDFPageInsertCore.plan(
            targetPageCount: targetPageCount,
            sourcePageCount: sourcePageCount,
            spec: spec, at: at) {
        case .failure(let coreFailure):
            return .failure(Failure(coreFailure))
        case .success(let plan):
            return .success((sourceURL, document, plan))
        }
    }

    private static func validatedSourceURL(_ rawPath: String) -> Result<URL, Failure> {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else {
            return .failure(.invalidInput)
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let standardized = URL(fileURLWithPath: expanded).standardizedFileURL
        guard !standardized.path.isEmpty else { return .failure(.invalidInput) }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: standardized.path, isDirectory: &isDirectory) else {
            return .failure(.notFound)
        }
        if isDirectory.boolValue { return .failure(.notFound) }
        guard standardized.pathExtension.lowercased() == "pdf" else {
            return .failure(.unsupportedType)
        }
        let resolved = canonicalURL(standardized)
        guard fm.fileExists(atPath: resolved.path) else { return .failure(.notFound) }
        let values = try? resolved.resourceValues(
            forKeys: [.isRegularFileKey, .isReadableKey, .fileSizeKey])
        if values?.isRegularFile == false { return .failure(.notFound) }
        if values?.isReadable == false { return .failure(.invalidInput) }
        if let size = values?.fileSize, size > PDFPageInsertCore.maxSourceFileBytes {
            return .failure(.tooLarge)
        }
        guard fm.isReadableFile(atPath: resolved.path) else {
            return .failure(.invalidInput)
        }
        return .success(resolved)
    }

    // MARK: - 路径同源

    private static func canonicalURL(_ url: URL) -> URL {
        let fm = FileManager.default
        let standardized = url.standardizedFileURL
        if fm.fileExists(atPath: standardized.path) {
            return standardized.resolvingSymlinksInPath().standardizedFileURL
        }
        let parent = standardized.deletingLastPathComponent()
        let resolvedParent = parent.resolvingSymlinksInPath().standardizedFileURL
        return resolvedParent.appendingPathComponent(standardized.lastPathComponent)
            .standardizedFileURL
    }

    private static func sameFile(_ a: URL, _ b: URL) -> Bool {
        let pathA = canonicalURL(a).path
        let pathB = canonicalURL(b).path
        if pathA.caseInsensitiveCompare(pathB) == .orderedSame { return true }
        let fm = FileManager.default
        guard let attrsA = try? fm.attributesOfItem(atPath: pathA),
              let attrsB = try? fm.attributesOfItem(atPath: pathB),
              let numberA = attrsA[.systemFileNumber] as? NSNumber,
              let numberB = attrsB[.systemFileNumber] as? NSNumber,
              let systemA = attrsA[.systemNumber] as? NSNumber,
              let systemB = attrsB[.systemNumber] as? NSNumber else {
            return false
        }
        return numberA == numberB && systemA == systemB
    }

    // MARK: - 保存预检 / 备份 / 回读

    private struct TargetBackup {
        var targetURL: URL
        var backupURL: URL?
        var existed: Bool
    }

    private static func prepareTargetBackup(_ target: URL)
        -> Result<TargetBackup, Failure> {
        let fm = FileManager.default
        let path = target.path
        guard !path.isEmpty else { return .failure(.noTargetFile) }
        var isDirectory: ObjCBool = false
        let exists = fm.fileExists(atPath: path, isDirectory: &isDirectory)
        if exists && isDirectory.boolValue { return .failure(.writeFailed) }
        let parent = target.deletingLastPathComponent()
        var parentIsDirectory: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &parentIsDirectory),
              parentIsDirectory.boolValue else {
            return .failure(.writeFailed)
        }
        guard fm.isWritableFile(atPath: parent.path) else {
            return .failure(.writeFailed)
        }
        if exists {
            guard fm.isReadableFile(atPath: path), fm.isWritableFile(atPath: path) else {
                return .failure(.writeFailed)
            }
            let backupURL = parent.appendingPathComponent(
                ".\(target.lastPathComponent).o18-\(UUID().uuidString).bak")
            do {
                try fm.copyItem(at: target, to: backupURL)
            } catch {
                return .failure(.writeFailed)
            }
            return .success(TargetBackup(targetURL: target,
                                         backupURL: backupURL, existed: true))
        }
        return .success(TargetBackup(targetURL: target, backupURL: nil, existed: false))
    }

    private static func discardBackup(_ backup: TargetBackup) {
        if let backupURL = backup.backupURL {
            try? FileManager.default.removeItem(at: backupURL)
        }
    }

    private static func restoreTarget(_ backup: TargetBackup) {
        let fm = FileManager.default
        if backup.existed, let backupURL = backup.backupURL {
            if fm.fileExists(atPath: backup.targetURL.path) {
                try? fm.removeItem(at: backup.targetURL)
            }
            do {
                try fm.copyItem(at: backupURL, to: backup.targetURL)
                try? fm.removeItem(at: backupURL)
            } catch {
                if !fm.fileExists(atPath: backup.targetURL.path) {
                    try? fm.moveItem(at: backupURL, to: backup.targetURL)
                }
            }
        } else if !backup.existed {
            try? fm.removeItem(at: backup.targetURL)
        }
    }

    private static func verifySaved(target: URL, source: PDFDocument,
                                    plan: PDFPageInsertCore.Plan) -> Bool {
        guard let saved = PDFDocument(url: target),
              saved.pageCount == plan.resultPageCount,
              saved.pageCount == plan.targetPageCount + plan.sourceIndices.count else {
            return false
        }
        for (offset, sourceIndex) in plan.sourceIndices.enumerated() {
            let destinationIndex = plan.insertionIndex + offset
            guard destinationIndex >= 0, destinationIndex < saved.pageCount,
                  let sourcePage = source.page(at: sourceIndex),
                  let savedPage = saved.page(at: destinationIndex) else {
                return false
            }
            let sourceBounds = sourcePage.bounds(for: .mediaBox)
            let savedBounds = savedPage.bounds(for: .mediaBox)
            guard abs(sourceBounds.width - savedBounds.width) <= 0.5,
                  abs(sourceBounds.height - savedBounds.height) <= 0.5,
                  normalizedRotation(sourcePage.rotation)
                    == normalizedRotation(savedPage.rotation) else {
                return false
            }
            let sourceText = compactText(sourcePage.string)
            if !sourceText.isEmpty, compactText(savedPage.string) != sourceText {
                return false
            }
        }
        return true
    }

    private static func normalizedRotation(_ rotation: Int) -> Int {
        ((rotation % 360) + 360) % 360
    }

    private static func compactText(_ text: String?) -> String {
        guard let text else { return "" }
        return String(text.unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0)
        })
    }
}
