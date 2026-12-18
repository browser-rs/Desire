import CryptoKit
import Foundation

/// 办公源文件 IO 层（v0.9.32 O-03）：流式 SHA-256、打开快照、冲突/错误响应。
nonisolated enum OfficeSourceVersionIO {
    typealias Stamp = OfficeSourceVersionCore.Stamp
    typealias SourceState = OfficeSourceVersionCore.SourceState

    enum ReadFailure: Error {
        case missing
        case unreadable
    }

    private static let chunkSize = 1_048_576

    /// 流式读取文件摘要（不整文件进内存）。
    static func digest(of url: URL) -> Result<(Int64, String), ReadFailure> {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return .failure(.missing)
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return .failure(.unreadable)
        }
        defer { try? handle.close() }
        var hasher = SHA256()
        var total: Int64 = 0
        while true {
            let data: Data
            do {
                guard let chunk = try handle.read(upToCount: chunkSize) else { break }
                if chunk.isEmpty { break }
                data = chunk
            } catch {
                return .failure(.unreadable)
            }
            total += Int64(data.count)
            hasher.update(data: data)
        }
        let hex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return .success((total, hex))
    }

    static func stamp(at url: URL) -> Stamp? {
        switch digest(of: url) {
        case .failure: return nil
        case .success(let (size, sha)):
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let modified = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return Stamp(size: size, modifiedMillis: Int64((modified * 1000).rounded()), sha256: sha)
        }
    }

    static func readState(at url: URL) -> SourceState {
        switch digest(of: url) {
        case .failure(.missing): return .missing
        case .failure(.unreadable): return .unreadable
        case .success(let (size, sha)):
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let modified = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return .present(OfficeSourceVersionCore.Stamp(
                size: size, modifiedMillis: Int64((modified * 1000).rounded()), sha256: sha))
        }
    }

    static func check(expected: OfficeSourceVersionCore.Stamp?, at url: URL) -> OfficeSourceVersionCore.Check {
        OfficeSourceVersionCore.classify(expected: expected, current: readState(at: url))
    }

    static func check(expectedSHA256 raw: String, at url: URL) -> OfficeSourceVersionCore.Check {
        guard let digest = OfficeSourceVersionCore.normalizedDigest(raw) else {
            return .unreadable
        }
        let expected = OfficeSourceVersionCore.Stamp(size: -1, modifiedMillis: -1, sha256: digest)
        let current = readState(at: url)
        guard case .present(let stamp) = current else { return current == .missing ? .missing : .unreadable }
        if stamp.sha256 == digest { return .match(stamp: stamp) }
        var reasons: [OfficeSourceVersionCore.ChangeReason] = [.digest]
        if expected.size != stamp.size { reasons.insert(.size, at: 0) }
        return .changed(reasons: reasons, current: stamp)
    }

    /// 冲突/缺失/非法参数错误 JSON；无问题时返回 nil。仅识别可选 expectedSha256。
    static func precheck(_ body: [String: Any], at url: URL) -> [String: Any]? {
        guard let raw = body["expectedSha256"] else { return nil }
        if raw is NSNull { return nil }
        guard let string = raw as? String else {
            return ["ok": false, "code": "invalid-source-sha256",
                    "error": "expectedSha256 must be 64 hex characters"]
        }
        guard OfficeSourceVersionCore.normalizedDigest(string) != nil else {
            return ["ok": false, "code": "invalid-source-sha256",
                    "error": "expectedSha256 must be 64 hex characters"]
        }
        switch check(expectedSHA256: string, at: url) {
        case .match:
            return nil
        case .missing:
            return ["ok": false, "code": "source-missing", "error": "The source file no longer exists."]
        case .unreadable:
            return ["ok": false, "code": "source-unreadable",
                    "error": "The source file could not be read or changed while checking."]
        case .changed(_, let current):
            return ["ok": false, "code": "source-changed",
                    "error": "The file changed outside Desire. Reload or save a copy.",
                    "currentSha256": current.sha256,
                    "currentSize": current.size,
                    "currentModifiedMillis": current.modifiedMillis]
        }
    }

    /// 成功响应附带写后源摘要；无 stamp 时原样返回。
    static func attachSourceSHA(_ response: [String: Any], at url: URL) -> [String: Any] {
        guard response["ok"] as? Bool == true, let stamp = stamp(at: url) else { return response }
        var copy = response
        copy["sourceSha256"] = stamp.sha256
        return copy
    }

    static func failure(code: String, message: String) -> [String: Any] {
        ["ok": false, "code": code, "error": message]
    }
}

/// 编辑器打开时的原文件快照（临时副本 + stamp）；关闭/释放时自动清理。
/// 冲突时“另存副本”基于此快照打补丁，绝不把过期索引应用到外部新版本。
@MainActor
final class OfficeSourceSnapshot {
    let sourceURL: URL
    let stamp: OfficeSourceVersionCore.Stamp
    let originalURL: URL

    init?(sourceURL: URL) {
        guard let stamp = OfficeSourceVersionIO.stamp(at: sourceURL) else { return nil }
        let ext = sourceURL.pathExtension.isEmpty ? "bin" : sourceURL.pathExtension
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-office-snapshot-\(UUID().uuidString).\(ext)")
        do {
            try FileManager.default.copyItem(at: sourceURL, to: temp)
        } catch {
            return nil
        }
        guard let copyStamp = OfficeSourceVersionIO.stamp(at: temp),
              copyStamp.sha256 == stamp.sha256 else {
            try? FileManager.default.removeItem(at: temp)
            return nil
        }
        self.sourceURL = sourceURL
        self.stamp = stamp
        self.originalURL = temp
    }

    func currentCheck() -> OfficeSourceVersionCore.Check {
        OfficeSourceVersionIO.check(expected: stamp, at: sourceURL)
    }

    /// 在快照副本上执行原地补丁并写入新路径（新路径若已存在先留 `.bak`）。
    func saveCopy(to output: URL, apply: (URL) -> Bool) -> Bool {
        let fm = FileManager.default
        guard output.standardizedFileURL != sourceURL.standardizedFileURL else { return false }
        let ext = originalURL.pathExtension.isEmpty ? "bin" : originalURL.pathExtension
        let work = fm.temporaryDirectory
            .appendingPathComponent("desire-office-copy-\(UUID().uuidString).\(ext)")
        defer {
            try? fm.removeItem(at: work)
            try? fm.removeItem(at: OfficeBackupHistoryCore.backupURL(for: work))
            try? fm.removeItem(at: OfficeBackupHistoryCore.historyDirectory(for: work))
        }
        guard (try? fm.copyItem(at: originalURL, to: work)) != nil else { return false }
        guard apply(work) else { return false }
        var receipt: OfficeBackupHistoryService.BackupReceipt?
        if fm.fileExists(atPath: output.path) {
            switch OfficeBackupHistoryService.beginBackup(for: output) {
            case .failure:
                return false
            case .success(let value):
                receipt = value
            }
        }
        do {
            if fm.fileExists(atPath: output.path) {
                _ = try fm.replaceItemAt(output, withItemAt: work)
            } else {
                try fm.copyItem(at: work, to: output)
            }
            if let receipt { OfficeBackupHistoryService.commitBackup(receipt) }
            return true
        } catch {
            if let receipt { OfficeBackupHistoryService.rollbackBackup(receipt) }
            return false
        }
    }

    deinit {
        try? FileManager.default.removeItem(at: originalURL)
    }
}
