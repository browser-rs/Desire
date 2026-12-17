import AppKit
import CoreGraphics
import Foundation
import PDFKit

/// PDF 涂黑结果独立回读验证（v0.9.32 O-04）：打开输出副本重新取页文本/批注/
/// 页面边界；对被涂页渲染 144 DPI 并采样每个涂黑框内部亮度。不保留被涂文字。
@MainActor
enum PDFRedactionVerifier {
    static func verify(source: URL, output: URL,
                       redactedPages: Set<Int>,
                       rectsByPage: [Int: [CGRect]]) -> PDFRedactionVerifyCore.Report {
        if source.standardizedFileURL == output.standardizedFileURL {
            return PDFRedactionVerifyCore.preflightFailure(.outputSameAsSource)
        }
        guard let sourceDoc = PDFDocument(url: source),
              let outputDoc = PDFDocument(url: output) else {
            return PDFRedactionVerifyCore.preflightFailure(.outputUnreadable)
        }
        let sourceCount = sourceDoc.pageCount
        let outputCount = outputDoc.pageCount
        let total = max(sourceCount, outputCount)
        var observations: [PDFRedactionVerifyCore.PageObservation] = []
        observations.reserveCapacity(total)
        for index in 0..<total {
            let sourcePage = sourceDoc.page(at: index)
            let outputPage = outputDoc.page(at: index)
            let sourceText = normalizedLength(sourcePage?.string)
            let outputText = normalizedLength(outputPage?.string)
            let boundsMatch: Bool
            if let sp = sourcePage, let op = outputPage {
                let sb = sp.bounds(for: .mediaBox)
                let ob = op.bounds(for: .mediaBox)
                boundsMatch = abs(sb.width - ob.width) <= 1.0
                    && abs(sb.height - ob.height) <= 1.0
            } else {
                boundsMatch = false
            }
            let isRedacted = redactedPages.contains(index)
            var fractions: [Double] = []
            var lumas: [Double] = []
            if isRedacted, let outputPage, let rects = rectsByPage[index], !rects.isEmpty {
                let samples = samplePage(outputPage, rects: rects)
                fractions = samples.fractions
                lumas = samples.lumas
            }
            observations.append(.init(
                pageIndex: index,
                isRedacted: isRedacted,
                sourceTextLength: sourceText,
                outputTextLength: outputText,
                sourceAnnotations: sourcePage?.annotations.count ?? 0,
                outputAnnotations: outputPage?.annotations.count ?? 0,
                boundsMatch: boundsMatch,
                darkFractions: fractions,
                averageLumas: lumas))
        }
        return PDFRedactionVerifyCore.evaluate(sourcePages: sourceCount, pages: observations)
    }

    static func normalizedLength(_ text: String?) -> Int {
        guard let text else { return 0 }
        return text.unicodeScalars.reduce(into: 0) { count, scalar in
            if !CharacterSet.whitespacesAndNewlines.contains(scalar) { count += 1 }
        }
    }

    private static func samplePage(_ page: PDFPage, rects: [CGRect])
        -> (fractions: [Double], lumas: [Double]) {
        let box = page.bounds(for: .mediaBox)
        let rotation = ((page.rotation % 360) + 360) % 360
        let rotated = rotation == 90 || rotation == 270
        let displayW = rotated ? box.height : box.width
        let displayH = rotated ? box.width : box.height
        guard displayW > 0, displayH > 0 else {
            return (Array(repeating: 0, count: rects.count),
                    Array(repeating: 1, count: rects.count))
        }
        let cap: CGFloat = 2_000_000
        let scale = min(2.0, sqrt(max(1, cap / (displayW * displayH))))
        let target = NSSize(width: max(1, displayW * scale), height: max(1, displayH * scale))
        guard let thumb = page.thumbnail(of: target, for: .mediaBox) as NSImage?,
              let cg = thumb.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return (Array(repeating: 0, count: rects.count),
                    Array(repeating: 1, count: rects.count))
        }
        let sx = CGFloat(cg.width) / displayW
        let sy = CGFloat(cg.height) / displayH
        var fractions: [Double] = []
        var lumas: [Double] = []
        for rect in rects {
            let displayRect: CGRect
            switch rotation {
            case 90:
                displayRect = CGRect(x: rect.minY, y: rect.minX,
                                     width: rect.height, height: rect.width)
            case 180:
                displayRect = CGRect(x: box.width - rect.maxX, y: rect.minY,
                                     width: rect.width, height: rect.height)
            case 270:
                displayRect = CGRect(x: box.height - rect.maxY,
                                     y: box.width - rect.maxX,
                                     width: rect.height, height: rect.width)
            default:
                displayRect = CGRect(x: rect.minX, y: box.height - rect.maxY,
                                     width: rect.width, height: rect.height)
            }
            let insetX = 2 * sx
            let insetY = 2 * sy
            var pixelRect = CGRect(x: displayRect.minX * sx + insetX,
                                   y: displayRect.minY * sy + insetY,
                                   width: displayRect.width * sx - 2 * insetX,
                                   height: displayRect.height * sy - 2 * insetY)
            pixelRect = pixelRect.intersection(CGRect(x: 0, y: 0,
                                                      width: cg.width, height: cg.height))
            if pixelRect.width < 2 || pixelRect.height < 2 {
                pixelRect = CGRect(x: displayRect.minX * sx, y: displayRect.minY * sy,
                                   width: displayRect.width * sx,
                                   height: displayRect.height * sy)
                    .intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            }
            guard pixelRect.width >= 1, pixelRect.height >= 1,
                  let crop = cg.cropping(to: pixelRect.integral) else {
                fractions.append(0)
                lumas.append(1)
                continue
            }
            let sample = averageLuma(crop)
            fractions.append(sample.darkFraction)
            lumas.append(sample.averageLuma)
        }
        return (fractions, lumas)
    }

    private static func averageLuma(_ image: CGImage) -> (darkFraction: Double, averageLuma: Double) {
        let width = min(32, max(4, image.width))
        let height = min(32, max(4, image.height))
        var buffer = [UInt8](repeating: 255, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        buffer.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let context = CGContext(data: base, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return
            }
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var total = 0.0
        var dark = 0
        let pixels = width * height
        for index in 0..<pixels {
            let offset = index * 4
            let r = Double(buffer[offset]) / 255.0
            let g = Double(buffer[offset + 1]) / 255.0
            let b = Double(buffer[offset + 2]) / 255.0
            let luma = 0.299 * r + 0.587 * g + 0.114 * b
            total += luma
            if luma <= PDFRedactionVerifyCore.maxAverageLuma { dark += 1 }
        }
        return (Double(dark) / Double(max(1, pixels)), total / Double(max(1, pixels)))
    }
}
