import Foundation

/// VideoPro 工程保存/恢复与备份历史服务（v0.9.41 V-13）。
///
/// 保存事务：编码+回读 → 临时文件+回读 → 轮换 `.bak` 到 3 代历史 → 原子替换目标
/// → 替换后回读（失败回滚旧数据）。只碰 `.dtl` 目标/`.bak`/隐藏历史目录，不改素材。
@MainActor
enum VideoProjectSaveService {
    struct ListedBackup: Identifiable, Equatable, Sendable {
        var id: String
        var savedAt: Date
        var bytes: Int
        var sha256: String
        var reason: String
        var kind: String
        var valid: Bool
        var errorCode: String?
    }

    struct RestoreResult: Equatable, Sendable {
        var project: TimelineCore.Project
        var receipt: VideoProjectSaveCore.Receipt
    }

    static func message(for error: VideoProjectSaveCore.SaveError) -> String {
        switch error {
        case .invalidInput: return String(localized: "Invalid project backup input.")
        case .invalidExtension: return String(localized: "Project files must use the .dtl extension.")
        case .invalidPath: return String(localized: "The project path is invalid or not writable.")
        case .tooLarge: return String(localized: "The project is larger than the 64 MB limit.")
        case .encodeFailed: return String(localized: "Could not encode the project.")
        case .targetCorrupt: return String(localized: "The target project file is corrupted. Confirm replacement to keep a copy.")
        case .writeFailed: return String(localized: "Could not write the project file.")
        case .verificationFailed: return String(localized: "Project verification failed after writing.")
        case .confirmRequired: return String(localized: "Confirmation is required.")
        case .backupNotFound: return String(localized: "The project backup was not found.")
        case .invalidBackup: return String(localized: "The project backup is invalid or corrupted.")
        case .restoreFailed: return String(localized: "Could not restore the project backup.")
        }
    }

    private static func atlasTempURL(for target: URL) -> URL {
        target.deletingLastPathComponent().appendingPathComponent(
            ".\(target.lastPathComponent).save-\(UUID().uuidString).tmp")
    }

