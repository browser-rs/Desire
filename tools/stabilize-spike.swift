// 视频防抖 spike（v0.9.22 ⑤-1）：合成抖动片段 → Vision 平移配准 → 平滑路径 →
// CoreImage 校正 → 输出视频 → 在输出上重测残余运动。只用于判据，不链入应用。
//
// 用法：stabilize-spike <input.mp4> <output.mp4> [smoothWindow] [marginPercent]
// 输出：一行 JSON（frame 数 / 输入与输出的帧间运动 RMS / 下降百分比 / 平均耗时 /
// 最大校正位移 / 是否触边）。
import AVFoundation
import CoreImage
import CoreVideo
import Foundation
import Vision

let args = CommandLine.arguments
guard args.count >= 3 else {
    FileHandle.standardError.write(Data("usage: stabilize-spike <in> <out> [window] [margin%]\n".utf8))
    exit(2)
}
let inputURL = URL(fileURLWithPath: args[1])
let outputURL = URL(fileURLWithPath: args[2])
let smoothWindow = max(3, Int(args.count > 3 ? args[3] : "") ?? 15)
let marginPercent = max(0, Double(args.count > 4 ? args[4] : "") ?? 5)

let asset = AVURLAsset(url: inputURL)
guard let track = asset.tracks(withMediaType: .video).first else {
    print("{\"error\":\"no video track\"}")
    exit(1)
}
let natural = track.naturalSize.applying(track.preferredTransform)
let width = max(2, Int(abs(natural.width).rounded()))
let height = max(2, Int(abs(natural.height).rounded()))
let nominalFPS = track.nominalFrameRate > 0 ? track.nominalFrameRate : 30

func pixelBuffer(from image: CGImage, pool: CVPixelBufferPool) -> CVPixelBuffer? {
    var buffer: CVPixelBuffer?
    guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
          let buffer else { return nil }
    let context = CIContext(options: [.useSoftwareRenderer: false])
    context.render(CIImage(cgImage: image), to: buffer)
    return buffer
}

/// 缩到 320 宽做配准（全分辨率配准慢且没必要）。
func scaledCGImage(_ buffer: CVPixelBuffer) -> CGImage? {
    let ci = CIImage(cvPixelBuffer: buffer)
    let scale = 320.0 / max(1, ci.extent.width)
    let scaled = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    return CIContext(options: [.useSoftwareRenderer: false])
        .createCGImage(scaled, from: scaled.extent)
}

/// 返回相邻帧的位移（在缩略图坐标系里，后续按比例放大）。
func translation(target: CGImage, current: CGImage) -> CGPoint? {
    let request = VNTranslationalImageRegistrationRequest(targetedCGImage: target, options: [:])
    let handler = VNImageRequestHandler(cgImage: current, options: [:])
    do { try handler.perform([request]) } catch { return nil }
    guard let observation = request.results?.first as? VNImageTranslationAlignmentObservation else {
        return nil
    }
    let transform = observation.alignmentTransform
    return CGPoint(x: transform.tx, y: transform.ty)
}

// MARK: - 第一遍：读帧 + 估计轨迹

let reader: AVAssetReader
do {
    reader = try AVAssetReader(asset: asset)
} catch {
    print("{\"error\":\"reader: \(error.localizedDescription)\"}")
    exit(1)
}
let settings: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
]
let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
output.alwaysCopiesSampleData = true
guard reader.canAdd(output) else {
    print("{\"error\":\"cannot add reader output\"}")
    exit(1)
}
reader.add(output)
guard reader.startReading() else {
    print("{\"error\":\"reader did not start\"}")
    exit(1)
}

var frames: [CVPixelBuffer] = []
var thumbnails: [CGImage] = []
while let sample = output.copyNextSampleBuffer() {
    guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
    frames.append(buffer)
    if let thumb = scaledCGImage(buffer) { thumbnails.append(thumb) }
}
guard frames.count > 2, thumbnails.count == frames.count else {
    print("{\"error\":\"not enough frames\"}")
    exit(1)
}

