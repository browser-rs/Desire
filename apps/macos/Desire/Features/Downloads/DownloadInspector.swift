import CryptoKit
import Foundation
import os

/// 下载文件本地检查（v0.9.17 ①-1）：SHA-256、codesign、spctl、quarantine、
/// zip 成员清单。全部 `ProcessTimeout`，不联网、不自动打开。
nonisolated enum DownloadInspector {
    struct Inspection: Sendable {
        var path: String
        var fileName: String
        var size: Int64
        var sha256: String
        var quarantine: String?
        var signature: DownloadRiskCore.Signature
        var archiveEntries: [String]
        var verdict: DownloadRiskCore.Verdict
    }

    enum InspectError: LocalizedError, Equatable {
        case notFound
        case notAFile
        case unreadable(String)

        var errorDescription: String? {
            switch self {
            case .notFound: "File not found"
            case .notAFile: "Not a regular file"
            case .unreadable(let reason): "Could not read the file: \(reason)"
            }
        }
    }

    static func inspect(path: String) throws -> Inspection {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw InspectError.notFound
        }
        guard !isDirectory.boolValue else { throw InspectError.notAFile }

        let fileName = url.lastPathComponent
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let sha = try sha256(url)

        let codesign = run("/usr/bin/codesign", ["-dv", "--verbose=4", url.path])
        var signature = DownloadRiskCore.Signature(
            checked: codesign != nil,
            signed: codesign?.status == 0,
            adHoc: false,
            notarized: false)
        if let codesign {
            let output = codesign.stderr + codesign.stdoutText
            signature.adHoc = output.contains("Signature=adhoc")
                || output.contains("flags=0x20002(adhoc")
            signature.authority = firstMatch(#"Authority=(.+)"#, in: output)?
                .trimmingCharacters(in: .whitespaces)
            signature.identifier = firstMatch(#"Identifier=(.+)"#, in: output)?
                .trimmingCharacters(in: .whitespaces)
            if signature.adHoc { signature.signed = false }
        }

        let spctl = run("/usr/sbin/spctl", ["-a", "-vv", url.path])
        if let spctl, spctl.status == 0 {
            let output = spctl.stderr + spctl.stdoutText
            if output.localizedCaseInsensitiveContains("notarized") {
                signature.notarized = true
            }
        }

        let quarantine = run("/usr/bin/xattr",
                             ["-p", "com.apple.quarantine", url.path],
                             captureStdout: true)
            .flatMap { $0.status == 0 ? $0.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines) : nil }
            .flatMap { $0.isEmpty ? nil : $0 }

        var archiveEntries: [String] = []
        if ["zip", "jar"].contains(url.pathExtension.lowercased()) {
            if let listing = run("/usr/bin/unzip", ["-l", url.path],
                                 captureStdout: true), listing.status == 0 {
                archiveEntries = parseUnzipListing(listing.stdoutText)
            }
        }

        let verdict = DownloadRiskCore.classify(
            fileName: fileName, signature: signature,
            quarantine: quarantine, archiveEntries: archiveEntries)
        return Inspection(path: url.path, fileName: fileName, size: size,
                          sha256: sha, quarantine: quarantine,
                          signature: signature, archiveEntries: archiveEntries,
                          verdict: verdict)
    }

    // MARK: - 工具

    private struct ToolOutput {
        var status: Int32
        var stderr: String
        var stdoutText: String
    }

    private static func run(_ executable: String, _ arguments: [String],
                            captureStdout: Bool = false) -> ToolOutput? {
        guard let output = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: executable),
            arguments: arguments, timeout: 10,
            discardStdout: !captureStdout, captureStdout: captureStdout) else {
            return nil
        }
        return ToolOutput(status: output.status, stderr: output.stderr,
                          stdoutText: String(data: output.stdout, encoding: .utf8) ?? "")
    }

    private static func sha256(_ url: URL) throws -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            throw InspectError.unreadable("open failed")
        }
        defer { try? handle.close() }
        var hasher = SHA256()
        do {
            while let data = try handle.read(upToCount: 1 << 20), !data.isEmpty {
                hasher.update(data: data)
            }
        } catch {
            throw InspectError.unreadable(error.localizedDescription)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func parseUnzipListing(_ text: String) -> [String] {
        var out: [String] = []
        let regex = try? NSRegularExpression(
            pattern: #"^\s*\d+\s+\S+\s+\S+\s+(.+)$"#)
        for line in text.split(separator: "\n") {
            let value = String(line)
            guard !value.contains("Archive:"), !value.hasPrefix(" Length"),
                  let regex else { continue }
            let range = NSRange(value.startIndex..., in: value)
            if let match = regex.firstMatch(in: value, range: range),
               let nameRange = Range(match.range(at: 1), in: value) {
                let name = String(value[nameRange]).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { out.append(name) }
            }
            if out.count >= 200 { break }
        }
        return out
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges > 1,
              let valueRange = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[valueRange])
    }
}
