import Foundation

/// PPTX 图片裁剪 IO（v0.9.25 ⑦-2）：解包 → 改目标 slide 的 `<a:srcRect>` →
/// 重打包 → `unzip -t` → `PresentationReader` 回读校验。默认原地保存（先写
/// `.pptx.bak`，失败恢复原文件）；inPlace=false 写同目录新文件（不覆盖）。
nonisolated enum PresentationImageCropper {
    struct Result: Equatable, Sendable {
        var path: String
        var backupPath: String?
        var slideIndex: Int
        var pictureIndex: Int
        var crop: PPTXCropCore.Crop
    }

    enum Failure: LocalizedError, Equatable {
        case unreadableSource
        case noSuchSlide
        case invalidCrop(String)
        case noSuchPicture
        case outputExists
        case samePath
        case malformedPackage(String)
        case ioFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadableSource: "Could not read this .pptx"
            case .noSuchSlide: "No such slide in this .pptx"
            case .invalidCrop(let message): "Invalid crop: \(message)"
            case .noSuchPicture: "No matching picture on that slide"
            case .outputExists: "Output already exists"
            case .samePath: "Output must differ from the source"
            case .malformedPackage(let reason): "This .pptx is missing \(reason)"
            case .ioFailed(let reason): "Could not crop the image: \(reason)"
            }
        }
    }

    static func crop(from source: URL, slideIndex: Int, pictureIndex: Int,
                     crop: PPTXCropCore.Crop?, inPlace: Bool, output: URL? = nil) throws -> Result {
        guard source.pathExtension.lowercased() == "pptx" else { throw Failure.unreadableSource }
        let normalized = crop.map { PPTXCropCore.normalized($0) } ?? .zero
        if let crop, let failure = PPTXCropCore.validate(crop) {
            throw Failure.invalidCrop(failure.rawValue)
        }
        let fm = FileManager.default
        let destination: URL
        if inPlace {
            destination = source
        } else {
            guard let output else { throw Failure.ioFailed("output path required when not in place") }
            guard output.standardizedFileURL != source.standardizedFileURL else { throw Failure.samePath }
            guard !fm.fileExists(atPath: output.path) else { throw Failure.outputExists }
            destination = output
        }

        let work = fm.temporaryDirectory.appendingPathComponent("pptx-crop-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        try run("/usr/bin/unzip", ["-q", "-o", source.path, "-d", work.path])

        let index = max(1, slideIndex)
        let ordered = PptxTextPatcher.orderedSlideParts(in: work)
        guard ordered.indices.contains(index - 1) else { throw Failure.noSuchSlide }
        let part = ordered[index - 1]
        let slideRel = "ppt/slides/slide\(part).xml"
        let slideURL = work.appendingPathComponent(slideRel)
        guard let slide = readText(slideURL) else { throw Failure.malformedPackage(slideRel) }
        let updated: String
        do {
            updated = try PPTXCropCore.apply(slideXML: slide, pictureIndex: pictureIndex, crop: crop)
        } catch PPTXCropCore.Failure.noSuchPicture {
            throw Failure.noSuchPicture
        } catch {
            throw Failure.ioFailed("\(error)")
        }
        do {
            try updated.write(to: slideURL, atomically: true, encoding: .utf8)
        } catch {
            throw Failure.ioFailed(error.localizedDescription)
        }

        // 打包到临时 .pptx，校验通过后再决定落位（原地时先留 .bak）。
        let tempOut = work.deletingLastPathComponent()
            .appendingPathComponent("pptx-crop-out-\(UUID().uuidString).pptx")
        defer { try? fm.removeItem(at: tempOut) }
        let entries = ((try? fm.contentsOfDirectory(atPath: work.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            .sorted()
        guard !entries.isEmpty else { throw Failure.ioFailed("empty package") }
        try run("/usr/bin/zip", ["-q", "-r", tempOut.path] + entries,
                workingDirectory: work)
        try run("/usr/bin/unzip", ["-t", "-q", tempOut.path])
        guard case .success = PresentationReader.read(url: tempOut) else {
            throw Failure.ioFailed("the new package did not read back")
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        var backupPath: String?
        if inPlace {
            let receipt: OfficeBackupHistoryService.BackupReceipt
            switch OfficeBackupHistoryService.beginBackup(for: source) {
            case .failure(let error):
                throw Failure.ioFailed(error.rawValue)
            case .success(let value):
                receipt = value
            }
            do {
                _ = try fm.replaceItemAt(source, withItemAt: tempOut)
                OfficeBackupHistoryService.commitBackup(receipt)
                backupPath = receipt.backup.path
            } catch {
                if fm.fileExists(atPath: receipt.backup.path) {
                    try? fm.removeItem(at: source)
                    try? fm.copyItem(atPath: receipt.backup.path, toPath: source.path)
                }
                OfficeBackupHistoryService.rollbackBackup(receipt)
                throw Failure.ioFailed(error.localizedDescription)
            }
        } else {
            do {
                try fm.moveItem(at: tempOut, to: destination)
            } catch {
                throw Failure.ioFailed(error.localizedDescription)
            }
        }
        return Result(path: destination.path, backupPath: backupPath,
                      slideIndex: index, pictureIndex: pictureIndex, crop: normalized)
    }

    private static func readText(_ url: URL) -> String? {
        (try? String(contentsOf: url, encoding: .utf8))
            ?? (try? String(contentsOf: url, encoding: .utf16))
    }

    private static func run(_ executable: String, _ arguments: [String],
                            workingDirectory: URL? = nil) throws {
        do {
            let output = try ProcessTimeout.run(
                executable: URL(fileURLWithPath: executable),
                arguments: arguments, timeout: 30,
                workingDirectory: workingDirectory)
            guard output.status == 0 else {
                throw Failure.ioFailed(output.stderr.isEmpty
                    ? "\(executable) exited \(output.status)"
                    : String(output.stderr.prefix(240)))
            }
        } catch let error as Failure {
            throw error
        } catch {
            throw Failure.ioFailed(error.localizedDescription)
        }
    }
}
