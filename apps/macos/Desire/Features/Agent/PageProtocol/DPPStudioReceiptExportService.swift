import Foundation
import os

/// Studio 回执脱敏审核包导出服务（v0.9.38 F-09）。
///
/// 只读 `DPPStudioReceiptHistoryStore.shared.receipts`，在用户指定目录下新建
/// `StudioReceipts-<UTC时间>/`（receipts.json / receipts.md / manifest.json），
/// 逐文件回读校验后原子改名；不覆盖既有目录、不改历史。
@MainActor
enum DPPStudioReceiptExportService {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                                    category: "dpp-studio-export")

    private static func failure(_ code: String, _ message: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)", "message": message]
    }

    private static func timestampUTC(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    static func export(directory rawDirectory: String) -> [String: Any] {
        let trimmed = (rawDirectory as NSString).expandingTildeInPath
        guard !trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return failure("invalid-input", "directory is required")
        }
        let directory = URL(fileURLWithPath: trimmed, isDirectory: true).standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDir) else {
            return failure("invalid-input", "directory does not exist")
        }
        guard isDir.boolValue else {
            return failure("invalid-input", "path is not a directory")
        }
        let receipts = DPPStudioReceiptHistoryStore.shared.receipts
        guard !receipts.isEmpty else {
            return failure("history-empty", "No Studio receipts to export")
        }
        let now = Date()
        guard let generated = DPPStudioReceiptExportCore.generate(receipts: receipts,
                                                                 exportedAt: now) else {
            return failure("export-too-large", "Receipt export could not be encoded")
        }
        let fm = FileManager.default
        let folderName = "StudioReceipts-\(timestampUTC(now))"
        let finalURL = directory.appendingPathComponent(folderName, isDirectory: true)
        guard !fm.fileExists(atPath: finalURL.path) else {
            return failure("output-exists", "Export folder already exists: \(folderName)")
        }
        let tempURL = directory.appendingPathComponent(
            ".\(folderName).tmp-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tempURL, withIntermediateDirectories: true)
            let jsonURL = tempURL.appendingPathComponent("receipts.json")
            let mdURL = tempURL.appendingPathComponent("receipts.md")
            let manifestURL = tempURL.appendingPathComponent("manifest.json")
            try generated.receiptsJSON.write(to: jsonURL, options: .atomic)
            try generated.receiptsMarkdown.write(to: mdURL, options: .atomic)
            try generated.manifest.write(to: manifestURL, options: .atomic)

            let readJSON = try Data(contentsOf: jsonURL)
            let readMD = try Data(contentsOf: mdURL)
            let readManifest = try Data(contentsOf: manifestURL)
            guard let manifestObj = try? JSONSerialization.jsonObject(with: readManifest) as? [String: Any],
                  let files = manifestObj["files"] as? [[String: Any]],
                  files.count == 2,
                  readJSON == generated.receiptsJSON,
                  readMD == generated.receiptsMarkdown,
                  files.contains(where: { file in
                      file["path"] as? String == "receipts.json"
                          && file["bytes"] as? Int == readJSON.count
                          && file["sha256"] as? String == DPPStudioReceiptExportCore.sha256Hex(readJSON)
                  }),
                  files.contains(where: { file in
                      file["path"] as? String == "receipts.md"
                          && file["bytes"] as? Int == readMD.count
                          && file["sha256"] as? String == DPPStudioReceiptExportCore.sha256Hex(readMD)
                  }) else {
                throw NSError(domain: "studioReceiptExport", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "verification-failed"])
            }
            guard !fm.fileExists(atPath: finalURL.path) else {
                throw NSError(domain: "studioReceiptExport", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "output-exists"])
            }
            try fm.moveItem(at: tempURL, to: finalURL)
            let filesOut: [[String: Any]] = [
                ["path": "receipts.json", "bytes": generated.receiptsJSON.count,
                 "sha256": DPPStudioReceiptExportCore.sha256Hex(generated.receiptsJSON)],
                ["path": "receipts.md", "bytes": generated.receiptsMarkdown.count,
                 "sha256": DPPStudioReceiptExportCore.sha256Hex(generated.receiptsMarkdown)],
            ]
            log.info("studio receipt pack exported: \(generated.receiptCount) receipts")
            return ["ok": true, "folderPath": finalURL.path,
                    "manifestPath": finalURL.appendingPathComponent("manifest.json").path,
                    "receiptCount": generated.receiptCount, "files": filesOut]
        } catch {
            try? fm.removeItem(at: tempURL)
            let ns = error as NSError
            if let code = ns.userInfo[NSLocalizedDescriptionKey] as? String,
               ["verification-failed", "output-exists"].contains(code) {
                return failure(code, "Could not export receipt pack")
            }
            return failure("write-failed", error.localizedDescription)
        }
    }
}