    private static func atomicWrite(_ data: Data, to url: URL) -> Bool {
        let fm = FileManager.default
        let temp = url.deletingLastPathComponent().appendingPathComponent(
            ".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        do {
            try data.write(to: temp, options: .atomic)
            guard let verify = try? Data(contentsOf: temp), verify == data else {
                try? fm.removeItem(at: temp)
                return false
            }
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: url)
            }
            return true
        } catch {
            try? fm.removeItem(at: temp)
            return false
        }
    }

    private static func stageTemp(_ data: Data, expectedSHA: String,
                                  target: URL) -> Result<URL, VideoProjectSaveCore.SaveError> {
        let fm = FileManager.default
        let temp = atlasTempURL(for: target)
        do {
            try data.write(to: temp, options: .atomic)
        } catch {
            return .failure(.writeFailed)
        }
        guard let verify = try? Data(contentsOf: temp) else {
            try? fm.removeItem(at: temp)
            return .failure(.writeFailed)
        }
        guard verify == data, VideoProjectSaveCore.sha256Hex(verify) == expectedSHA,
              case .success = VideoProjectSaveCore.decodeValidate(verify) else {
            try? fm.removeItem(at: temp)
            return .failure(.verificationFailed)
        }
        return .success(temp)
    }

    private static func installTemp(_ temp: URL, to target: URL) -> Bool {
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: target.path) {
                _ = try fm.replaceItemAt(target, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: target)
            }
            return true
        } catch {
            try? fm.removeItem(at: temp)
            return false
        }
    }

    private static func verifyTarget(_ target: URL, expectedSHA: String) -> Bool {
        guard let data = try? Data(contentsOf: target),
              VideoProjectSaveCore.sha256Hex(data) == expectedSHA,
              case .success = VideoProjectSaveCore.decodeValidate(data) else {
            return false
        }
        return true
    }

    private static func historyFileURLs(_ dir: URL) -> [URL] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir,
                                                       includingPropertiesForKeys: nil) else {
            return []
        }
        return files.filter {
            $0.pathExtension.lowercased() == "dtl"
                && VideoProjectSaveCore.parseHistoryID($0.lastPathComponent) != nil
        }
    }

    private static func pruneHistory(_ dir: URL, keep: Int = VideoProjectSaveCore.maxHistoryEntries) {
        let sorted = historyFileURLs(dir).sorted { a, b in
            let da = VideoProjectSaveCore.parseHistoryID(a.lastPathComponent) ?? .distantPast
            let db = VideoProjectSaveCore.parseHistoryID(b.lastPathComponent) ?? .distantPast
            if da != db { return da > db }
            return a.lastPathComponent > b.lastPathComponent
        }
        for url in sorted.dropFirst(max(0, keep)) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func validateTarget(_ raw: String) -> Result<URL, VideoProjectSaveCore.SaveError> {
        VideoProjectSaveCore.validateTarget(raw)
    }

    static func save(target raw: String,
                     project: TimelineCore.Project,
                     allowReplaceCorrupt: Bool = false,
                     now: Date = Date()) -> Result<VideoProjectSaveCore.Receipt, VideoProjectSaveCore.SaveError> {
        let url: URL
        switch VideoProjectSaveCore.validateTarget(raw) {
        case .success(let value): url = value
        case .failure(let error): return .failure(error)
        }
        let data: Data
        let sha: String
        switch VideoProjectSaveCore.encodeValidated(project) {
        case .success(let encoded):
            data = encoded.data
            sha = encoded.sha
        case .failure(let error):
            return .failure(error)
        }

        let fm = FileManager.default
        let exists = fm.fileExists(atPath: url.path)
        var oldData: Data?
        var oldValid = false
        var oldCorrupt = false
        if exists {
            guard let existing = try? Data(contentsOf: url) else { return .failure(.writeFailed) }
            oldData = existing
            if case .success = VideoProjectSaveCore.decodeValidate(existing) {
                oldValid = true
            } else {
                oldCorrupt = true
            }
            if oldCorrupt && !allowReplaceCorrupt { return .failure(.targetCorrupt) }
        }

        let temp: URL
        switch stageTemp(data, expectedSHA: sha, target: url) {
        case .success(let value): temp = value
        case .failure(let error): return .failure(error)
        }

        var warnings: [String] = []
        var backupPath: String?
        var historyID: String?
        if let oldData, oldValid || oldCorrupt {
            if oldCorrupt { warnings.append("previous-target-corrupt") }
            let bakURL = VideoProjectSaveCore.backupURL(for: url)
            let historyDir = VideoProjectSaveCore.historyDirectory(for: url)
            var createdHistory: URL?
            if fm.fileExists(atPath: bakURL.path) {
                guard let bakData = try? Data(contentsOf: bakURL) else {
                    try? fm.removeItem(at: temp)
                    return .failure(.writeFailed)
                }
                do {
                    try fm.createDirectory(at: historyDir, withIntermediateDirectories: true)
                } catch {
                    try? fm.removeItem(at: temp)
                    return .failure(.writeFailed)
                }
                let id = "backup-\(VideoProjectSaveCore.stamp(for: now))-\(UUID().uuidString.lowercased())"
                let destination = historyDir.appendingPathComponent(id + ".dtl")
                guard atomicWrite(bakData, to: destination) else {
                    try? fm.removeItem(at: temp)
                    return .failure(.writeFailed)
                }
                createdHistory = destination
                historyID = id
            }
            guard atomicWrite(oldData, to: bakURL) else {
                if let createdHistory { try? fm.removeItem(at: createdHistory) }
                try? fm.removeItem(at: temp)
                return .failure(.writeFailed)
            }
            backupPath = bakURL.path
            pruneHistory(historyDir)
        }

        guard installTemp(temp, to: url) else {
            return .failure(.writeFailed)
        }
        guard verifyTarget(url, expectedSHA: sha) else {
            if let oldData {
                if !atomicWrite(oldData, to: url) {
                    return .failure(.writeFailed)
                }
            } else {
                try? fm.removeItem(at: url)
            }
            return .failure(.verificationFailed)
        }
        return .success(VideoProjectSaveCore.Receipt(
            target: url.path, bytes: data.count, sha256: sha,
            backupPath: backupPath, historyID: historyID, warnings: warnings))
    }

    static func listBackups(target raw: String) -> Result<[ListedBackup], VideoProjectSaveCore.SaveError> {
        let url: URL
        switch VideoProjectSaveCore.validateTarget(raw) {
        case .success(let value): url = value
        case .failure(let error): return .failure(error)
        }
        let fm = FileManager.default
        var result: [ListedBackup] = []
        let bakURL = VideoProjectSaveCore.backupURL(for: url)
        if fm.fileExists(atPath: bakURL.path) {
            let attrs = try? fm.attributesOfItem(atPath: bakURL.path)
            let modified = (attrs?[.modificationDate] as? Date) ?? Date()
            if let data = try? Data(contentsOf: bakURL) {
                let valid: Bool
                switch VideoProjectSaveCore.decodeValidate(data) {
                case .success: valid = true
                case .failure: valid = false
                }
                result.append(ListedBackup(
                    id: "bak", savedAt: modified, bytes: data.count,
                    sha256: VideoProjectSaveCore.sha256Hex(data),
                    reason: "backup", kind: "bak", valid: valid,
                    errorCode: valid ? nil : "decode-failed"))
            } else {
                result.append(ListedBackup(
                    id: "bak", savedAt: modified, bytes: 0, sha256: "",
                    reason: "backup", kind: "bak", valid: false,
                    errorCode: "unreadable"))
            }
        }
        let dir = VideoProjectSaveCore.historyDirectory(for: url)
        let history = historyFileURLs(dir).map { file -> ListedBackup in
            let base = file.deletingPathExtension().lastPathComponent
            let attrs = try? fm.attributesOfItem(atPath: file.path)
            let modified = (attrs?[.modificationDate] as? Date) ?? Date()
            let savedAt = VideoProjectSaveCore.parseHistoryID(base) ?? modified
            let reason = base.hasPrefix("pre-restore-") ? "restore" : "save"
            guard let data = try? Data(contentsOf: file) else {
                return ListedBackup(id: base, savedAt: savedAt, bytes: 0, sha256: "",
                                    reason: reason, kind: "history", valid: false,
                                    errorCode: "unreadable")
            }
            let valid: Bool
            switch VideoProjectSaveCore.decodeValidate(data) {
            case .success: valid = true
            case .failure: valid = false
            }
            return ListedBackup(
                id: base, savedAt: savedAt, bytes: data.count,
                sha256: VideoProjectSaveCore.sha256Hex(data), reason: reason,
                kind: "history", valid: valid,
                errorCode: valid ? nil : "decode-failed")
        }.sorted { a, b in
            if a.savedAt != b.savedAt { return a.savedAt > b.savedAt }
            return a.id < b.id
        }
        result.append(contentsOf: history)
        return .success(result)
    }

    static func restore(target raw: String, entryID: String, confirm: Bool,
                        now: Date = Date()) -> Result<RestoreResult, VideoProjectSaveCore.SaveError> {
        guard confirm else { return .failure(.confirmRequired) }
        let url: URL
        switch VideoProjectSaveCore.validateTarget(raw) {
        case .success(let value): url = value
        case .failure(let error): return .failure(error)
        }
        let fm = FileManager.default
        let id = entryID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !id.contains("/"), !id.contains("\\"), !id.contains("..") else {
            return .failure(.invalidInput)
        }
        let sourceURL: URL
        if id == "bak" {
            sourceURL = VideoProjectSaveCore.backupURL(for: url)
        } else {
            let name = id.lowercased().hasSuffix(".dtl") ? id : id + ".dtl"
            guard VideoProjectSaveCore.parseHistoryID(name) != nil,
                  name == (name as NSString).lastPathComponent else {
                return .failure(.invalidBackup)
            }
            sourceURL = VideoProjectSaveCore.historyDirectory(for: url)
                .appendingPathComponent(name)
        }
        guard fm.fileExists(atPath: sourceURL.path) else {
            return .failure(.backupNotFound)
        }
        guard let backupData = try? Data(contentsOf: sourceURL) else {
            return .failure(.invalidBackup)
        }
        let backupProject: TimelineCore.Project
        switch VideoProjectSaveCore.decodeValidate(backupData) {
        case .success(let project): backupProject = project
        case .failure: return .failure(.invalidBackup)
        }
        let backupSHA = VideoProjectSaveCore.sha256Hex(backupData)

        var currentData: Data?
        var currentValid = false
        var currentCorrupt = false
        if fm.fileExists(atPath: url.path) {
            guard let data = try? Data(contentsOf: url) else { return .failure(.writeFailed) }
            currentData = data
            if case .success = VideoProjectSaveCore.decodeValidate(data) {
                currentValid = true
            } else {
                currentCorrupt = true
            }
        }
        var warnings: [String] = []
        var backupPath: String?
        var historyID: String?
        if currentValid, let currentData {
            let dir = VideoProjectSaveCore.historyDirectory(for: url)
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            } catch {
                return .failure(.writeFailed)
            }
            let preID = "pre-restore-\(VideoProjectSaveCore.stamp(for: now))-\(UUID().uuidString.lowercased())"
            let destination = dir.appendingPathComponent(preID + ".dtl")
            guard atomicWrite(currentData, to: destination) else {
                return .failure(.writeFailed)
            }
            historyID = preID
            pruneHistory(dir)
        } else if currentCorrupt {
            warnings.append("previous-target-corrupt")
        }

        let temp: URL
        switch stageTemp(backupData, expectedSHA: backupSHA, target: url) {
        case .success(let value): temp = value
        case .failure(let error): return .failure(error)
        }
        guard installTemp(temp, to: url) else {
            return .failure(.writeFailed)
        }
        guard verifyTarget(url, expectedSHA: backupSHA) else {
            if let currentData {
                if !atomicWrite(currentData, to: url) {
                    return .failure(.writeFailed)
                }
            } else {
                try? fm.removeItem(at: url)
            }
            return .failure(.verificationFailed)
        }
        if currentCorrupt, let currentData {
            let bakURL = VideoProjectSaveCore.backupURL(for: url)
            if atomicWrite(currentData, to: bakURL) { backupPath = bakURL.path }
        }
        let receipt = VideoProjectSaveCore.Receipt(
            target: url.path, bytes: backupData.count, sha256: backupSHA,
            backupPath: backupPath, historyID: historyID, warnings: warnings)
        return .success(RestoreResult(project: backupProject, receipt: receipt))
    }
}
