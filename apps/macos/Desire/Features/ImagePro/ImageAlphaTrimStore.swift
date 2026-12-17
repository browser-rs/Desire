import Combine
import CoreGraphics
import Foundation

/// ImagePro 透明边裁切扫描与预览状态（v0.9.30 ⑥-1）：
/// - 参数变化 150ms 合并并取消旧任务；后台 tile 扫描（512×512，≤2MB/块）
/// - 扫描当前可见合成结果，保留源位深（8/16bit）判断 alpha
/// - 预览绑定 document revision/generation；文档变化自动标 stale 并重算
/// - apply 无 await 校验 revision/generation 后调用 document.setCrop 一次 undo
struct ImageAlphaTrimPreview {
    let result: ImageAlphaBoundsCore.Result
    let revision: Int
}

@MainActor
final class ImageAlphaTrimStore: ObservableObject {
    let document: ImageEditorDocument

    @Published private(set) var preview: ImageAlphaBoundsCore.Result?
    @Published private(set) var previewRevision: Int = 0
    @Published private(set) var previewGeneration: Int = 0
    @Published private(set) var scanning = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var stale = false
    @Published private(set) var errorCode: String?
    @Published private(set) var errorMessage: String?

    private var task: Task<Void, Never>?
    private var generation = 0

    struct ApplyOutcome: Equatable, Sendable {
        let applied: Bool
        let status: ImageAlphaBoundsCore.Status
        let crop: ImageAlphaBoundsCore.PixelRect?
        let canvasWidth: Int
        let canvasHeight: Int
        let outputWidth: Int
        let outputHeight: Int
        let revision: Int
    }

    private struct ScanInput: @unchecked Sendable {
        let source: CGImage
        let scanRect: ImageAlphaBoundsCore.PixelRect
        let format: ImagePixelFormat
        let threshold: Int
        let padding: Int
        let revision: Int
    }

    init(document: ImageEditorDocument,
         injectedPreview: ImageAlphaBoundsCore.Result? = nil,
         injectedRevision: Int? = nil) {
        self.document = document
        if let injectedPreview {
            preview = injectedPreview
            previewRevision = injectedRevision ?? document.revision
            previewGeneration = 1
        }
    }

