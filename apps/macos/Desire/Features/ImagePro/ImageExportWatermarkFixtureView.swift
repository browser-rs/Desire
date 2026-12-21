import CoreGraphics
import SwiftUI

/// 离屏快照夹具（`imageexportwatermark`）：固定预览图 + 文本水印参数。
struct ImageExportWatermarkFixtureView: View {
    private static let samplePreview: CGImage? = {
        let width = 420, height = 264
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        let colors = [CGColor(red: 0.16, green: 0.35, blue: 0.55, alpha: 1),
                      CGColor(red: 0.72, green: 0.48, blue: 0.28, alpha: 1)] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: colors, locations: [0, 1]) {
            context.drawLinearGradient(gradient,
                                       start: CGPoint(x: 0, y: 0),
                                       end: CGPoint(x: width, y: height),
                                       options: [])
        }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.2))
        context.fill(CGRect(x: 36, y: 34, width: 160, height: 110))
        return context.makeImage()
    }()

    private static let sampleWatermark = ImageWatermarkParams(
        kind: .text, text: "Desire", position: 8, opacity: 0.72, scale: 0.09,
        rotation: -12, tile: false, tileSpacing: 0.25, colorHex: "#FFFFFF")

    var body: some View {
        ImageExportSheet(
            format: .constant("png"),
            quality: .constant(0.92),
            scale: .constant(1),
            profile: .constant("srgb"),
            depth: .constant(0),
            dpi: .constant(72),
            sharpen: .constant(0.15),
            watermarkEnabled: .constant(true),
            watermark: .constant(Self.sampleWatermark),
            previewSource: Self.samplePreview,
            onExport: { _ in })
        .frame(width: 760, height: 580)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("imageexportwatermark.fixture")
    }
}
