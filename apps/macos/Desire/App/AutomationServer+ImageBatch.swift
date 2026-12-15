import Foundation

extension AutomationServer {
    /// `POST /image/batch-exif`（v0.9.28 ⑥-1）：同步执行批量字段写入/隐私清理，
    /// 只写新输出目录（默认 `<folder>/MetadataCleaned`），绝不改源文件。
    static func imageBatchEXIFEndpoint(_ body: [String: Any]) async -> [String: Any] {
        let rawFolder = Self.string(body, "folder") ?? ""
        let folder = (rawFolder as NSString).expandingTildeInPath
        guard !rawFolder.isEmpty, !folder.isEmpty else {
            return ["ok": false, "error": "folder is required"]
        }
        let rawOutput = Self.string(body, "output")
        let output = rawOutput.map { ($0 as NSString).expandingTildeInPath }
        let recursive = (body["recursive"] as? Bool) ?? false
        let limit: Int
        if let value = body["limit"] as? NSNumber {
            limit = value.intValue
        } else if let raw = Self.string(body, "limit"), let value = Int(raw) {
            limit = value
        } else {
            limit = ImageBatchEXIFCore.maxFiles
        }
        let keywords: [String]
        if let raw = body["keywords"] as? String {
            keywords = ImageBatchEXIFCore.parseKeywords(raw)
        } else if let values = body["keywords"] as? [String] {
            keywords = ImageBatchEXIFCore.normalizeKeywords(values)
        } else {
            keywords = []
        }
        let job = ImageBatchEXIFCore.Job(
            folder: folder,
            output: output,
            recursive: recursive,
            limit: limit,
            title: Self.string(body, "title"),
            artist: Self.string(body, "artist"),
            copyright: Self.string(body, "copyright"),
            description: Self.string(body, "description"),
            keywords: keywords,
            clearGPS: (body["clearGPS"] as? Bool) ?? false,
            clearAll: (body["clearAll"] as? Bool) ?? false)
        switch await ImageBatchEXIFService.run(job) {
        case .failure(let failure):
            return ["ok": false, "error": failure.message]
        case .success(let outcome):
            return [
                "ok": true,
                "output": outcome.output.path,
                "processed": outcome.processed,
                "total": outcome.total,
                "skipped": outcome.skipped.count,
                "failed": outcome.failures.count,
                "manifestPath": outcome.manifestPath.path,
                "files": outcome.files.map { row -> [String: Any] in
                    var dict: [String: Any] = ["source": row.source, "output": row.output]
                    if row.renamed == true { dict["renamed"] = true }
                    return dict
                },
                "fieldsApplied": outcome.manifest.fieldsApplied,
                "cleared": outcome.manifest.cleared,
            ]
        }
    }
}
