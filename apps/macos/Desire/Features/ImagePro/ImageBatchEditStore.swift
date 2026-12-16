import Combine
import CoreGraphics
import Foundation

/// 图片批量编辑（迭代 3 · v0.8.43）：对文件夹应用统一管线
/// （preset + 缩放 + 格式），每文件独立 Job；失败逐项可见，取消保留已完成项。
@MainActor
final class ImageBatchEditStore: ObservableObject {
    static let shared = ImageBatchEditStore()

    private init() {}

    func start(folder: URL, format: String, quality: Double,
               longEdge: Int?, recursive: Bool,
               presetName: String?, inlineAdjust: ImageAdjustParams? = nil,
               cutout: Bool = false,
               conversationID: UUID?, traceID: UUID? = nil) -> Result<UUID, CommandLaunchError> {
        let fmt = format.lowercased()
        if let error = ImageBatchEditCore.validationError(folder: folder, format: fmt) {
            return .failure(CommandLaunchError(error))
        }
        // 抠图输出透明背景：只有 PNG 能表达 alpha（JPEG/HEIC 会被压成实底）。
        if cutout && fmt != "png" {
            return .failure(CommandLaunchError(
                String(localized: "Batch cutout writes transparent PNG — set format to png")))
        }
        // 参数优先级：内联 adjust（AI 看样张定参）> 保存的 preset。
        // 预设库统一（v0.9.3 件 6-1）：编辑器的 ImageAdjustPresetStore 优先，
        // 旧的批量专用库继续兼容读取（无生产写入方）。
        let editorPreset = presetName.flatMap { ImageAdjustPresetStore.shared.preset(named: $0) }
        let legacyPreset = presetName.flatMap { name -> ImageAdjustParams? in
            ImageEditPresetStore.shared.presets
                .first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?
                .params
        }
        let params = inlineAdjust ?? editorPreset?.params ?? legacyPreset
        let filterRaw = inlineAdjust == nil ? editorPreset?.filterRaw : nil
        let jobID = JobStore.shared.start(
            title: String(localized: "Batch edit \(folder.lastPathComponent)"),
            kind: .office,
            detail: String(localized: "Scanning…"),
            source: "image-batch-edit",
            conversationID: conversationID,
            traceID: traceID)
        Task { @MainActor [weak self] in
            await self?.run(jobID: jobID, folder: folder, format: fmt,
                            quality: quality, longEdge: longEdge,
                            recursive: recursive, params: params,
                            filterRaw: filterRaw, cutout: cutout)
        }
        return .success(jobID)
    }

    private func run(jobID: UUID, folder: URL, format: String,
                     quality: Double, longEdge: Int?, recursive: Bool,
                     params: ImageAdjustParams?, filterRaw: String?,
                     cutout: Bool) async {
        let files = ImageBatchEditCore.inputFiles(in: folder, recursive: recursive)
        guard !files.isEmpty else {
            JobStore.shared.finish(
                jobID, state: .failed,
                detail: String(localized: "No image files found"),
                error: String(localized: "No image files found"))
            JobEventCenter.shared.recordTerminal(jobID: jobID)
            return
        }
        let outputDir = folder.appendingPathComponent("Edited", isDirectory: true)
        try? FileManager.default.createDirectory(at: outputDir,
                                                withIntermediateDirectories: true)
        var failures: [String] = []
        var succeeded = 0
        for (index, file) in files.enumerated() {
            if Task.isCancelled { break }
            guard let job = JobStore.shared.job(id: jobID), job.state == .running else { break }
            JobStore.shared.update(
                jobID,
                detail: "\(index + 1)/\(files.count) · \(file.lastPathComponent)",
                progress: Double(index) / Double(files.count))
            // 大图护栏（v0.9.3 件 6-2）：批量按文件头预检，超限跳过并记 manifest
            // （无人值守不能弹确认框；要处理请先在编辑器里确认打开）。
            if let size = LargeImageGuard.pixelSize(of: file),
               LargeImagePolicy.decide(pixels: size.width * size.height) != .normal {
                failures.append("\(file.lastPathComponent): \(size.width)×\(size.height) is over the large-image limit — open it in the editor to confirm")
                continue
            }
            guard let original = ImageTransforms.load(from: file) else {
                failures.append("\(file.lastPathComponent): load failed")
                continue
            }
            // 管线渲染（preset 参数 + 选区/曲线一并走 pipeline）
            var output = ImagePipelineRenderer.render(base: original, pipeline: {
                var pipeline = ImageEditPipeline()
                if let params {
                    _ = pipeline.append(.adjust(params))
                }
                if let filterRaw, ImageFilterPreset(rawValue: filterRaw) != nil,
                   filterRaw != ImageFilterPreset.none.rawValue {
                    _ = pipeline.append(.filter(filterRaw))
                }
                return pipeline
            }()) ?? original
            // 长边缩放
            if let edge = longEdge, edge >= 16 {
                let long = max(output.width, output.height)
                if long > edge {
                    let scale = Double(edge) / Double(long)
                    let width = max(1, Int((Double(output.width) * scale).rounded()))
                    let height = max(1, Int((Double(output.height) * scale).rounded()))
                    output = ImageTransforms.resized(output, width: width,
                                                     height: height) ?? output
                }
            }
            // 批量抠图（v0.9.3 件 6-1）：主体 → 透明背景；单文件失败不拖累其他。
            if cutout {
                guard let mask = await ImageAICore.subjectMask(output),
                      let bounds = ImageEditorRaster.maskBounds(mask),
                      bounds.width >= 4, bounds.height >= 4 else {
                    failures.append("\(file.lastPathComponent): no subject found")
                    continue
                }
                guard let cut = ImageAICore.cutout(image: output, mask: mask,
                                                   background: nil) else {
                    failures.append("\(file.lastPathComponent): cutout failed")
                    continue
                }
                output = cut
            }
            let dest = ImageBatchEditCore.outputURL(for: file, in: outputDir, format: format)
            do {
                try ImageTransforms.save(output, to: dest, quality: quality)
                succeeded += 1
            } catch {
                failures.append("\(file.lastPathComponent): write failed")
            }
        }
        let summary = succeeded == files.count
            ? String(localized: "Edited \(succeeded) image(s) → \(outputDir.path)")
            : String(localized: "Edited \(succeeded)/\(files.count) image(s) → \(outputDir.path)")
            + (failures.isEmpty ? "" : "\n" + failures.prefix(6).joined(separator: "\n"))
        let state: JobRecord.State = succeeded == 0 ? .failed : .done
        JobStore.shared.finish(
            jobID, state: state,
            detail: String(localized: "\(succeeded)/\(files.count) edited"),
            receipt: summary,
            artifactURL: outputDir.path,
            error: state == .failed ? String(localized: "All edits failed") : nil)
        JobEventCenter.shared.recordTerminal(jobID: jobID)
    }
}