    /// UI 参数变化入口：150ms 合并、取消旧任务。
    func requestPreview(threshold: Int, padding: Int, scanFullCanvas: Bool) {
        generation &+= 1
        let gen = generation
        task?.cancel()
        scanning = true
        progress = 0
        preview = nil
        stale = false
        errorCode = nil
        errorMessage = nil
        task = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, let self, self.generation == gen else { return }
            let outcome = await self.scan(generation: gen, threshold: threshold,
                                          padding: padding,
                                          scanFullCanvas: scanFullCanvas)
            guard !Task.isCancelled, self.generation == gen else { return }
            self.scanning = false
            self.applyOutcome(outcome, generation: gen)
        }
    }

    /// 命令面预览入口：立即扫描并等待结果（也更新已发布预览供下一步 apply）。
    func previewNow(threshold: Int, padding: Int, scanFullCanvas: Bool) async
        -> Result<ImageAlphaTrimPreview, ImageAlphaBoundsCore.Failure> {
        generation &+= 1
        let gen = generation
        task?.cancel()
        scanning = true
        progress = 0
        preview = nil
        stale = false
        errorCode = nil
        errorMessage = nil
        let outcome = await scan(generation: gen, threshold: threshold,
                                 padding: padding, scanFullCanvas: scanFullCanvas)
        guard generation == gen, !Task.isCancelled else {
            scanning = false
            return .failure(.cancelled)
        }
        scanning = false
        switch outcome {
        case .failure(let failure):
            errorCode = failure.code
            errorMessage = failure.message
            return .failure(failure)
        case .success(let previewValue):
            preview = previewValue.result
            previewRevision = previewValue.revision
            previewGeneration = gen
            stale = false
            errorCode = nil
            errorMessage = nil
            return .success(previewValue)
        }
    }

    func cancelPreview() {
        generation &+= 1
        task?.cancel()
        task = nil
        scanning = false
        progress = 0
    }

    private func applyOutcome(_ outcome: Result<ImageAlphaTrimPreview,
                                               ImageAlphaBoundsCore.Failure>,
                              generation gen: Int) {
        switch outcome {
        case .failure(let failure):
            if failure == .cancelled { return }
            errorCode = failure.code
            errorMessage = failure.message
        case .success(let previewValue):
            preview = previewValue.result
            previewRevision = previewValue.revision
            previewGeneration = gen
            stale = false
            errorCode = nil
            errorMessage = nil
        }
    }

    private func scan(generation gen: Int, threshold: Int, padding: Int,
                      scanFullCanvas: Bool) async
        -> Result<ImageAlphaTrimPreview, ImageAlphaBoundsCore.Failure> {
        if let failure = ImageAlphaBoundsCore.validate(threshold: threshold, padding: padding) {
            return .failure(failure)
        }
        if document.frameSequence != nil { return .failure(.unsupportedAnimation) }
        let canvasW = Int(document.canvasSize.width.rounded())
        let canvasH = Int(document.canvasSize.height.rounded())
        guard canvasW > 0, canvasH > 0 else { return .failure(.imageUnavailable) }
        if canvasW * canvasH > ImageAlphaBoundsCore.maxCanvasPixels {
            return .failure(.tooLarge)
        }
        var attempts = 0
        while true {
            if Task.isCancelled || generation != gen { return .failure(.cancelled) }
            let revision = document.revision
            let crop = document.cropRect.map { rect in
                ImageAlphaBoundsCore.PixelRect(
                    x: Int(rect.minX.rounded()), y: Int(rect.minY.rounded()),
                    width: Int(rect.width.rounded()), height: Int(rect.height.rounded()))
            }
            let scanRect = ImageAlphaBoundsCore.scanRect(
                canvasWidth: canvasW, canvasHeight: canvasH,
                currentCrop: crop, scanFullCanvas: scanFullCanvas)
            guard let source = document.composite() else {
                return .failure(.imageUnavailable)
            }
            let input = ScanInput(source: source, scanRect: scanRect,
                                  format: document.pixelFormat,
                                  threshold: threshold, padding: padding,
                                  revision: revision)
            let scanResult = await Self.performScan(input: input) { [weak self] value in
                guard let model = self else { return }
                await MainActor.run {
                    guard model.generation == gen else { return }
                    model.progress = value
                }
            }
            if scanResult.cancelled || Task.isCancelled || generation != gen {
                return .failure(.cancelled)
            }
            if document.revision != revision {
                stale = true
                attempts += 1
                if attempts >= 3 { return .failure(.stale) }
                continue
            }
            let evaluated = ImageAlphaBoundsCore.evaluate(
                canvasWidth: canvasW, canvasHeight: canvasH,
                currentCrop: crop, scanFullCanvas: scanFullCanvas,
                threshold: threshold, padding: padding,
                contentBounds: scanResult.bounds)
            return .success(ImageAlphaTrimPreview(result: evaluated, revision: revision))
        }
    }

    nonisolated private static func performScan(
        input: ScanInput,
        onProgress: @escaping @Sendable (Double) async -> Void
    ) async -> (bounds: ImageAlphaBoundsCore.ContentBounds?, cancelled: Bool) {
        let tileSize = 512
        let width = input.scanRect.width
        let height = input.scanRect.height
        guard width > 0, height > 0 else { return (nil, false) }
        let bpc = input.format.clampedBitDepth >= 16 ? 2 : 1
        let tilesX = (width + tileSize - 1) / tileSize
        let tilesY = (height + tileSize - 1) / tileSize
        let total = max(1, tilesX * tilesY)
        var done = 0
        var overall: ImageAlphaBoundsCore.ContentBounds?
        for ty in stride(from: 0, to: height, by: tileSize) {
            for tx in stride(from: 0, to: width, by: tileSize) {
                if Task.isCancelled { return (nil, true) }
                let tw = min(tileSize, width - tx)
                let th = min(tileSize, height - ty)
                let canvasX = input.scanRect.x + tx
                let canvasY = input.scanRect.y + ty
                guard let crop = input.source.cropping(to: CGRect(
                    x: canvasX, y: canvasY, width: tw, height: th)) else {
                    done += 1
                    await onProgress(Double(done) / Double(total))
                    continue
                }
                let bytesPerRow = ((tw * 4 * bpc + 63) / 64) * 64
                var buffer = [UInt8](repeating: 0, count: bytesPerRow * th)
                var tileBounds: ImageAlphaBoundsCore.ContentBounds?
                buffer.withUnsafeMutableBytes { raw in
                    guard let base = raw.baseAddress,
                          let ctx = CGContext(data: base, width: tw, height: th,
                                              bitsPerComponent: bpc * 8,
                                              bytesPerRow: bytesPerRow,
                                              space: input.format.cgColorSpace,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                    else { return }
                    ctx.interpolationQuality = .none
                    ctx.draw(crop, in: CGRect(x: 0, y: 0, width: tw, height: th))
                    tileBounds = ImageAlphaBoundsCore.scanTile(
                        bytes: UnsafeRawPointer(base), width: tw, height: th,
                        rowBytes: bytesPerRow, bytesPerComponent: bpc,
                        threshold: input.threshold)
                }
                if let tileBounds {
                    let absolute = ImageAlphaBoundsCore.ContentBounds(
                        minX: canvasX + tileBounds.minX, minY: canvasY + tileBounds.minY,
                        maxX: canvasX + tileBounds.maxX, maxY: canvasY + tileBounds.maxY)
                    overall = ImageAlphaBoundsCore.merge(overall, absolute)
                }
                done += 1
                await onProgress(Double(done) / Double(total))
            }
        }
        return (overall, false)
    }

    /// 应用预览：无 await 校验 revision/generation，changed 时 setCrop 一次 undo；
    /// unchanged/no-content 成功无操作不新增 undo。
    func apply(expectedRevision: Int, generation expectedGeneration: Int? = nil)
        -> Result<ApplyOutcome, ImageAlphaBoundsCore.Failure> {
        if document.frameSequence != nil { return .failure(.unsupportedAnimation) }
        if let errorCode {
            if let error = ImageAlphaBoundsCore.Failure.allCasesFirst(code: errorCode) {
                return .failure(error)
            }
        }
        guard let preview else { return .failure(.noPreview) }
        guard !stale, previewRevision == document.revision,
              expectedRevision == document.revision,
              expectedGeneration == nil || expectedGeneration == previewGeneration else {
            return .failure(.stale)
        }
        if document.frameSequence != nil { return .failure(.unsupportedAnimation) }
        if preview.status != .changed {
            return .success(ApplyOutcome(
                applied: false, status: preview.status, crop: preview.suggestedCrop,
                canvasWidth: preview.canvasWidth, canvasHeight: preview.canvasHeight,
                outputWidth: preview.outputWidth, outputHeight: preview.outputHeight,
                revision: document.revision))
        }
        let target: CGRect? = preview.suggestedCrop.map { rect in
            CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        }
        let before = document.revision
        document.setCrop(target)
        guard document.revision != before else {
            return .success(ApplyOutcome(
                applied: false, status: preview.status, crop: preview.suggestedCrop,
                canvasWidth: preview.canvasWidth, canvasHeight: preview.canvasHeight,
                outputWidth: preview.outputWidth, outputHeight: preview.outputHeight,
                revision: document.revision))
        }
        let outcome = ApplyOutcome(
            applied: true, status: .changed, crop: preview.suggestedCrop,
            canvasWidth: preview.canvasWidth, canvasHeight: preview.canvasHeight,
            outputWidth: preview.outputWidth, outputHeight: preview.outputHeight,
            revision: document.revision)
        self.preview = nil
        previewRevision = document.revision
        previewGeneration = previewGeneration
        generation &+= 1
        task?.cancel()
        scanning = false
        progress = 0
        stale = false
        errorCode = nil
        errorMessage = nil
        return .success(outcome)
    }
}

private extension ImageAlphaBoundsCore.Failure {
    static func allCasesFirst(code: String) -> ImageAlphaBoundsCore.Failure? {
        let all: [ImageAlphaBoundsCore.Failure] = [
            .invalidThreshold, .invalidPadding, .unsupportedAnimation, .tooLarge,
            .imageUnavailable, .cancelled, .stale, .noPreview,
        ]
        return all.first { $0.code == code }
    }
}
