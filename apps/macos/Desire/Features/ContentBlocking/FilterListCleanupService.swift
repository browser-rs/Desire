import Foundation

/// 过滤订阅规则清洗服务错误码（桥与 UI 共用；消息不含规则正文/用户路径）。
nonisolated enum FilterListCleanupServiceError: String, Swift.Error, Equatable, Sendable {
    case invalidInput = "invalid-input"
    case inputTooLarge = "input-too-large"
    case outputTooLarge = "output-too-large"
    case emptyInput = "empty-input"
    case noRulesKept = "no-rules-kept"
    case unsupportedEncoding = "unsupported-encoding"
    case writeFailed = "write-failed"
    case outputExists = "output-exists"
    case verificationFailed = "verification-failed"
    case compileFailed = "compile-failed"
    case planNotFound = "plan-not-found"
    case stalePreview = "stale-preview"
    case confirmRequired = "confirm-required"
    case listNotFound = "list-not-found"

    static func from(_ failure: FilterListCleanupCore.Failure) -> FilterListCleanupServiceError {
        FilterListCleanupServiceError(rawValue: failure.rawValue) ?? .invalidInput
    }

    var code: String { rawValue }

    var message: String {
        switch self {
        case .invalidInput: return "invalid cleanup input"
        case .inputTooLarge: return "input is too large (max 5 MB / 200000 lines)"
        case .outputTooLarge: return "cleaned output is too large (max 5 MB / 200000 lines)"
        case .emptyInput: return "input is empty"
        case .noRulesKept: return "no usable rules would remain"
        case .unsupportedEncoding: return "could not read text encoding (expected UTF-8 or UTF-16)"
        case .writeFailed: return "could not write the cleaned rules"
        case .outputExists: return "output file already exists"
        case .verificationFailed: return "cleaned output verification failed"
        case .compileFailed: return "the cleaned rules could not be compiled"
        case .planNotFound: return "cleanup plan not found or expired"
        case .stalePreview: return "the source changed since preview"
        case .confirmRequired: return "confirm=true is required"
        case .listNotFound: return "filter list not found"
        }
    }
}

/// 过滤订阅规则清洗计划/安全另存服务（v0.9.44 B-15）。
///
/// preview 只读源（自定义/内置列表已有缓存 raw、本地文件或内联文本），绝不联网，
/// 计划只在内存保留 10 分钟并绑定源内容 hash。apply 写新 `.txt`（临时写→回读
/// 字节/行数一致→原子移入；已有目标无 overwrite 拒绝；overwrite 先 `.bak` 并在
/// 失败时恢复）；`saveAsCustomList` 通过 `FilterListStore.importCustomList` 新建
/// 本地自定义列表并立即保持禁用，不替换原列表、不改历史与现网规则。
@MainActor
final class FilterListCleanupService {
    static let shared = FilterListCleanupService()
    static let maxPlans = 24

    struct PreviewResult: Equatable, Sendable {
        var planID: String
        var source: FilterListCleanupCore.Source
        var sourceKind: String
        var sourceID: String?
        var sourcePath: String?
        var sourceName: String
        var sourceBytes: Int
        var sourceLineCount: Int
        var options: FilterListCleanupCore.Options
        var report: FilterListCleanupCore.Report
        var createdAt: Date
        var expiresAt: Date
    }

    struct FileApplyResult: Equatable, Sendable {
        var planID: String
        var outputPath: String
        var bytes: Int
        var lineCount: Int
        var overwritten: Bool
        var backupPath: String?
        var warnings: [String]
    }

    struct ListApplyResult: Equatable, Sendable {
        var planID: String
        var listID: String
        var listName: String
        var compiled: Bool
        var ruleCount: Int?
        var compileError: String?
        var warning: String?
        var warnings: [String]
    }

    private struct StoredPlan {
        let preview: PreviewResult
        let sourceHash: String
        let sourceFilePath: String?
    }

