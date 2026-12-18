import CryptoKit
import Foundation
import os

/// VideoPro 工程素材自包含收集包服务（v0.9.38 V-10）。
///
/// collect 只写新目录（临时目录 + 回读校验后改名，不覆盖输出/不改源素材）；
/// verify 只读；loadProjectData 只读校验并返回映射到包内素材的工程数据。
nonisolated enum VideoProjectPackService {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                                    category: "video-project-pack")
    private static let chunkSize = 1_048_576

    struct PackError: Error, Equatable, Sendable {
        var code: String
        var message: String
    }

    private static func failure(_ code: String, _ message: String,
                                extra: [String: Any] = [:]) -> [String: Any] {
        var out: [String: Any] = ["ok": false, "code": code,
                                  "error": "Error: \(code)", "message": message]
        for (key, value) in extra { out[key] = value }
        return out
    }

    private static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    private static func streamHash(path: String) -> (bytes: Int64, sha256: String)? {
        guard let handle = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)) else {
            return nil
        }
        defer { try? handle.close() }
        var hasher = SHA256()
        var total: Int64 = 0
        do {
            while true {
                if Task.isCancelled { return nil }
                guard let chunk = try handle.read(upToCount: chunkSize) else { break }
                if chunk.isEmpty { break }
                hasher.update(data: chunk)
                total += Int64(chunk.count)
            }
        } catch {
            return nil
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return (total, digest)
    }

    private static func copyAndHash(from source: URL, to part: URL) -> Result<(Int64, String), PackError> {
        let fm = FileManager.default
        guard fm.createFile(atPath: part.path, contents: nil) else {
            return .failure(.init(code: "write-failed", message: "Could not create temporary file"))
        }
        guard let input = try? FileHandle(forReadingFrom: source),
              let output = try? FileHandle(forWritingTo: part) else {
            return .failure(.init(code: "read-failed", message: "Could not open source or temporary file"))
        }
        defer {
            try? input.close()
            try? output.close()
        }
        var hasher = SHA256()
        var total: Int64 = 0
        do {
            while true {
                if Task.isCancelled {
                    return .failure(.init(code: "cancelled", message: "Pack cancelled"))
                }
                guard let chunk = try input.read(upToCount: chunkSize) else { break }
                if chunk.isEmpty { break }
                hasher.update(data: chunk)
                try output.write(contentsOf: chunk)
                total += Int64(chunk.count)
            }
        } catch {
            return .failure(.init(code: "read-failed", message: error.localizedDescription))
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return .success((total, digest))
    }

    // MARK: - Collect

    static func collect(projectData: Data, output rawOutput: String) -> [String: Any] {
        guard let project = try? JSONDecoder().decode(TimelineCore.Project.self, from: projectData) else {
            return failure("invalid-project", "Project could not be encoded")
        }
        let trimmed = (rawOutput as NSString).expandingTildeInPath
        guard !trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return failure("invalid-input", "output path is required")
        }
        let fm = FileManager.default
        let outputURL = URL(fileURLWithPath: trimmed, isDirectory: true).standardizedFileURL
        let parentURL = outputURL.deletingLastPathComponent()
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: parentURL.path, isDirectory: &isDir), isDir.boolValue else {
            return failure("invalid-input", "output parent directory does not exist")
        }
        guard !fm.fileExists(atPath: outputURL.path) else {
            return failure("output-exists", "Output path already exists")
        }
        let references = VideoProjectPackCore.gatherReferences(project: project)
        guard references.count <= VideoProjectPackCore.maxReferences else {
            return failure("too-many-references", "Project references more than \(VideoProjectPackCore.maxReferences) files")
        }
        var missing: [String] = []
        var unreadable: [String] = []
        var inputs: [(reference: VideoProjectPackCore.ReferenceInput, url: URL)] = []
        var declaredBytes: Int64 = 0
        for reference in references {
            let url = URL(fileURLWithPath: reference.originalPath)
            var refIsDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &refIsDir) else {
                missing.append(reference.originalPath)
                continue
            }
            guard !refIsDir.boolValue, !isSymlink(url) || !refIsDir.boolValue else {
                unreadable.append(reference.originalPath)
                continue
            }
            guard fm.isReadableFile(atPath: url.path) else {
                unreadable.append(reference.originalPath)
                continue
            }
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                declaredBytes += Int64(size)
            }
            inputs.append((reference, url))
        }
        if !missing.isEmpty || !unreadable.isEmpty {
            var extra: [String: Any] = [:]
            if !missing.isEmpty { extra["missing"] = missing }
            if !unreadable.isEmpty { extra["unreadable"] = unreadable }
            let code = !missing.isEmpty ? "missing-media" : "unreadable-media"
            return failure(code, "Some project references are missing or unreadable", extra: extra)
        }
        if let values = try? parentURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let available = values.volumeAvailableCapacityForImportantUsage, available > 0,
           Int64(available) < declaredBytes + 64 * 1024 * 1024 {
            return failure("insufficient-space", "Not enough free space for project pack")
        }

        let projectSHA = VideoProjectPackCore.sha256Hex(projectData)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let now = Date()
        let name = outputURL.lastPathComponent
        let tempURL = parentURL.appendingPathComponent(".\(name).tmp-\(UUID().uuidString)",
                                                       isDirectory: true)
        do {
            let filesTemp = tempURL.appendingPathComponent("files", isDirectory: true)
            try fm.createDirectory(at: filesTemp, withIntermediateDirectories: true)
            var packedFiles: [VideoProjectPackCore.PackedFile] = []
            var packedBytes: [String: Int64] = [:]
            var packedHashes: [String: String] = [:]
            for input in inputs {
                let part = filesTemp.appendingPathComponent(".part-\(UUID().uuidString)")
                let result = copyAndHash(from: input.url, to: part)
                let bytes: Int64
                let digest: String
                switch result {
                case .failure(let error):
                    try? fm.removeItem(at: part)
                    throw error
                case .success(let value):
                    bytes = value.0
                    digest = value.1
                }
                let packed = VideoProjectPackCore.packedPath(
                    sha256: digest, originalPath: input.reference.originalPath)
                let dest = tempURL.appendingPathComponent(packed)
                try fm.createDirectory(at: dest.deletingLastPathComponent(),
                                       withIntermediateDirectories: true)
                if fm.fileExists(atPath: dest.path) {
                    try fm.removeItem(at: part)
                } else {
                    try fm.moveItem(at: part, to: dest)
                    packedBytes[packed] = bytes
                    packedHashes[packed] = digest
                }
                packedFiles.append(VideoProjectPackCore.PackedFile(
                    kind: input.reference.kind,
                    originalPath: input.reference.originalPath,
                    packedPath: packed, bytes: bytes, sha256: digest))
            }
            packedFiles.sort { $0.originalPath < $1.originalPath }
            let totalBytes = packedBytes.values.reduce(Int64(0)) { $0 + $1 }
            let manifest = VideoProjectPackCore.Manifest(
                schema: VideoProjectPackCore.schema, createdAt: now, appVersion: version,
                projectTitle: project.title, projectSHA256: projectSHA,
                totalBytes: totalBytes, files: packedFiles)
            guard let manifestData = VideoProjectPackCore.encodeManifest(manifest) else {
                throw PackError(code: "write-failed", message: "Could not encode manifest")
            }
            try projectData.write(to: tempURL.appendingPathComponent("project.dtl"), options: .atomic)
            try manifestData.write(to: tempURL.appendingPathComponent("manifest.json"), options: .atomic)

            // 独立回读核验（含每个 packed 文件 SHA-256）。
            var observations: [String: VideoProjectPackCore.FileObservation] = [:]
            for file in packedFiles {
                let url = tempURL.appendingPathComponent(file.packedPath)
                guard let meta = streamHash(path: url.path) else {
                    throw PackError(code: "verification-failed", message: "Could not read back \(file.packedPath)")
                }
                observations[file.packedPath] = .init(
                    exists: true, bytes: meta.bytes, sha256: meta.sha256, unsafe: false)
            }
            let projectBack = try Data(contentsOf: tempURL.appendingPathComponent("project.dtl"))
            let report = VideoProjectPackCore.verify(
                manifest: manifest, projectData: projectBack,
                observations: observations, deep: true)
            guard report.ok else {
                throw PackError(code: "verification-failed",
                                message: report.issues.first?.code ?? "verification-failed")
            }
            guard !fm.fileExists(atPath: outputURL.path) else {
                throw PackError(code: "output-exists", message: "Output path already exists")
            }
            try fm.moveItem(at: tempURL, to: outputURL)
            log.info("video project pack written: \(packedFiles.count) refs, \(totalBytes) bytes")
            let filesJSON: [[String: Any]] = packedFiles.map { file in
                ["kind": file.kind, "originalPath": file.originalPath,
                 "packedPath": file.packedPath, "bytes": file.bytes, "sha256": file.sha256]
            }
            return ["ok": true, "folderPath": outputURL.path,
                    "manifestPath": outputURL.appendingPathComponent("manifest.json").path,
                    "projectSHA256": projectSHA, "fileCount": packedFiles.count,
                    "packedFileCount": packedBytes.count,
                    "totalBytes": totalBytes, "files": filesJSON]
        } catch let error as PackError {
            try? fm.removeItem(at: tempURL)
            return failure(error.code, error.message)
        } catch {
            try? fm.removeItem(at: tempURL)
            return failure("write-failed", error.localizedDescription)
        }
    }

    // MARK: - Verify / load

    private static func extraPaths(in directory: URL, manifest: VideoProjectPackCore.Manifest?) -> [String] {
        let fm = FileManager.default
        let knownTop: Set<String> = ["manifest.json", "project.dtl", "files", ".DS_Store"]
        var extras: [String] = []
        if let names = try? fm.contentsOfDirectory(atPath: directory.path) {
            for name in names where !knownTop.contains(name) {
                extras.append(name)
            }
        }
        if let manifest {
            let known = Set(manifest.files.map { ($0.packedPath as NSString).lastPathComponent })
            let filesDir = directory.appendingPathComponent("files")
            if let names = try? fm.contentsOfDirectory(atPath: filesDir.path) {
                for name in names where !known.contains(name) && !name.hasPrefix(".") {
                    extras.append("files/\(name)")
                }
            }
        }
        return extras.sorted()
    }

    static func verifyReport(directory rawDirectory: String, deep: Bool = true)
        -> VideoProjectPackCore.VerifyReport {
        let trimmed = (rawDirectory as NSString).expandingTildeInPath
        guard !trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return VideoProjectPackCore.makeReport(issues: [
                .init(severity: .error, code: "invalid-input", path: "", detail: "directory is required")
            ])
        }
        let directory = URL(fileURLWithPath: trimmed, isDirectory: true).standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir) else {
            return VideoProjectPackCore.makeReport(issues: [
                .init(severity: .error, code: "not-found", path: directory.path, detail: "directory does not exist")
            ])
        }
        guard isDir.boolValue else {
            return VideoProjectPackCore.makeReport(issues: [
                .init(severity: .error, code: "not-directory", path: directory.path, detail: "path is not a directory")
            ])
        }
        let manifestURL = directory.appendingPathComponent("manifest.json")
        if isSymlink(manifestURL) {
            return VideoProjectPackCore.makeReport(issues: [
                .init(severity: .error, code: "unsafe-path", path: "manifest.json", detail: "manifest is a symlink")
            ])
        }
        guard let manifestData = try? Data(contentsOf: manifestURL) else {
            return VideoProjectPackCore.makeReport(issues: [
                .init(severity: .error, code: "manifest-not-found", path: "manifest.json", detail: "manifest.json is missing")
            ])
        }
        guard let manifest = VideoProjectPackCore.decodeManifest(manifestData) else {
            return VideoProjectPackCore.makeReport(issues: [
                .init(severity: .error, code: "manifest-invalid", path: "manifest.json", detail: "manifest.json is invalid")
            ])
        }
        let projectURL = directory.appendingPathComponent("project.dtl")
        if isSymlink(projectURL) {
            return VideoProjectPackCore.makeReport(issues: [
                .init(severity: .error, code: "unsafe-path", path: "project.dtl", detail: "project.dtl is a symlink")
            ], schema: manifest.schema, checkedFiles: manifest.files.count)
        }
        guard let projectData = try? Data(contentsOf: projectURL) else {
            return VideoProjectPackCore.makeReport(issues: [
                .init(severity: .error, code: "missing-file", path: "project.dtl", detail: "project.dtl is missing")
            ], schema: manifest.schema, checkedFiles: manifest.files.count)
        }
        var observations: [String: VideoProjectPackCore.FileObservation] = [:]
        let filesDir = directory.appendingPathComponent("files", isDirectory: true)
        let filesDirUnsafe = isSymlink(filesDir)
        for packed in Set(manifest.files.map(\.packedPath)) {
            guard VideoProjectPackCore.validatePackedPath(packed) else { continue }
            let url = directory.appendingPathComponent(packed)
            let unsafe = filesDirUnsafe || isSymlink(url)
            var fileIsDir: ObjCBool = false
            let exists = fm.fileExists(atPath: url.path, isDirectory: &fileIsDir)
            guard exists, !fileIsDir.boolValue else {
                observations[packed] = .init(exists: false, bytes: nil, sha256: nil, unsafe: unsafe)
                continue
            }
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let bytes = (attrs?[.size] as? NSNumber)?.int64Value
            let hash = deep ? streamHash(path: url.path)?.sha256 : nil
            observations[packed] = .init(exists: true, bytes: bytes, sha256: hash, unsafe: unsafe)
        }
        let extras = extraPaths(in: directory, manifest: manifest)
        return VideoProjectPackCore.verify(
            manifest: manifest, projectData: projectData,
            observations: observations, deep: deep, extraPaths: extras)
    }

    /// 只读校验（deep=true）并把工程引用映射为包内绝对路径；返回编码后的工程数据。
    static func loadProjectData(directory rawDirectory: String) -> Result<Data, PackError> {
        let report = verifyReport(directory: rawDirectory, deep: true)
        guard report.ok else {
            return .failure(.init(code: report.issues.first(where: { $0.severity == .error })?.code
                                    ?? "verification-failed",
                                  message: "Project pack did not verify"))
        }
        let directory = URL(fileURLWithPath: (rawDirectory as NSString).expandingTildeInPath,
                            isDirectory: true).standardizedFileURL
        guard let manifestData = try? Data(contentsOf: directory.appendingPathComponent("manifest.json")),
              let manifest = VideoProjectPackCore.decodeManifest(manifestData),
              let projectData = try? Data(contentsOf: directory.appendingPathComponent("project.dtl")),
              let project = try? JSONDecoder().decode(TimelineCore.Project.self, from: projectData) else {
            return .failure(.init(code: "mapping-failed", message: "Pack project could not be decoded"))
        }
        guard let remapped = VideoProjectPackCore.remap(
            project: project, manifest: manifest, packRoot: directory) else {
            return .failure(.init(code: "mapping-failed", message: "Project references could not be mapped"))
        }
        guard let data = try? JSONEncoder().encode(remapped) else {
            return .failure(.init(code: "mapping-failed", message: "Mapped project could not be encoded"))
        }
        return .success(data)
    }
}
