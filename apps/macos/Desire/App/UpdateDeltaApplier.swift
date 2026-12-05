import CryptoKit
import Foundation

/// **差量回放**（v0.8.94 件 2）：把清单应用到"已装包的一份克隆"上。
///
/// 调用方负责：下载并校验差量包、解包、解码清单、克隆当前 bundle。这里只做文件级
/// 回放，每一步都核对指纹——任何不符都抛错，让调用方回退全量更新（宁可多下 57MB，
/// 不可装出半个包）。最终还有代码签名校验兜底（多文件/少文件/内容不对都过不了）。
nonisolated enum UpdateDeltaApplier {

    enum ApplyError: LocalizedError {
        case unsafePath(String)
        case baselineMismatch(String)
        case hashMismatch(String)
        case missingPayload(String)
        case bspatchFailed(String)
        case unsupportedKind(String)

        var errorDescription: String? {
            switch self {
            case .unsafePath(let path): "unsafe path in delta: \(path)"
            case .baselineMismatch(let path): "installed file does not match the delta baseline: \(path)"
            case .hashMismatch(let path): "delta output hash mismatch: \(path)"
            case .missingPayload(let path): "delta payload missing: \(path)"
            case .bspatchFailed(let path): "bspatch failed: \(path)"
            case .unsupportedKind(let kind): "unsupported delta entry: \(kind)"
            }
        }
    }

    static func apply(_ manifest: UpdateDeltaManifest,
                      bundle: URL,
                      deltaRoot: URL,
                      bspatch: URL = URL(fileURLWithPath: "/usr/bin/bspatch"),
                      log: (@Sendable (String) -> Void)? = nil) throws {
        let rootPath = bundle.standardizedFileURL.path
        for entry in manifest.files {
            guard UpdateDelta.isSafeRelativePath(entry.path) else {
                throw ApplyError.unsafePath(entry.path)
            }
            let target = bundle.appendingPathComponent(entry.path).standardizedFileURL
            guard target.path == rootPath || target.path.hasPrefix(rootPath + "/") else {
                throw ApplyError.unsafePath(entry.path)
            }
            switch entry.kind {
            case .same:
                if let link = entry.link {
                    guard let existing = try? FileManager.default.destinationOfSymbolicLink(atPath: target.path),
                          existing == link else {
                        throw ApplyError.baselineMismatch(entry.path)
                    }
                } else if let sha = entry.sha256 {
                    guard (try? sha256(of: target)) == sha else {
                        throw ApplyError.baselineMismatch(entry.path)
                    }
                }
            case .remove:
                if FileManager.default.fileExists(atPath: target.path)
                    || (try? FileManager.default.destinationOfSymbolicLink(atPath: target.path)) != nil {
                    try FileManager.default.removeItem(at: target)
                }
            case .link:
                guard let link = entry.link else { throw ApplyError.missingPayload(entry.path) }
                try replaceItem(at: target) {
                    try FileManager.default.createSymbolicLink(atPath: target.path, withDestinationPath: link)
                }
            case .patch:
                guard let patchRel = entry.patch, UpdateDelta.isSafeRelativePath(patchRel) else {
                    throw ApplyError.missingPayload(entry.path)
                }
                let patchURL = deltaRoot.appendingPathComponent(patchRel)
                guard FileManager.default.fileExists(atPath: patchURL.path) else {
                    throw ApplyError.missingPayload(patchRel)
                }
                if let baseline = entry.oldSha256 {
                    guard (try? sha256(of: target)) == baseline else {
                        throw ApplyError.baselineMismatch(entry.path)
                    }
                }
                let output = deltaRoot.appendingPathComponent("out-\(UUID().uuidString)")
                try runBSPatch(bspatch, old: target, new: output, patch: patchURL, entry: entry.path)
                defer { try? FileManager.default.removeItem(at: output) }
                try replaceItem(at: target) {
                    try FileManager.default.moveItem(at: output, to: target)
                }
                applyMode(entry, to: target)
                if let sha = entry.sha256 {
                    guard (try? sha256(of: target)) == sha else {
                        throw ApplyError.hashMismatch(entry.path)
                    }
                }
            case .add:
                guard let contentRel = entry.content, UpdateDelta.isSafeRelativePath(contentRel) else {
                    throw ApplyError.missingPayload(entry.path)
                }
                let source = deltaRoot.appendingPathComponent(contentRel)
                guard FileManager.default.fileExists(atPath: source.path) else {
                    throw ApplyError.missingPayload(contentRel)
                }
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try replaceItem(at: target) {
                    try FileManager.default.copyItem(at: source, to: target)
                }
                applyMode(entry, to: target)
                if let sha = entry.sha256 {
                    guard (try? sha256(of: target)) == sha else {
                        throw ApplyError.hashMismatch(entry.path)
                    }
                }
            }
            log?(entry.path)
        }
    }

    /// 目标已存在（文件或链接）就先删掉——克隆里通常已经有它。
    private static func replaceItem(at target: URL, _ create: () throws -> Void) throws {
        if FileManager.default.fileExists(atPath: target.path)
            || (try? FileManager.default.destinationOfSymbolicLink(atPath: target.path)) != nil {
            try FileManager.default.removeItem(at: target)
        }
        try create()
    }

    private static func applyMode(_ entry: UpdateDeltaManifest.Entry, to url: URL) {
        if let mode = UpdateDelta.mode(from: entry.mode) {
            try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
        }
    }

    private static func runBSPatch(_ binary: URL, old: URL, new: URL, patch: URL, entry: String) throws {
        let process = Process()
        process.executableURL = binary
        process.arguments = [old.path, new.path, patch.path]
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = Pipe()
        do {
            try process.run()
        } catch {
            throw ApplyError.bspatchFailed(entry)
        }
        _ = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ApplyError.bspatchFailed(entry)
        }
    }

    private static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = SHA256()
        let chunk = 1 << 20
        while let data = try handle.read(upToCount: chunk), !data.isEmpty {
            digest.update(data: data)
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