let scaleToFull = Double(width) / 320.0
var motion: [CGPoint] = [.zero]
for index in 1..<thumbnails.count {
    let raw = translation(target: thumbnails[index - 1], current: thumbnails[index]) ?? .zero
    motion.append(CGPoint(x: raw.x * scaleToFull, y: raw.y * scaleToFull))
}
for (i, m) in motion.prefix(12).enumerated() {
    FileHandle.standardError.write(Data("motion[\(i)] = (\(m.x), \(m.y))\n".utf8))
}
var path: [CGPoint] = [.zero]
for index in 1..<motion.count {
    path.append(CGPoint(x: path[index - 1].x + motion[index].x,
                        y: path[index - 1].y + motion[index].y))
}
func smooth(_ path: [CGPoint], window: Int) -> [CGPoint] {
    guard window > 1 else { return path }
    var out: [CGPoint] = []
    out.reserveCapacity(path.count)
    let half = window / 2
    for index in path.indices {
        let low = max(0, index - half)
        let high = min(path.count - 1, index + half)
        var sum = CGPoint.zero
        for j in low...high { sum.x += path[j].x; sum.y += path[j].y }
        let count = Double(high - low + 1)
        out.append(CGPoint(x: sum.x / count, y: sum.y / count))
    }
    return out
}
var smoothed = smooth(path, window: smoothWindow)
// 诊断：用已知合成轨迹替代估计，验证"校正的应用"本身是否正确。
if CommandLine.arguments.contains("--known") {
    path = (0..<frames.count).map { index in
        let t = Double(index) / Double(nominalFPS)
        return CGPoint(x: 50 * sin(2 * Double.pi * 2 * t),
                       y: 30 * sin(2 * Double.pi * 1.5 * t))
    }
    smoothed = [CGPoint](repeating: .zero, count: path.count)
}
var correction: [CGPoint] = []
var maxShift = 0.0
for index in path.indices {
    // Vision 的 alignmentTransform 是"把目标帧对齐到当前帧"的位移，累计轨迹与
    // 实际位移符号相反；校正量 = 实际轨迹 - 平滑轨迹。
    // y 轴在 Vision 的像素坐标系（左上原点）与 CoreImage（左下原点）之间翻转。
    let c = CGPoint(x: path[index].x - smoothed[index].x,
                    y: -(path[index].y - smoothed[index].y))
    correction.append(c)
    maxShift = max(maxShift, hypot(c.x, c.y))
}
let rmsInput = sqrt(motion.dropFirst().reduce(0.0) {
    $0 + $1.x * $1.x + $1.y * $1.y
} / Double(max(1, motion.count - 1)))

// MARK: - 第二遍：渲染校正后的视频

let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
])
writerInput.expectsMediaDataInRealTime = false
let adaptor = AVAssetWriterInputPixelBufferAdaptor(
    assetWriterInput: writerInput,
    sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
    ])
guard writer.canAdd(writerInput) else {
    print("{\"error\":\"cannot add writer input\"}")
    exit(1)
}
writer.add(writerInput)
guard writer.startWriting() else {
    print("{\"error\":\"writer did not start\"}")
    exit(1)
}
writer.startSession(atSourceTime: .zero)
let context = CIContext(options: [.useSoftwareRenderer: false])
let started = Date()
for (index, buffer) in frames.enumerated() {
    var image = CIImage(cvPixelBuffer: buffer)
    // 以中心放大（余量藏边界），再按校正位移平移。
    let scale = 1 + marginPercent / 100
    let centerX = CGFloat(width) / 2
    let centerY = CGFloat(height) / 2
    image = image
        .transformed(by: CGAffineTransform(translationX: -centerX, y: -centerY))
        .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        .transformed(by: CGAffineTransform(translationX: centerX, y: centerY))
    let c = correction[index]
    image = image.transformed(by: CGAffineTransform(translationX: c.x * scale,
                                                    y: c.y * scale))
    let extent = CGRect(x: 0, y: 0, width: width, height: height)
    image = image.cropped(to: extent)
    var rendered: CVPixelBuffer?
    guard CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &rendered) == kCVReturnSuccess,
          let rendered else {
        print("{\"error\":\"pixel buffer alloc failed at \(index)\"}")
        exit(1)
    }
    context.render(image, to: rendered)
    while !writerInput.isReadyForMoreMediaData { usleep(1_000) }
    let time = CMTime(value: CMTimeValue(index), timescale: CMTimeScale(nominalFPS))
    adaptor.append(rendered, withPresentationTime: time)
}
writerInput.markAsFinished()
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()
let elapsedMs = Date().timeIntervalSince(started) * 1000

// MARK: - 在输出上重测残余运动

let outAsset = AVURLAsset(url: outputURL)
guard let outTrack = outAsset.tracks(withMediaType: .video).first else {
    print("{\"error\":\"output has no video track\"}")
    exit(1)
}
let outReader = try AVAssetReader(asset: outAsset)
let outOutput = AVAssetReaderTrackOutput(track: outTrack, outputSettings: settings)
outReader.add(outOutput)
outReader.startReading()
var outThumbs: [CGImage] = []
while let sample = outOutput.copyNextSampleBuffer() {
    guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
    if let thumb = scaledCGImage(buffer) { outThumbs.append(thumb) }
}
var outMotion: [CGPoint] = []
for index in 1..<outThumbs.count {
    outMotion.append(translation(target: outThumbs[index - 1], current: outThumbs[index]) ?? .zero)
}
let rmsOutput = sqrt(outMotion.reduce(0.0) { $0 + $1.x * $1.x + $1.y * $1.y }
                     / Double(max(1, outMotion.count)))
let reduction = rmsInput > 0 ? (1 - rmsOutput / rmsInput) * 100 : 0
let payload: [String: Any] = [
    "frames": frames.count,
    "width": width,
    "height": height,
    "fps": Double(nominalFPS),
    "smoothWindow": smoothWindow,
    "marginPercent": marginPercent,
    "inputRMS": (rmsInput * 1000).rounded() / 1000,
    "outputRMS": (rmsOutput * 1000).rounded() / 1000,
    "reductionPercent": (reduction * 10).rounded() / 10,
    "maxCorrection": (maxShift * 10).rounded() / 10,
    "elapsedMsPerFrame": (elapsedMs / Double(frames.count) * 10).rounded() / 10,
    "outputBytes": (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int) ?? 0,
]
let json = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
print(String(data: json, encoding: .utf8) ?? "{}")
