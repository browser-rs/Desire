import Foundation

/// `.desimage` 工程整理副本纯逻辑（v0.9.42 I-13，Foundation-only 进 harness）。
///
/// 只执行预期集合判定、孤儿/缺失/符号链接统计与输出路径守卫；
/// 不读位图内容、不复制文件、不修改源工程。
nonisolated enum ImageProjectCompactCore {
    static let maxFiles = 5000
    static let maxTotalBytes: Int64 = 2 * 1024 * 1024 * 1024
    static let maxListedOrphans = 200

    struct Scan: Equatable, Sendable {
        var keptFiles: [String]
        var orphanFiles: [String]
        var missingFiles: [String]
        var symlinkFiles: [String]
        var orphanCount: Int
        var orphanBytes: Int64
        var totalBytes: Int64
        var alreadyCompact: Bool
        var truncated: Bool
    }

    enum Failure: String, Swift.Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case projectNotFound = "project-not-found"
        case invalidPackage = "invalid-package"
        case missingFiles = "missing-files"
        case symlinkRejected = "symlink-rejected"
        case invalidOutput = "invalid-output"
        case outputExists = "output-exists"
        case tooLarge = "too-large"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
    }

    static func scan(manifest: ImageEditorProjectManifest,
                     presentFiles: [String: Int64],
                     symlinks: Set<String>) -> Result<Scan, Failure> {
        guard ImageProjectSaveCore.validateManifest(manifest) == nil else {
            return .failure(.invalidPackage)
        }
        if !symlinks.isEmpty { return .failure(.symlinkRejected) }
        let expected = ImageProjectSaveCore.expectedSet(for: manifest).files
        for path in expected where safeRelativePath(path) == nil {
            return .failure(.invalidPackage)
        }
        for path in presentFiles.keys where safeRelativePath(path) == nil {
            return .failure(.invalidPackage)
        }
        let missing = expected.subtracting(presentFiles.keys).sorted()
        if !missing.isEmpty { return .failure(.missingFiles) }
        var total: Int64 = 0
        for (_, raw) in presentFiles {
            let bytes = max(0, raw)
            if total > maxTotalBytes || bytes > maxTotalBytes - total {
                return .failure(.tooLarge)
            }
            total += bytes
        }
        if presentFiles.count > maxFiles { return .failure(.tooLarge) }
        let orphanPaths = presentFiles.keys.filter { !expected.contains($0) }.sorted()
        var orphanBytes: Int64 = 0
        for path in orphanPaths {
            let bytes = max(0, presentFiles[path] ?? 0)
            if orphanBytes > maxTotalBytes || bytes > maxTotalBytes - orphanBytes {
                return .failure(.tooLarge)
            }
            orphanBytes += bytes
        }
        let listed = Array(orphanPaths.prefix(maxListedOrphans))
        let kept = expected.sorted()
        return .success(Scan(
            keptFiles: kept,
            orphanFiles: listed,
            missingFiles: [],
            symlinkFiles: [],
            orphanCount: orphanPaths.count,
            orphanBytes: orphanBytes,
            totalBytes: total,
            alreadyCompact: orphanPaths.isEmpty,
            truncated: orphanPaths.count > maxListedOrphans))
    }

    static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    static func validateOutput(source: URL, output: URL, overwrite: Bool)
        -> Result<URL, Failure> {
        let sourceURL = source.standardizedFileURL
        let outputURL = output.standardizedFileURL
        guard outputURL.lastPathComponent.isEmpty == false,
              !outputURL.lastPathComponent.hasPrefix("."),
              outputURL.pathExtension.lowercased() == ImageEditorProjectManifest.packageExtension else {
            return .failure(.invalidOutput)
        }
        if outputURL.path == sourceURL.path { return .failure(.invalidOutput) }
        if outputURL.path.hasPrefix(sourceURL.path + "/") { return .failure(.invalidOutput) }
        if sourceURL.path.hasPrefix(outputURL.path + "/") { return .failure(.invalidOutput) }
        if outputURL.pathExtension.lowercased() == "bak"
            || outputURL.lastPathComponent.lowercased().hasSuffix(".bak") {
            return .failure(.invalidOutput)
        }
        let historyDir = sourceURL.deletingLastPathComponent()
            .appendingPathComponent(".\(sourceURL.lastPathComponent).history",
                                    isDirectory: true).standardizedFileURL.path
        let historyPrefix = historyDir.hasSuffix("/") ? historyDir : historyDir + "/"
        if outputURL.path == historyDir || outputURL.path.hasPrefix(historyPrefix) {
            return .failure(.invalidOutput)
        }
        let fm = FileManager.default
        let parent = outputURL.deletingLastPathComponent()
        if isSymlink(parent) { return .failure(.invalidOutput) }
        var parentIsDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &parentIsDir),
              parentIsDir.boolValue else {
            return .failure(.invalidOutput)
        }
        if isSymlink(outputURL) { return .failure(.invalidOutput) }
        if fm.fileExists(atPath: outputURL.path) {
            guard let values = try? outputURL.resourceValues(forKeys: [
                .isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey]),
                values.isSymbolicLink != true, values.isDirectory == true else {
                return .failure(.invalidOutput)
            }
            if !overwrite { return .failure(.outputExists) }
        }
        return .success(outputURL)
    }

    /// 合法相对包路径：拒绝绝对路径、`.`/`..`、空组件与 NUL。
    static func safeRelativePath(_ raw: String) -> String? {
        guard !raw.isEmpty, !raw.hasPrefix("/"), !raw.contains("\0") else { return nil }
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        for part in parts {
            if part.isEmpty || part == "." || part == ".." { return nil }
        }
        return raw
    }
}
