import CoreImage
import Foundation
#if canImport(CoreImage.CIFilterBuiltins)
import CoreImage.CIFilterBuiltins
#endif

/// 调色管线（v0.8.89）：把 `ColorGrade` 变成一串 Core Image 滤镜。预览与导出
/// 都经 `GradedVideoCompositor` 走这一份代码。全部 nonisolated——合成器在 AVF
/// 的后台线程上调用。
///
/// 顺序：曝光 → 色温/色调 → 高光/阴影（色调曲线）→ 对比/饱和 → LUT（按强度混合）
/// → 锐化 → 暗角。全中性时不挂任何滤镜（图层原样进合成）。
nonisolated enum ColorGrading {

    /// 给图像套上调色。`lut` 由调用方按路径解析缓存（合成器指令里带着）。
    static func apply(_ grade: TimelineCore.ColorGrade, lut: TimelineCore.ColorLUT?,
                      to image: CIImage) -> CIImage {
        var out = image
        if grade.exposure != 0 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = out
            f.ev = Float(grade.exposure)
            out = f.outputImage ?? out
        }
        if grade.warmth != 0 || grade.tint != 0 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = out
            // 符号实测：neutral.x 增大 = 变暖（+0.6 在灰片上 R−B ≈ +10）。
            f.neutral = CIVector(x: 6500 + 2000 * grade.warmth, y: 120 * grade.tint)
            out = f.outputImage ?? out
        }
        if grade.highlights != 0 || grade.shadows != 0 {
            // 四分点亮/压：阴影动 0.25 点，高光动 0.75 点，端点不动。
            let f = CIFilter.toneCurve()
            f.inputImage = out
            f.point0 = CGPoint(x: 0, y: 0)
            f.point1 = CGPoint(x: 0.25, y: min(0.5, max(0, 0.25 + 0.25 * grade.shadows)))
            f.point2 = CGPoint(x: 0.5, y: 0.5)
            f.point3 = CGPoint(x: 0.75, y: min(1, max(0.5, 0.75 + 0.25 * grade.highlights)))
            f.point4 = CGPoint(x: 1, y: 1)
            out = f.outputImage ?? out
        }
        if grade.contrast != 0 || grade.saturation != 0 {
            let f = CIFilter.colorControls()
            f.inputImage = out
            f.brightness = 0
            f.contrast = Float(1 + grade.contrast)
            f.saturation = Float(max(0, 1 + grade.saturation))
            out = f.outputImage ?? out
        }
        if let lut {
            if grade.lutIntensity >= 1 {
                out = colorCube(lut, input: out)
            } else if grade.lutIntensity > 0 {
                let graded = colorCube(lut, input: out)
                let f = CIFilter.dissolveTransition()
                f.inputImage = graded
                f.targetImage = out
                f.time = Float(grade.lutIntensity)
                out = f.outputImage ?? out
            }
        }
        if grade.sharpen > 0 {
            let f = CIFilter.unsharpMask()
            f.inputImage = out
            f.radius = 2.5
            f.intensity = Float(grade.sharpen * 1.5)
            out = f.outputImage ?? out
        }
        if grade.vignette > 0 {
            let f = CIFilter.vignette()
            f.inputImage = out
            f.intensity = Float(grade.vignette)
            f.radius = 1.6
            out = f.outputImage ?? out
        }
        return out
    }

    /// `.cube` → CIColorCube。查表在 sRGB（伽马）空间做——绝大多数 LUT 就是按
    /// 显示空间设计的；非 0…1 输入域先做线性折算。
    private static func colorCube(_ lut: TimelineCore.ColorLUT, input: CIImage) -> CIImage {
        var image = input
        let span = lut.domainMax - lut.domainMin
        if abs(lut.domainMin) > 1e-6 || abs(span - 1) > 1e-6 {
            let f = CIFilter.colorMatrix()
            f.inputImage = image
            let s = CGFloat(1 / max(1e-9, span))
            f.rVector = CIVector(x: s, y: 0, z: 0, w: 0)
            f.gVector = CIVector(x: 0, y: s, z: 0, w: 0)
            f.bVector = CIVector(x: 0, y: 0, z: s, w: 0)
            f.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            f.biasVector = CIVector(x: -CGFloat(lut.domainMin) * s, y: -CGFloat(lut.domainMin) * s,
                                    z: -CGFloat(lut.domainMin) * s, w: 0)
            image = f.outputImage ?? image
        }
        let f = CIFilter.colorCube()
        f.inputImage = image
        f.cubeDimension = Float(lut.dimension)
        f.cubeData = Data(bytes: lut.rgba, count: lut.rgba.count * MemoryLayout<Float>.size)
        return f.outputImage ?? image
    }

    // MARK: - 烘焙 3D LUT（v0.9.28 ⑤-1）

    enum BakeError: Error, Equatable, LocalizedError {
        case invalidDimension
        case neutralGrade
        case renderFailed

        var errorDescription: String? {
            switch self {
            case .invalidDimension: return "LUT dimension must be 2-64"
            case .neutralGrade: return "grade has no effect"
            case .renderFailed: return "LUT bake failed"
            }
        }
    }

    /// 把当前片段完整 `ColorGrade`（滑杆 + 预设 + 已有 LUT 按 lutIntensity 混合）
    /// 烘焙成单位立方体 3D LUT：在 CI 工作色彩空间里采样 [0,1]³ 顶点并走同一
    /// `ColorGrading.apply` 管线；输出 clamp 0…1。全中性 grade 拒绝。
    static func bakedLUT(grade: TimelineCore.ColorGrade,
                         existingLUT: TimelineCore.ColorLUT?,
                         dimension: Int = 17)
        -> Result<TimelineCore.ColorLUT, BakeError> {
        guard (TimelineCore.ColorLUT.minDimension...TimelineCore.ColorLUT.maxDimension)
            .contains(dimension) else { return .failure(.invalidDimension) }
        guard let normalized = TimelineCore.ColorGrade.normalize(grade) else {
            return .failure(.neutralGrade)
        }
        let n = dimension
        let cubeCount = n * n * n
        let rowBytes = n * 4 * MemoryLayout<Float>.size
        var input = [Float](repeating: 0, count: cubeCount * 4)
        let denom = Float(n - 1)
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let index = ((b * n + g) * n + r) * 4
                    input[index] = Float(r) / denom
                    input[index + 1] = Float(g) / denom
                    input[index + 2] = Float(b) / denom
                    input[index + 3] = 1
                }
            }
        }
        let image = CIImage(
            bitmapData: Data(bytes: input, count: input.count * MemoryLayout<Float>.size),
            bytesPerRow: rowBytes,
            size: CGSize(width: n, height: n * n),
            format: .RGBAf,
            colorSpace: nil)
        let graded = apply(normalized, lut: existingLUT, to: image)
        var output = [Float](repeating: 0, count: cubeCount * 4)
        let extent = CGRect(x: 0, y: 0, width: CGFloat(n), height: CGFloat(n * n))
        let context = CIContext()
        output.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            context.render(graded, toBitmap: base, rowBytes: rowBytes, bounds: extent,
                           format: .RGBAf, colorSpace: nil)
        }
        var rgba = [Float](repeating: 1, count: cubeCount * 4)
        var finite = true
        for index in 0..<cubeCount {
            for channel in 0..<3 {
                let value = output[index * 4 + channel]
                if !value.isFinite { finite = false }
                rgba[index * 4 + channel] = value.isFinite ? min(1, max(0, value)) : 0
            }
            rgba[index * 4 + 3] = 1
        }
        guard finite else { return .failure(.renderFailed) }
        return .success(TimelineCore.ColorLUT(
            title: "Desire Grade",
            dimension: dimension,
            rgba: rgba,
            domainMin: 0,
            domainMax: 1))
    }

    // MARK: - LUT 文件缓存（路径 + 修改时间 → 解析结果）

    private struct Entry {
        let modified: Date
        let result: Result<TimelineCore.ColorLUT, Error>
    }
    nonisolated(unsafe) private static var cache: [String: Entry] = [:]
    private static let lock = NSLock()

    /// 读取并解析 .cube；文件没变用缓存。失败返回 Error（调用方决定如何呈现）。
    static func loadLUT(path: String) throws -> TimelineCore.ColorLUT {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let key = url.path
        let attrs = try? FileManager.default.attributesOfItem(atPath: key)
        let modified = (attrs?[.modificationDate] as? Date) ?? .distantPast
        lock.lock()
        if let entry = cache[key], entry.modified == modified {
            lock.unlock()
            return try entry.result.get()
        }
        lock.unlock()
        let result: Result<TimelineCore.ColorLUT, Error>
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            result = TimelineCore.ColorLUT.parse(text).mapError { $0 as Error }
        } catch {
            result = .failure(error)
        }
        lock.lock()
        cache[key] = Entry(modified: modified, result: result)
        lock.unlock()
        return try result.get()
    }

    /// 把一个 .cube 复制进受管目录（工程引用稳定路径，原文件挪走也不丢）。
    /// 已在目录里的原样返回。
    static func importLUT(from source: URL) throws -> URL {
        let dir = StorageRoot.directory.appendingPathComponent("VideoProLUTs", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if source.deletingLastPathComponent().standardizedFileURL == dir.standardizedFileURL {
            return source
        }
        let data = try Data(contentsOf: source)
        // 内容哈希前缀防重名
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in data.prefix(1 << 20) {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        let name = String(hash, radix: 16).prefix(8) + "-" + source.lastPathComponent
        let destination = dir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: destination.path) { return destination }
        try data.write(to: destination, options: .atomic)
        return destination
    }
}
