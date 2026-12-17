import CryptoKit
import Foundation

/// 渠道交付包只读校验服务（v0.9.37 V-09）。
/// 绝不写入/修复交付包；deep=true 流式 SHA-256，支持任务取消。
@MainActor
enum VideoDeliveryVerifyService {
    private static func failure(_ code: String, _ message: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)", "message": message]
    }

    private static func referencedPaths(_ manifest: VideoChannelExportCore.Manifest) -> [String] {
        var paths = Set<String>()
        for record in manifest.records where record.status == "done" {
            if !record.file.isEmpty { paths.insert(record.file) }
            for cover in record.coverFiles {
                if !cover.path.isEmpty { paths.insert(cover.path) }
            }
        }
        for sidecar in manifest.sidecars ?? [] where sidecar.status == "done" {
            if !sidecar.file.isEmpty { paths.insert(sidecar.file) }
        }
        return paths.sorted()
    }

    private static func hasSymlinkComponent(root: URL, relativePath: String) -> Bool {
        let parts = relativePath.split(separator: "/").map(String.init)
        guard !parts.contains(".."), !parts.contains(".") else { return true }
        var current = root
        for part in parts {
            current.appendPathComponent(part)
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: current.path)) != nil {
                return true
            }
            if (try? current.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
                return true
            }
        }
        return false
    }

    private struct HashResult: Sendable {
        var hex: String
        var bytes: Int64
    }

    private static func streamSHA256(_ url: URL) async throws -> HashResult {
        try await Task.detached(priority: .utility) {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var hasher = SHA256()
            var total: Int64 = 0
            while true {
                try Task.checkCancellation()
                guard let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty else {
                    break
                }
                hasher.update(data: chunk)
                total += Int64(chunk.count)
            }
            let hex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            return HashResult(hex: hex, bytes: total)
        }.value
    }

    private static func fileFact(root: URL, relativePath: String,
                                 deep: Bool) async -> (fact: VideoDeliveryVerifyCore.FileFact, cancelled: Bool) {
        guard VideoDeliveryVerifyCore.safeRelativePath(relativePath) else {
            return (.init(exists: false), false)
        }
        if hasSymlinkComponent(root: root, relativePath: relativePath) {
            return (.init(exists: false, bytes: 0, isSymlink: true), false)
        }
        let url = root.appendingPathComponent(relativePath)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
              !isDir.boolValue else {
            return (.init(exists: false), false)
        }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard values?.isRegularFile == true, values?.isSymbolicLink != true else {
            if values?.isSymbolicLink == true {
                return (.init(exists: false, bytes: 0, isSymlink: true), false)
            }
            return (.init(exists: false), false)
        }
        let size = Int64(values?.fileSize ?? 0)
        guard deep else {
            return (.init(exists: true, bytes: size, isSymlink: false, sha256: nil), false)
        }
        do {
            let hash = try await streamSHA256(url)
            return (.init(exists: true, bytes: Int64(hash.bytes), isSymlink: false,
                          sha256: hash.hex), false)
        } catch is CancellationError {
            return (.init(exists: true, bytes: size), true)
        } catch {
            return (.init(exists: true, bytes: size, isSymlink: false, sha256: nil), false)
        }
    }

    static func verify(directory rawDirectory: String, deep: Bool = true) async -> [String: Any] {
        let raw = (rawDirectory as NSString).expandingTildeInPath
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return failure("invalid-input", "directory is required")
        }
        let root = URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir),
              isDir.boolValue else {
            return failure("not-found", "Directory does not exist")
        }
        let manifestURL = root.appendingPathComponent("manifest.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            return failure("manifest-not-found", "manifest.json not found in directory")
        }
        guard let data = try? Data(contentsOf: manifestURL) else {
            return failure("manifest-invalid", "manifest.json is unreadable")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let manifest = try? decoder.decode(VideoChannelExportCore.Manifest.self, from: data) else {
            return failure("manifest-invalid", "manifest.json is not a valid channel export manifest")
        }
        var facts: [String: VideoDeliveryVerifyCore.FileFact] = [:]
        for path in referencedPaths(manifest) {
            if Task.isCancelled { return failure("cancelled", "Verification cancelled") }
            let result = await fileFact(root: root, relativePath: path, deep: deep)
            if result.cancelled { return failure("cancelled", "Verification cancelled") }
            facts[path] = result.fact
        }
        let report = VideoDeliveryVerifyCore.verify(
            manifest: manifest, files: facts, deep: deep)
        var out = report.bridgeJSON
        out["directory"] = root.path
        out["manifestPath"] = manifestURL.path
        out["ok"] = report.ok
        return out
    }
}
