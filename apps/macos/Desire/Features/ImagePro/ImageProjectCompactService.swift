import CryptoKit
import Foundation

/// `.desimage` 工程整理副本服务（v0.9.42 I-13）。
///
/// 源工程只读；扫描/复制/校验在后台执行，只把 manifest 与期望图层/蒙版
/// 复制到新包，临时目录通过 exact 校验后才原子安装；覆盖已有输出先备份，
/// 失败恢复旧目录。
@MainActor
enum ImageProjectCompactService {
    struct Orphan: Equatable, Sendable {
        var path: String
        var bytes: Int64

        var bridgeJSON: [String: Any] {
            ["path": path, "bytes": Int(bytes)]
        }
    }

    struct PreviewData: Equatable, Sendable {
        var path: String
        var layerCount: Int
        var expectedCount: Int
        var keptCount: Int
        var orphanFiles: [Orphan]
        var orphanCount: Int
        var orphanBytes: Int64
        var totalBytes: Int64
        var alreadyCompact: Bool
        var truncated: Bool

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "path": path,
                "layerCount": layerCount,
                "expectedCount": expectedCount,
                "keptCount": keptCount,
                "orphanCount": orphanCount,
                "orphanBytes": Int(orphanBytes),
                "totalBytes": Int(totalBytes),
                "alreadyCompact": alreadyCompact,
                "truncated": truncated,
                "orphanFiles": orphanFiles.map(\.bridgeJSON),
            ]
        }
    }

    struct ApplyReceipt: Equatable, Sendable {
        var source: String
        var output: String
        var keptFiles: Int
        var removedFiles: Int
        var removedBytes: Int64
        var totalBytes: Int64
        var alreadyCompact: Bool
        var files: [String]
        var warnings: [String]

        var bridgeJSON: [String: Any] {
            [
                "ok": true,
                "source": source,
                "output": output,
                "keptFiles": keptFiles,
                "removedFiles": removedFiles,
                "removedBytes": Int(removedBytes),
                "totalBytes": Int(totalBytes),
                "alreadyCompact": alreadyCompact,
                "files": files,
                "warnings": warnings,
                "verified": true,
            ]
        }
    }

    private struct ScannedPackage: Sendable {
        var manifest: ImageEditorProjectManifest
        var scan: ImageProjectCompactCore.Scan
        var presentFiles: [String: Int64]
    }

    private enum CopyFailure: Error {
        case failure(ImageProjectCompactCore.Failure)
    }

    private nonisolated static func resolve(_ raw: String) -> URL {
        URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardizedFileURL
    }

    private nonisolated static func cleanPath(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func enumeratePackage(_ root: URL)
        -> Result<(files: [String: Int64], symlinks: Set<String>),
                  ImageProjectCompactCore.Failure> {
        let fm = FileManager.default
        let rootPath = root.standardizedFileURL.path
        let privatePrefix = "/private" + (rootPath.hasSuffix("/") ? rootPath : rootPath + "/")
        guard let enumerator = fm.enumerator(
            at: URL(fileURLWithPath: rootPath, isDirectory: true),
            includingPropertiesForKeys: [
                .isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey, .fileSizeKey,
            ],
            options: []) else {
            return .failure(.invalidPackage)
        }
        var files: [String: Int64] = [:]
        var symlinks = Set<String>()
        var total: Int64 = 0
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        for case let url as URL in enumerator {
            let rawPath = url.path
            let normalizedPath = rawPath.hasPrefix(privatePrefix)
                ? String(rawPath.dropFirst("/private".count)) : rawPath
            guard normalizedPath.hasPrefix(prefix) else { return .failure(.invalidPackage) }
            let relative = String(normalizedPath.dropFirst(prefix.count))
            guard ImageProjectCompactCore.safeRelativePath(relative) != nil else {
                return .failure(.invalidPackage)
            }
            guard let values = try? url.resourceValues(forKeys: [
                .isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey, .fileSizeKey,
            ]) else {
                return .failure(.invalidPackage)
            }
            if values.isSymbolicLink == true {
                symlinks.insert(relative)
                enumerator.skipDescendants()
                continue
            }
            if values.isDirectory == true { continue }
            guard values.isRegularFile == true else {
                return .failure(.invalidPackage)
            }
            if files.count >= ImageProjectCompactCore.maxFiles {
                return .failure(.tooLarge)
            }
            let size = Int64(values.fileSize ?? 0)
            guard size >= 0 else { return .failure(.invalidPackage) }
            if size > ImageProjectCompactCore.maxTotalBytes
                || total > ImageProjectCompactCore.maxTotalBytes - size {
                return .failure(.tooLarge)
            }
            total += size
            files[relative] = size
        }
        if !symlinks.isEmpty { return .failure(.symlinkRejected) }
        return .success((files, symlinks))
    }

    private nonisolated static func loadManifest(_ root: URL)
        -> Result<ImageEditorProjectManifest, ImageProjectCompactCore.Failure> {
        let url = root.appendingPathComponent(ImageEditorProjectManifest.FileLayout.manifest)
        guard !ImageProjectCompactCore.isSymlink(url) else { return .failure(.symlinkRejected) }
        guard let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(
                ImageEditorProjectManifest.self, from: data) else {
            return .failure(.invalidPackage)
        }
        guard ImageProjectSaveCore.validateManifest(manifest) == nil else {
            return .failure(.invalidPackage)
        }
        return .success(manifest)
    }

    private nonisolated static func scanPackage(_ root: URL)
        -> Result<ScannedPackage, ImageProjectCompactCore.Failure> {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir) else {
            return .failure(.projectNotFound)
        }
        guard isDir.boolValue else { return .failure(.projectNotFound) }
        guard !ImageProjectCompactCore.isSymlink(root) else {
            return .failure(.invalidPackage)
        }
        let enumerated: (files: [String: Int64], symlinks: Set<String>)
        switch enumeratePackage(root) {
        case .failure(let error): return .failure(error)
        case .success(let value): enumerated = value
        }
        let manifest: ImageEditorProjectManifest
        switch loadManifest(root) {
        case .failure(let error): return .failure(error)
        case .success(let value): manifest = value
        }
        switch ImageProjectCompactCore.scan(
            manifest: manifest, presentFiles: enumerated.files,
            symlinks: enumerated.symlinks) {
        case .failure(let error): return .failure(error)
        case .success(let scan):
            return .success(ScannedPackage(
                manifest: manifest, scan: scan, presentFiles: enumerated.files))
        }
    }

    private nonisolated static func previewSync(_ path: String)
        -> Result<PreviewData, ImageProjectCompactCore.Failure> {
        let clean = cleanPath(path)
        guard !clean.isEmpty else { return .failure(.invalidInput) }
        let root = resolve(clean)
        let scanned: ScannedPackage
        switch scanPackage(root) {
        case .failure(let error): return .failure(error)
        case .success(let value): scanned = value
        }
        let scan = scanned.scan
        let orphans = scan.orphanFiles.map { relative in
            Orphan(path: relative, bytes: max(0, scanned.presentFiles[relative] ?? 0))
        }
        return .success(PreviewData(
            path: root.path,
            layerCount: scanned.manifest.layers.count,
            expectedCount: scan.keptFiles.count,
            keptCount: scan.keptFiles.count,
            orphanFiles: orphans,
            orphanCount: scan.orphanCount,
            orphanBytes: scan.orphanBytes,
            totalBytes: scan.totalBytes,
            alreadyCompact: scan.alreadyCompact,
            truncated: scan.truncated))
    }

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

    private nonisolated static func copyFileVerified(from source: URL, to destination: URL) throws -> Int64 {
        let fm = FileManager.default
        guard !ImageProjectCompactCore.isSymlink(source) else {
            throw ImageProjectCompactCore.Failure.symlinkRejected
        }
        guard let values = try? source.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
            values.isRegularFile == true, values.isSymbolicLink != true,
            let fileSize = values.fileSize else {
            throw ImageProjectCompactCore.Failure.invalidPackage
        }
        let expectedSize = Int64(fileSize)
        guard expectedSize >= 0 else { throw ImageProjectCompactCore.Failure.invalidPackage }
        guard let sourceHandle = try? FileHandle(forReadingFrom: source) else {
            throw ImageProjectCompactCore.Failure.writeFailed
        }
        defer { try? sourceHandle.close() }
        guard fm.createFile(atPath: destination.path, contents: nil, attributes: nil) else {
            throw ImageProjectCompactCore.Failure.writeFailed
        }
        guard let destinationHandle = try? FileHandle(forWritingTo: destination) else {
            throw ImageProjectCompactCore.Failure.writeFailed
        }
        var hasher = SHA256()
        var copied: Int64 = 0
        do {
            while true {
                let chunk = try sourceHandle.read(upToCount: 1024 * 1024) ?? Data()
                if chunk.isEmpty { break }
                hasher.update(data: chunk)
                try destinationHandle.write(contentsOf: chunk)
                copied += Int64(chunk.count)
            }
            try destinationHandle.close()
        } catch {
            try? destinationHandle.close()
            throw ImageProjectCompactCore.Failure.writeFailed
        }
        guard copied == expectedSize else {
            throw ImageProjectCompactCore.Failure.verificationFailed
        }
        let sourceHash = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard let attributes = try? fm.attributesOfItem(atPath: destination.path),
              let writtenSize = (attributes[.size] as? NSNumber)?.int64Value,
              writtenSize == copied,
              let writtenHash = sha256File(destination),
              writtenHash == sourceHash else {
            throw ImageProjectCompactCore.Failure.verificationFailed
        }
        return copied
    }

    private nonisolated static func applySync(path: String, output: String, overwrite: Bool)
        -> Result<ApplyReceipt, ImageProjectCompactCore.Failure> {
        let cleanPathText = cleanPath(path)
        let cleanOutput = cleanPath(output)
        guard !cleanPathText.isEmpty, !cleanOutput.isEmpty else {
            return .failure(.invalidInput)
        }
        let root = resolve(cleanPathText)
        let scanned: ScannedPackage
        switch scanPackage(root) {
        case .failure(let error): return .failure(error)
        case .success(let value): scanned = value
        }
        let rawOutput = resolve(cleanOutput)
        let outURL: URL
        switch ImageProjectCompactCore.validateOutput(
            source: root, output: rawOutput, overwrite: overwrite) {
        case .failure(let error): return .failure(error)
        case .success(let value): outURL = value
        }
        let fm = FileManager.default
        let parent = outURL.deletingLastPathComponent()
        let temp = parent.appendingPathComponent(
            ".\(outURL.lastPathComponent).compact-\(UUID().uuidString)",
            isDirectory: true)
        do {
            try fm.createDirectory(at: temp, withIntermediateDirectories: true)
            var outputBytes: Int64 = 0
            for relative in scanned.scan.keptFiles {
                guard ImageProjectCompactCore.safeRelativePath(relative) != nil else {
                    throw ImageProjectCompactCore.Failure.invalidPackage
                }
                let sourceFile = root.appendingPathComponent(relative)
                let destinationFile = temp.appendingPathComponent(relative)
                let destinationParent = destinationFile.deletingLastPathComponent()
                do {
                    try fm.createDirectory(at: destinationParent,
                                           withIntermediateDirectories: true)
                } catch {
                    throw ImageProjectCompactCore.Failure.writeFailed
                }
                let copied: Int64
                do {
                    copied = try copyFileVerified(from: sourceFile, to: destinationFile)
                } catch let error as ImageProjectCompactCore.Failure {
                    throw error
                } catch {
                    throw ImageProjectCompactCore.Failure.writeFailed
                }
                outputBytes += copied
                guard outputBytes <= ImageProjectCompactCore.maxTotalBytes else {
                    throw ImageProjectCompactCore.Failure.tooLarge
                }
            }
            guard ImageProjectPackageService.inspectPackage(temp, exact: true).valid else {
                throw ImageProjectCompactCore.Failure.verificationFailed
            }
            var backupURL: URL?
            if fm.fileExists(atPath: outURL.path) {
                guard overwrite else { throw ImageProjectCompactCore.Failure.outputExists }
                let backup = parent.appendingPathComponent(
                    ".\(outURL.lastPathComponent).backup-\(UUID().uuidString)",
                    isDirectory: true)
                do {
                    try fm.moveItem(at: outURL, to: backup)
                } catch {
                    throw ImageProjectCompactCore.Failure.writeFailed
                }
                backupURL = backup
            }
            do {
                try fm.moveItem(at: temp, to: outURL)
            } catch {
                if let backupURL { try? fm.moveItem(at: backupURL, to: outURL) }
                throw ImageProjectCompactCore.Failure.writeFailed
            }
            guard ImageProjectPackageService.inspectPackage(outURL, exact: true).valid else {
                try? fm.removeItem(at: outURL)
                if let backupURL { try? fm.moveItem(at: backupURL, to: outURL) }
                throw ImageProjectCompactCore.Failure.verificationFailed
            }
            if let backupURL { try? fm.removeItem(at: backupURL) }
            return .success(ApplyReceipt(
                source: root.path,
                output: outURL.path,
                keptFiles: scanned.scan.keptFiles.count,
                removedFiles: scanned.scan.orphanCount,
                removedBytes: scanned.scan.orphanBytes,
                totalBytes: outputBytes,
                alreadyCompact: scanned.scan.alreadyCompact,
                files: scanned.scan.keptFiles,
                warnings: []))
        } catch let error as ImageProjectCompactCore.Failure {
            try? fm.removeItem(at: temp)
            return .failure(error)
        } catch {
            try? fm.removeItem(at: temp)
            return .failure(.writeFailed)
        }
    }

    static func preview(path: String) async -> Result<PreviewData, ImageProjectCompactCore.Failure> {
        await Task.detached(priority: .userInitiated) {
            previewSync(path)
        }.value
    }

    static func apply(path: String, output: String, overwrite: Bool)
        async -> Result<ApplyReceipt, ImageProjectCompactCore.Failure> {
        await Task.detached(priority: .userInitiated) {
            applySync(path: path, output: output, overwrite: overwrite)
        }.value
    }

    static func failurePayload(_ error: ImageProjectCompactCore.Failure) -> [String: Any] {
        ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)"]
    }
}
