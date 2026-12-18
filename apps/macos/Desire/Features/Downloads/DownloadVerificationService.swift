import CryptoKit
import Foundation
import os

/// 下载文件完整性核验服务（v0.9.38 B-09）。
///
/// 后台流式读文件（1MB 分块）计算 SHA-256，与持久化的基线字节/哈希比对；
/// 只在用户显式 recordBaseline=true 且当前无 hash 基线（noBaseline/sizeOnly）
/// 时把当前文件哈希写回下载历史；绝不修改下载文件本身，也不自动全量哈希。
@MainActor
enum DownloadVerificationService {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                                    category: "download-verify")
    private static let chunkSize = 1_048_576

    struct Outcome: Equatable, Sendable {
        var ok: Bool
        var code: String?
        var state: DownloadVerificationCore.State?
        var expectedBytes: Int64?
        var expectedSHA256: String?
        var actualBytes: Int64?
        var actualSHA256: String?
        var baselineRecorded: Bool

        var canRecordBaseline: Bool {
            ok && (state == .noBaseline || state == .sizeOnly)
        }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = ["ok": ok, "baselineRecorded": baselineRecorded]
            if let code {
                out["code"] = code
                out["error"] = "Error: \(code)"
            }
            if let state { out["state"] = state.rawValue }
            var expected: [String: Any] = [:]
            if let expectedBytes { expected["bytes"] = expectedBytes }
            if let expectedSHA256 { expected["sha256"] = expectedSHA256 }
            out["expected"] = expected
            var actual: [String: Any] = [:]
            if let actualBytes { actual["bytes"] = actualBytes }
            if let actualSHA256 { actual["sha256"] = actualSHA256 }
            out["actual"] = actual
            return out
        }

        static func failure(_ code: String) -> Outcome {
            Outcome(ok: false, code: code, state: nil, expectedBytes: nil,
                    expectedSHA256: nil, actualBytes: nil, actualSHA256: nil,
                    baselineRecorded: false)
        }
    }

    private enum Probe: Sendable {
        case missing
        case unreadable
        case present(bytes: Int64, sha256: String)
    }

    private static func probe(path: String) async -> Probe {
        await Task.detached(priority: .utility) { () -> Probe in
            let fm = FileManager.default
            let url = URL(fileURLWithPath: path)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir) else {
                return .missing
            }
            guard !isDir.boolValue, let handle = try? FileHandle(forReadingFrom: url) else {
                return .unreadable
            }
            defer { try? handle.close() }
            var hasher = SHA256()
            var total: Int64 = 0
            do {
                while true {
                    if Task.isCancelled { return .unreadable }
                    guard let chunk = try handle.read(upToCount: chunkSize) else { break }
                    if chunk.isEmpty { break }
                    hasher.update(data: chunk)
                    total += Int64(chunk.count)
                }
            } catch {
                return .unreadable
            }
            let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            return .present(bytes: total, sha256: digest)
        }.value
    }

    static func verify(id: UUID, store: DownloadStore,
                       recordBaseline: Bool = false) async -> Outcome {
        guard let index = store.downloads.firstIndex(where: { $0.id == id }) else {
            return .failure("download-not-found")
        }
        let item = store.downloads[index]
        guard item.state == .completed else {
            return .failure("not-completed")
        }
        let baselineBytes: Int64? = item.downloadedBytes > 0
            ? item.downloadedBytes
            : (item.totalBytes > 0 ? item.totalBytes : nil)
        var baseline = DownloadVerificationCore.Baseline(
            bytes: baselineBytes,
            sha256: DownloadVerificationCore.normalizedDigest(item.sha256))
        let probeResult: Probe
        if let url = item.fileURL {
            probeResult = await probe(path: url.path)
        } else {
            probeResult = .missing
        }
        let observation: DownloadVerificationCore.Observation?
        switch probeResult {
        case .missing:
            observation = nil
        case .unreadable:
            observation = .unreadable
        case .present(let bytes, let sha256):
            observation = .present(bytes: bytes, sha256: sha256)
        }
        var state = DownloadVerificationCore.evaluate(
            baseline: baseline, observation: observation)
        var recorded = false
        if recordBaseline, case .present(let actualBytes, let actualSHA) = probeResult,
           (state == .noBaseline || state == .sizeOnly) {
            if store.recordSHA256(id: id, sha256: actualSHA) {
                recorded = true
                baseline.bytes = baseline.bytes ?? actualBytes
                baseline.sha256 = actualSHA
                state = DownloadVerificationCore.evaluate(
                    baseline: baseline, observation: observation)
            }
        }
        if state == .digestMismatch || state == .sizeMismatch {
            log.info("download verification mismatch: \(id.uuidString, privacy: .public) state=\(state.rawValue, privacy: .public)")
        }
        var actualBytes: Int64?
        var actualSHA: String?
        if case .present(let bytes, let sha256) = probeResult {
            actualBytes = bytes
            actualSHA = sha256
        }
        return Outcome(
            ok: true, code: nil, state: state,
            expectedBytes: baseline.bytes, expectedSHA256: baseline.sha256,
            actualBytes: actualBytes, actualSHA256: actualSHA,
            baselineRecorded: recorded)
    }
}