    private struct LoadedSource {
        let text: String
        let data: Data
        let name: String
        let sourceID: String?
        let sourcePath: String?
        let sourceFilePath: String?
    }

    private var plans: [String: StoredPlan] = [:]

    private init() {}

    // MARK: - Preview

    func preview(_ source: FilterListCleanupCore.Source,
                 options: FilterListCleanupCore.Options = FilterListCleanupCore.Options(),
                 now: Date = Date())
        -> Result<PreviewResult, FilterListCleanupServiceError> {
        prunePlans(now: now)
        let loaded: LoadedSource
        switch loadSource(source) {
        case .failure(let error): return .failure(error)
        case .success(let value): loaded = value
        }
        let report: FilterListCleanupCore.Report
        switch FilterListCleanupCore.clean(loaded.text, options: options) {
        case .failure(let failure): return .failure(.from(failure))
        case .success(let value): report = value
        }
        let planID = "cleanup-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let hash = FilterListHistoryCore.sha256Hex(loaded.data)
        let expiresAt = now.addingTimeInterval(FilterListCleanupCore.planLifetime)
        let result = PreviewResult(
            planID: planID,
            source: source,
            sourceKind: source.kind,
            sourceID: loaded.sourceID,
            sourcePath: loaded.sourcePath,
            sourceName: loaded.name,
            sourceBytes: loaded.data.count,
            sourceLineCount: report.stats.inputLines,
            options: options,
            report: report,
            createdAt: now,
            expiresAt: expiresAt)
        plans[planID] = StoredPlan(preview: result, sourceHash: hash,
                                   sourceFilePath: loaded.sourceFilePath)
        prunePlans(now: now)
        return .success(result)
    }

    // MARK: - Clear

    /// 计划绑定预览时的选项；apply 若携带不同 options 应视为 stale-preview。
    func planOptions(_ planID: String) -> FilterListCleanupCore.Options? {
        plans[planID]?.preview.options
    }

