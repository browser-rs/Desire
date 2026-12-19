import Foundation

extension AutomationServer {
    private static func imageBatchEXIFRetryJob(_ raw: Any) -> ImageBatchEXIFCore.Job? {
        guard var dict = raw as? [String: Any] else { return nil }
        if let keywords = dict["keywords"] as? String {
            dict["keywords"] = ImageBatchEXIFCore.parseKeywords(keywords)
        } else if let keywords = dict["keywords"] as? [Any] {
            dict["keywords"] = keywords.compactMap { $0 as? String }
        }
        if let rawLimit = dict["limit"] as? String, let value = Int(rawLimit) {
            dict["limit"] = value
        }
        if let created = dict["createdAt"], !(created is NSNumber) {
            dict.removeValue(forKey: "createdAt")
        }
        guard JSONSerialization.isValidJSONObject(dict),
              let data = try? JSONSerialization.data(
                withJSONObject: dict, options: [.fragmentsAllowed]) else {
            return nil
        }
        return try? JSONDecoder().decode(ImageBatchEXIFCore.Job.self, from: data)
    }

    /// `POST /image/batch/exif/retry`（v0.9.44 I-15）：只补跑 manifest.json 的
    /// failures 中仍存在的源；v1 无 operation 快照时必须显式提供 `job`，否则返回
    /// `missing-operation-snapshot`。输出唯一命名不覆盖旧产物/源；回执只含路径/计数/码。
    static func imageBatchEXIFRetry(_ body: [String: Any]) async -> [String: Any] {
        var jobOverride: ImageBatchEXIFCore.Job?
        if let rawJob = body["job"] ?? body["jobOverride"], !(rawJob is NSNull) {
            guard let job = Self.imageBatchEXIFRetryJob(rawJob) else {
                return ImageBatchEXIFRetryService.failurePayload(.invalidInput)
            }
            jobOverride = job
        }
        var manifestRaw = Self.string(body, "manifestPath")
        if manifestRaw == nil || manifestRaw?.isEmpty == true {
            if let output = Self.string(body, "output"), !output.isEmpty {
                let expanded = (output as NSString).expandingTildeInPath
                manifestRaw = URL(fileURLWithPath: expanded, isDirectory: true)
                    .appendingPathComponent(ImageBatchEXIFRetryCore.manifestFileName).path
            } else if let job = jobOverride {
                let folder = URL(fileURLWithPath: (job.folder as NSString).expandingTildeInPath)
                let output = ImageBatchEXIFCore.outputURL(folder: folder, output: job.output)
                manifestRaw = output.appendingPathComponent(
                    ImageBatchEXIFRetryCore.manifestFileName).path
            } else if let folder = Self.string(body, "folder"), !folder.isEmpty {
                let folderURL = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)
                let output = ImageBatchEXIFCore.outputURL(
                    folder: folderURL, output: Self.string(body, "output"))
                manifestRaw = output.appendingPathComponent(
                    ImageBatchEXIFRetryCore.manifestFileName).path
            }
        }
        guard let manifestPath = manifestRaw, !manifestPath.isEmpty else {
            return ImageBatchEXIFRetryService.failurePayload(.invalidInput)
        }
        switch await ImageBatchEXIFRetryService.retry(
            manifestPath: manifestPath, jobOverride: jobOverride) {
        case .failure(let error):
            return ImageBatchEXIFRetryService.failurePayload(error)
        case .success(let receipt):
            return receipt.bridgeJSON
        }
    }
}
