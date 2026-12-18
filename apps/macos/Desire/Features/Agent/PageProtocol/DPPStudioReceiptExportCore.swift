import CryptoKit
import Foundation

/// DPP Studio 本地执行回执脱敏审核包纯逻辑（v0.9.38 F-09，Foundation-only 进 harness）。
///
/// 从已脱敏的 `StoredReceipt`（模型本身无 fill/select 值）构造白名单键的
/// `receipts.json`、`receipts.md` 与 `manifest.json`；不读盘、不发网络。
nonisolated enum DPPStudioReceiptExportCore {
    static let exportSchema = "dpp-studio-receipts-export/1"
    static let packSchema = "dpp-studio-receipts-pack/1"
    static let maxExportBytes = 2 * 1024 * 1024
    static let maxReceipts = 50

    struct Generated: Equatable, Sendable {
        var receiptsJSON: Data
        var receiptsMarkdown: Data
        var manifest: Data
        var receiptCount: Int
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func isoString(_ date: Date) -> String {
        DPPStudioReceiptHistoryCore.isoString(date)
    }

    private static func markdownEscape(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }

    /// 白名单构造单条回执 JSON 对象（绝不透传任意字典/值）。
    static func receiptObject(_ item: DPPStudioReceiptHistoryCore.StoredReceipt) -> [String: Any] {
        var out: [String: Any] = [
            "id": item.id.uuidString,
            "actionName": item.actionName,
            "host": item.host,
            "pagePath": item.pagePath,
            "planHash": item.planHash,
            "startedAt": isoString(item.startedAt),
            "finishedAt": isoString(item.finishedAt),
            "ok": item.ok,
            "postcondition": item.postcondition,
            "stepCount": item.stepCount,
            "okSteps": item.okSteps,
            "failedSteps": item.failedSteps,
            "platformVerified": false,
        ]
        if let ticketID = item.ticketID { out["ticketID"] = ticketID.uuidString }
        if let code = item.code { out["code"] = code }
        out["steps"] = item.steps.map { step -> [String: Any] in
            var row: [String: Any] = [
                "index": step.index, "op": step.op, "selector": step.selector,
                "status": step.status,
            ]
            if let code = step.code { row["code"] = code }
            return row
        }
        return out
    }

    static func markdown(receipts: [DPPStudioReceiptHistoryCore.StoredReceipt],
                         exportedAt: Date) -> String {
        var lines: [String] = [
            "# DPP Studio local execution receipts",
            "",
            "Exported: \(isoString(exportedAt))",
            "Count: \(receipts.count)",
            "platformVerified: false (local evidence only; fill/select values are never stored)",
            "",
            "| Finished (UTC) | Action | Host | Path | Plan hash | Result | Code | Postcondition | Steps |",
            "|---|---|---|---|---|---|---|---|---|",
        ]
        for item in receipts {
            let row = [
                isoString(item.finishedAt),
                markdownEscape(item.actionName),
                markdownEscape(item.host),
                markdownEscape(item.pagePath),
                String(item.planHash.prefix(12)),
                item.ok ? "ok" : "blocked",
                item.code.map(markdownEscape) ?? "—",
                markdownEscape(item.postcondition),
                "\(item.okSteps)/\(item.stepCount)",
            ].joined(separator: " | ")
            lines.append("| \(row) |")
            for step in item.steps {
                let code = step.code.map { " · \($0)" } ?? ""
                lines.append("|  | \(step.index). \(step.op) | \(markdownEscape(step.selector)) | | | \(step.status)\(code) | | | |")
            }
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }

    static func generate(receipts: [DPPStudioReceiptHistoryCore.StoredReceipt],
                         exportedAt: Date = Date()) -> Generated? {
        guard !receipts.isEmpty else { return nil }
        let capped = Array(receipts.prefix(maxReceipts))
        let objects = capped.map(receiptObject)
        let envelope: [String: Any] = [
            "schema": exportSchema,
            "exportedAt": isoString(exportedAt),
            "count": objects.count,
            "platformVerified": false,
            "receipts": objects,
        ]
        guard JSONSerialization.isValidJSONObject(envelope),
              let jsonData = try? JSONSerialization.data(
                withJSONObject: envelope, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]),
              jsonData.count <= maxExportBytes else { return nil }
        let md = markdown(receipts: capped, exportedAt: exportedAt)
        let mdData = Data(md.utf8)
        guard mdData.count <= maxExportBytes else { return nil }
        let files: [[String: Any]] = [
            ["path": "receipts.json", "bytes": jsonData.count, "sha256": sha256Hex(jsonData)],
            ["path": "receipts.md", "bytes": mdData.count, "sha256": sha256Hex(mdData)],
        ]
        let manifestObj: [String: Any] = [
            "schema": packSchema,
            "exportedAt": isoString(exportedAt),
            "count": objects.count,
            "platformVerified": false,
            "files": files,
        ]
        guard JSONSerialization.isValidJSONObject(manifestObj),
              let manifestData = try? JSONSerialization.data(
                withJSONObject: manifestObj, options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }
        return Generated(receiptsJSON: jsonData, receiptsMarkdown: mdData,
                         manifest: manifestData, receiptCount: objects.count)
    }
}