    func clearPlan(_ planID: String) -> Result<Void, FilterListCleanupServiceError> {
        guard !planID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.invalidInput)
        }
        guard plans.removeValue(forKey: planID) != nil else {
            return .failure(.planNotFound)
        }
        return .success(())
    }

    // MARK: - Apply file

    func applyFile(planID: String, outputPath: String? = nil, overwrite: Bool = false,
                   confirm: Bool, now: Date = Date())
        -> Result<FileApplyResult, FilterListCleanupServiceError> {
        guard confirm else { return .failure(.confirmRequired) }
        guard let stored = plans[planID] else { return .failure(.planNotFound) }
        guard freshness(stored, now: now) == .fresh else {
            plans.removeValue(forKey: planID)
            return .failure(.stalePreview)
        }
        let destination: URL
        switch resolveOutputURL(stored: stored, rawOutputPath: outputPath) {
        case .failure(let error): return .failure(error)
        case .success(let url): destination = url
        }

        let fm = FileManager.default
        let destPath = destination.path
        let existed = fm.fileExists(atPath: destPath)
        if existed && !overwrite { return .failure(.outputExists) }

        let cleanedText = stored.preview.report.cleanedText
        let expectedData = Data(cleanedText.utf8)
        let expectedLines = FilterListCleanupCore.lineCount(of: cleanedText)
        guard expectedData.count <= FilterListCleanupCore.maxOutputBytes,
              expectedLines == stored.preview.report.stats.kept else {
            return .failure(.verificationFailed)
        }

        let parent = destination.deletingLastPathComponent()
        let tempURL = parent.appendingPathComponent(
            ".\(destination.lastPathComponent).tmp-\(UUID().uuidString)")
        let backupURL = parent.appendingPathComponent(destination.lastPathComponent + ".bak")
        var originalData: Data?
        var backupCreated = false

        func cleanupTemp() {
            try? fm.removeItem(at: tempURL)
        }
        func restoreOriginal(installed: Bool) {
            if let originalData, existed {
                try? originalData.write(to: destination, options: .atomic)
            } else if installed {
                try? fm.removeItem(at: destination)
            }
            if backupCreated {
                try? fm.removeItem(at: backupURL)
                backupCreated = false
            }
        }

        do {
            try expectedData.write(to: tempURL, options: [])
            let readBack = try Data(contentsOf: tempURL)
            guard readBack == expectedData,
                  let readText = String(data: readBack, encoding: .utf8),
                  readText == cleanedText,
                  FilterListCleanupCore.lineCount(of: readText) == expectedLines else {
                cleanupTemp()
                return .failure(.verificationFailed)
            }

            if existed {
                guard !Self.isSymlink(backupURL.path),
                      let original = try? Data(contentsOf: destination) else {
                    cleanupTemp()
                    return .failure(.writeFailed)
                }
                originalData = original
                try original.write(to: backupURL, options: .atomic)
                backupCreated = true
                let backupRead = try Data(contentsOf: backupURL)
                guard backupRead == original else {
                    cleanupTemp()
                    try? fm.removeItem(at: backupURL)
                    backupCreated = false
                    return .failure(.verificationFailed)
                }
            }

            do {
                if existed {
                    _ = try fm.replaceItemAt(destination, withItemAt: tempURL)
                } else {
                    try fm.moveItem(at: tempURL, to: destination)
                }
            } catch {
                cleanupTemp()
                restoreOriginal(installed: false)
                return .failure(.writeFailed)
            }

            guard let finalData = try? Data(contentsOf: destination),
                  finalData == expectedData,
                  let finalText = String(data: finalData, encoding: .utf8),
                  finalText == cleanedText,
                  FilterListCleanupCore.lineCount(of: finalText) == expectedLines else {
                restoreOriginal(installed: true)
                return .failure(.verificationFailed)
            }

            let postState = FilterListCleanupCore.planState(
                sourceHash: stored.sourceHash, currentHash: currentSourceHash(stored),
                expiresAt: stored.preview.expiresAt, now: now)
            guard postState == .fresh else {
                restoreOriginal(installed: true)
                plans.removeValue(forKey: planID)
                return .failure(.stalePreview)
            }

            return .success(FileApplyResult(
                planID: planID, outputPath: destPath,
                bytes: expectedData.count, lineCount: expectedLines,
                overwritten: existed,
                backupPath: backupCreated ? backupURL.path : nil,
                warnings: stored.preview.report.warnings))
        } catch {
            cleanupTemp()
            restoreOriginal(installed: false)
            return .failure(.writeFailed)
        }
    }

    // MARK: - Apply as new local custom list

    func applyList(planID: String, name: String? = nil, confirm: Bool,
                   now: Date = Date()) async
        -> Result<ListApplyResult, FilterListCleanupServiceError> {
        guard confirm else { return .failure(.confirmRequired) }
        guard let stored = plans[planID] else { return .failure(.planNotFound) }
        guard freshness(stored, now: now) == .fresh else {
            plans.removeValue(forKey: planID)
            return .failure(.stalePreview)
        }

        let requested: String
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            switch FilterListCore.validateName(name) {
            case .success(let value): requested = value
            case .failure: return .failure(.invalidInput)
            }
        } else {
            let fallback = stored.preview.sourceName + " (Cleaned)"
            if case .success(let value) = FilterListCore.validateName(fallback) {
                requested = value
            } else {
                requested = "Cleaned rules"
            }
        }
        let unique = FilterListCleanupCore.uniqueName(
            base: requested, existing: FilterListStore.shared.lists.map(\.name))
        let cleanedText = stored.preview.report.cleanedText
        let data = Data(cleanedText.utf8)
        let fileName = FilterListCleanupCore.suggestedOutputName(stored.preview.sourceName)

        let imported = await FilterListStore.shared.importCustomList(
            name: unique, text: data, fileName: fileName)
        guard imported.created else {
            let message = (imported.error ?? "").lowercased()
            return .failure(message.contains("write") ? .writeFailed : .invalidInput)
        }
        // importCustomList 默认启用并分发新列表；这里立即关闭：只保留新定义与
        // raw/编译结果，不改变现网拦截行为、不替换原列表。
        FilterListStore.shared.setEnabled(false, for: imported.id)

        let postState = FilterListCleanupCore.planState(
            sourceHash: stored.sourceHash, currentHash: currentSourceHash(stored),
            expiresAt: stored.preview.expiresAt, now: now)
        guard postState == .fresh else {
            _ = await FilterListStore.shared.removeCustomList(id: imported.id)
            plans.removeValue(forKey: planID)
            return .failure(.stalePreview)
        }

        var warnings = stored.preview.report.warnings
        var warning: String?
        var compileError: String?
        if !imported.compiled {
            warning = "compile-failed"
            warnings.append("compile-failed")
            compileError = imported.error ?? "Compilation failed"
        }
        return .success(ListApplyResult(
            planID: planID, listID: imported.id, listName: imported.name,
            compiled: imported.compiled, ruleCount: imported.ruleCount,
            compileError: compileError, warning: warning, warnings: warnings))
    }

    // MARK: - Source loading

    private func loadSource(_ source: FilterListCleanupCore.Source)
        -> Result<LoadedSource, FilterListCleanupServiceError> {
        switch source {
        case .list(let id):
            guard !id.isEmpty, FilterListHistoryCore.validListID(id) else {
                return .failure(.invalidInput)
            }
            guard let list = FilterListStore.shared.lists.first(where: { $0.id == id }) else {
                return .failure(.listNotFound)
            }
            let path = StorageRoot.directory
                .appendingPathComponent("filters", isDirectory: true)
                .appendingPathComponent("\(id).txt")
                .path
            switch loadLocalFile(path: path) {
            case .failure(let error): return .failure(error)
            case .success(let loaded):
                return .success(LoadedSource(
                    text: loaded.text, data: loaded.data, name: list.name,
                    sourceID: id, sourcePath: nil, sourceFilePath: loaded.path))
            }
        case .file(let rawPath):
            switch loadLocalFile(path: rawPath) {
            case .failure(let error): return .failure(error)
            case .success(let loaded):
                return .success(LoadedSource(
                    text: loaded.text, data: loaded.data, name: loaded.name,
                    sourceID: nil, sourcePath: loaded.path,
                    sourceFilePath: loaded.path))
            }
        case .text(let text):
            let data = Data(text.utf8)
            guard data.count <= FilterListCleanupCore.maxInputBytes else {
                return .failure(.inputTooLarge)
            }
            return .success(LoadedSource(
                text: text, data: data, name: String(localized: "Inline rules"),
                sourceID: nil, sourcePath: nil, sourceFilePath: nil))
        }
    }

    private func loadLocalFile(path rawPath: String)
        -> Result<(text: String, data: Data, path: String, name: String),
                  FilterListCleanupServiceError> {
        guard let path = Self.normalizedLocalPath(rawPath) else {
            return .failure(.invalidInput)
        }
        let url = URL(fileURLWithPath: path)
        let fm = FileManager.default
        guard !Self.isSymlink(path) else { return .failure(.invalidInput) }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
            return .failure(.invalidInput)
        }
        if let attrs = try? fm.attributesOfItem(atPath: path),
           let size = attrs[.size] as? NSNumber,
           size.intValue > FilterListCleanupCore.maxInputBytes {
            return .failure(.inputTooLarge)
        }
        guard let data = try? Data(contentsOf: url) else { return .failure(.invalidInput) }
        if data.count > FilterListCleanupCore.maxInputBytes { return .failure(.inputTooLarge) }
        let text: String
        switch FilterListCore.validateLocalText(data) {
        case .success(let value):
            text = value
        case .failure(let failure):
            switch failure {
            case .fileTooLarge: return .failure(.inputTooLarge)
            case .emptyFile: return .failure(.emptyInput)
            case .invalidEncoding: return .failure(.unsupportedEncoding)
            case .htmlNotAllowed: return .failure(.invalidInput)
            default: return .failure(.invalidInput)
            }
        }
        let name = url.lastPathComponent.isEmpty ? "rules.txt" : url.lastPathComponent
        return .success((text: text, data: data, path: path, name: name))
    }

    // MARK: - Plan freshness / output / paths

    private func freshness(_ stored: StoredPlan, now: Date) -> FilterListCleanupCore.PlanState {
        FilterListCleanupCore.planState(
            sourceHash: stored.sourceHash,
            currentHash: currentSourceHash(stored),
            expiresAt: stored.preview.expiresAt,
            now: now)
    }

    private func currentSourceHash(_ stored: StoredPlan) -> String? {
        switch stored.preview.source {
        case .text(let text):
            return FilterListHistoryCore.sha256Hex(Data(text.utf8))
        case .list(let id):
            guard FilterListStore.shared.lists.contains(where: { $0.id == id }) else {
                return nil
            }
            guard let path = stored.sourceFilePath,
                  let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
                return nil
            }
            return FilterListHistoryCore.sha256Hex(data)
        case .file:
            guard let path = stored.sourceFilePath,
                  let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
                return nil
            }
            return FilterListHistoryCore.sha256Hex(data)
        }
    }

    private func prunePlans(now: Date = Date()) {
        let expired = plans.compactMap { id, plan -> String? in
            now > plan.preview.expiresAt ? id : nil
        }
        for id in expired { plans.removeValue(forKey: id) }
        if plans.count > Self.maxPlans {
            let ordered = plans.sorted { $0.value.preview.createdAt < $1.value.preview.createdAt }
            for (id, _) in ordered.prefix(plans.count - Self.maxPlans) {
                plans.removeValue(forKey: id)
            }
        }
    }

    private func resolveOutputURL(stored: StoredPlan, rawOutputPath: String?)
        -> Result<URL, FilterListCleanupServiceError> {
        let destination: URL
        if let rawOutputPath {
            guard let normalized = Self.normalizedLocalPath(rawOutputPath) else {
                return .failure(.invalidInput)
            }
            destination = URL(fileURLWithPath: normalized)
            guard destination.pathExtension.lowercased() == "txt" else {
                return .failure(.invalidInput)
            }
            let parent = destination.deletingLastPathComponent()
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: parent.path, isDirectory: &isDir),
                  isDir.boolValue else {
                return .failure(.invalidInput)
            }
            if Self.isSymlink(parent.path) && parent.path != "/tmp" && parent.path != "/var" {
                return .failure(.invalidInput)
            }
        } else {
            let directory = StorageRoot.requiredDownloadsDirectory
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            destination = directory.appendingPathComponent(
                FilterListCleanupCore.suggestedOutputName(stored.preview.sourceName))
        }
        if let sourcePath = stored.sourceFilePath,
           Self.sameFileLocation(destination.path, sourcePath) {
            return .failure(.invalidInput)
        }
        if Self.isSymlink(destination.path) { return .failure(.invalidInput) }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: destination.path, isDirectory: &isDir),
           isDir.boolValue {
            return .failure(.invalidInput)
        }
        return .success(destination)
    }

    private nonisolated static func normalizedLocalPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0"), !trimmed.contains("://") else {
            return nil
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        guard (expanded as NSString).isAbsolutePath else { return nil }
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    private nonisolated static func isSymlink(_ path: String) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil
    }

    private nonisolated static func sameFileLocation(_ a: String, _ b: String) -> Bool {
        let ua = URL(fileURLWithPath: a).standardizedFileURL
        let ub = URL(fileURLWithPath: b).standardizedFileURL
        if ua.path == ub.path { return true }
        return ua.resolvingSymlinksInPath().path == ub.resolvingSymlinksInPath().path
    }
}
