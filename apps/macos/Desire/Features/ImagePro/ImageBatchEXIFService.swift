import Foundation
import ImageIO

/// 批量 EXIF / 隐私清理 Service（v0.9.28 ⑥-1）：校验 + 扫描在 detached 串行执行，
/// 逐文件 `ImageEXIF.writeCopy` 写新目录（源文件只读、不覆盖已有输出、坏文件记
/// failures 不中止），最后写 manifest.json（已存在先留 .bak）。
@MainActor
enum ImageBatchEXIFService {
    struct Outcome: Sendable {
        let output: URL
        let processed: Int
        let total: Int
        let skipped: [URL]
        let failures: [ImageBatchEXIFCore.FailureRow]
        let files: [ImageBatchEXIFCore.FileRow]
        let manifest: ImageBatchEXIFCore.Manifest
        let manifestPath: URL
    }

    static func run(_ job: ImageBatchEXIFCore.Job) async
        -> Result<Outcome, ImageBatchEXIFCore.Failure> {
        await Task.detached(priority: .userInitiated) {
            runSync(job)
        }.value
    }

    private nonisolated static func runSync(_ job: ImageBatchEXIFCore.Job)
        -> Result<Outcome, ImageBatchEXIFCore.Failure> {
        if let failure = ImageBatchEXIFCore.validate(job) {
            return .failure(failure)
        }
        let fm = FileManager.default
        let folder = URL(fileURLWithPath: (job.folder as NSString).expandingTildeInPath)
        let output = ImageBatchEXIFCore.outputURL(folder: folder, output: job.output)
        let scan = ImageBatchEXIFCore.scan(folder: folder, output: output,
                                           recursive: job.recursive)
        do {
            try fm.createDirectory(at: output, withIntermediateDirectories: true)
        } catch {
            return .failure(.outputUnwritable(error.localizedDescription))
        }
        let value = ImageBatchEXIFCore.normalized(job)
        var files: [ImageBatchEXIFCore.FileRow] = []
        var failures: [ImageBatchEXIFCore.FailureRow] = []
        var reserved = Set<String>()
        for source in scan.supported {
            let target = ImageBatchEXIFCore.uniqueOutputURL(
                for: source, in: output, reserved: &reserved)
            let ok = ImageEXIF.writeCopy(
                from: source, to: target.url,
                title: value.title, artist: value.artist,
                copyright: value.copyright, description: value.description,
                keywords: value.keywords,
                clearGPS: value.clearGPS, clearAll: value.clearAll)
            if ok {
                files.append(ImageBatchEXIFCore.FileRow(
                    source: source.path, output: target.url.path,
                    renamed: target.renamed ? true : nil))
            } else {
                try? fm.removeItem(at: target.url)
                failures.append(ImageBatchEXIFCore.FailureRow(
                    source: source.path, error: "write failed"))
            }
        }
        let manifest = ImageBatchEXIFCore.makeManifest(
            job: job, output: output, processed: files.count,
            total: scan.supported.count, skipped: scan.skipped,
            failures: failures, files: files)
        let manifestURL = output.appendingPathComponent("manifest.json")
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(manifest)
            if fm.fileExists(atPath: manifestURL.path) {
                let bak = output.appendingPathComponent("manifest.json.bak")
                if fm.fileExists(atPath: bak.path) { try? fm.removeItem(at: bak) }
                try? fm.copyItem(at: manifestURL, to: bak)
            }
            try data.write(to: manifestURL, options: .atomic)
        } catch {
            return .failure(.manifestWriteFailed(error.localizedDescription))
        }
        return .success(Outcome(
            output: output, processed: files.count, total: scan.supported.count,
            skipped: scan.skipped, failures: failures, files: files,
            manifest: manifest, manifestPath: manifestURL))
    }
}
