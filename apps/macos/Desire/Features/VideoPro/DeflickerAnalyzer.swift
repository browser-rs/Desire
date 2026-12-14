import AVFoundation
import CoreGraphics
import Foundation

/// 去闪烁分析（v0.9.24 ⑤-1）：按采样间隔从片段源取帧，降采样到 32×32 灰度
/// 取平均亮度，再交 `DeflickerCore` 算逐帧增益。最多 240 点。
@MainActor
enum DeflickerAnalyzer {
    struct Result: Sendable {
        let samples: [Double]
        let interval: Double
        let gains: [Double]
    }

    enum Failure: LocalizedError {
        case noSource
        case tooShort
        case unreadable

        var errorDescription: String? {
            switch self {
            case .noSource: return "Deflicker needs a video clip with a source file."
            case .tooShort: return "Clip is too short to analyze for deflicker."
            case .unreadable: return "Could not read frames from this video for deflicker."
            }
        }
    }

    static func analyze(url: URL, sourceStart: Double, sourceDuration: Double,
                        strength: Double, interval requested: Double = 0.25) async throws -> Result {
        guard FileManager.default.fileExists(atPath: url.path) else { throw Failure.noSource }
        let asset = AVURLAsset(url: url)
        let assetDuration = (try? await asset.load(.duration).seconds) ?? 0
        guard assetDuration.isFinite, assetDuration > 0 else { throw Failure.unreadable }
        let start = min(max(0, sourceStart), max(0, assetDuration - 0.05))
        let available = assetDuration - start
        let duration = min(sourceDuration > 0 ? sourceDuration : available, available)
        guard duration.isFinite, duration >= 0.2 else { throw Failure.tooShort }
        let interval = min(2, max(0.1, requested))
        let wanted = Int((duration / interval).rounded(.down)) + 1
        let count = min(DeflickerCore.maxSamples, max(DeflickerCore.minSamples, wanted))
        let step = count > 1 ? min(interval, duration / Double(count - 1)) : interval
        var times: [CMTime] = []
        for index in 0..<count {
            let seconds = min(assetDuration - 0.001, start + Double(index) * step)
            times.append(CMTime(seconds: seconds, preferredTimescale: 600))
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 64, height: 64)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)
        var samples: [Double] = []
        do {
            for try await part in generator.images(for: times) {
                let image = try part.image
                samples.append(meanLuminance(image))
            }
        } catch {
            throw Failure.unreadable
        }
        guard samples.count >= DeflickerCore.minSamples else { throw Failure.unreadable }
        let gains = DeflickerCore.gains(samples: samples, strength: strength)
        return Result(samples: samples, interval: step, gains: gains)
    }

    /// 32×32 设备灰度平均亮度（0…1）。
    nonisolated static func meanLuminance(_ image: CGImage) -> Double {
        let side = 32
        var bytes = [UInt8](repeating: 0, count: side * side)
        guard let ctx = CGContext(data: &bytes, width: side, height: side,
                                  bitsPerComponent: 8, bytesPerRow: side,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return 0
        }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let total = bytes.reduce(0) { $0 + Int($1) }
        return Double(total) / Double(side * side * 255)
    }
}
