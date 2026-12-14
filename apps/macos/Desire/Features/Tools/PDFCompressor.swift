import CoreGraphics
import Foundation
import ImageIO

/// PDF 压缩执行（v0.9.23 ⑦-2）：栅格化每页 → JPEG → 新 PDF，或逐页复制保留文字。
/// 输出必须是新文件（不覆盖源）；写后重开校验页数一致；临时文件落盘再替换。
nonisolated enum PDFCompressor {
    enum CompressError: LocalizedError {
        case invalidInput(String)
        case outputEqualsInput
        case emptyDocument
        case renderFailed(Int)
        case writeFailed(String)
        case verificationFailed

        var errorDescription: String? {
            switch self {
            case .invalidInput(let name):
                return String(localized: "Could not open \(name) as a PDF.")
            case .outputEqualsInput:
                return String(localized: "The output must be a different file from the source PDF.")
            case .emptyDocument:
                return String(localized: "The PDF has no pages to compress.")
            case .renderFailed(let page):
                return String(localized: "Could not render page \(page).")
            case .writeFailed(let message):
                return String(localized: "Could not write the compressed PDF: \(message)")
            case .verificationFailed:
                return String(localized: "The compressed PDF did not reopen with the same page count.")
            }
        }
    }

    static func compress(input: URL, output: URL, presetID: String? = nil,
                         password: String? = nil) throws -> PDFCompressCore.Report {
        guard input.standardizedFileURL != output.standardizedFileURL else {
            throw CompressError.outputEqualsInput
        }
        guard let preset = PDFCompressCore.preset(id: presetID) else {
            throw CompressError.writeFailed("unknown preset")
        }
        let document: CGPDFDocument
        do {
            document = try PDFRasterizer.openDocument(url: input, password: password)
        } catch {
            throw CompressError.invalidInput(input.lastPathComponent)
        }
        let pageCount = document.numberOfPages
        guard pageCount > 0 else { throw CompressError.emptyDocument }
        let inputBytes = (try? FileManager.default.attributesOfItem(atPath: input.path)[.size] as? Int) ?? 0

        let fm = FileManager.default
        let temp = fm.temporaryDirectory
            .appendingPathComponent("pdf-compress-\(UUID().uuidString).pdf")
        defer { try? fm.removeItem(at: temp) }
        do {
            let context: CGContext
            var initialBox = document.page(at: 1)?.getBoxRect(.cropBox)
                ?? CGRect(x: 0, y: 0, width: 612, height: 792)
            guard let consumer = CGDataConsumer(url: temp as CFURL),
                  let pdf = CGContext(consumer: consumer, mediaBox: &initialBox, nil) else {
                throw CompressError.writeFailed("could not create the PDF context")
            }
            context = pdf
            for index in 1...pageCount {
                guard let page = document.page(at: index) else {
                    throw CompressError.renderFailed(index)
                }
                var pageBox = page.getBoxRect(.cropBox)
                if pageBox.width <= 0 || pageBox.height <= 0 {
                    pageBox = page.getBoxRect(.mediaBox)
                }
                let boxData = withUnsafeBytes(of: pageBox) { Data($0) } as CFData
                let pageInfo = [kCGPDFContextMediaBox: boxData] as CFDictionary
                context.beginPDFPage(pageInfo)
                if preset.mode == .raster {
                    let pixels = PDFCompressCore.pixelSize(
                        pageWidth: Double(pageBox.width), pageHeight: Double(pageBox.height),
                        dpi: preset.rasterDPI)
                    guard let rendered = PDFRasterizer.render(
                        page: page, pixelWidth: pixels.width, pixelHeight: pixels.height),
                        let jpegImage = jpegRoundTrip(rendered, quality: preset.jpegQuality) else {
                        context.endPDFPage()
                        throw CompressError.renderFailed(index)
                    }
                    context.draw(jpegImage, in: CGRect(origin: .zero, size: pageBox.size))
                } else {
                    context.drawPDFPage(page)
                }
                context.endPDFPage()
            }
            context.closePDF()
        }

        // 写后校验：可重开且页数一致。
        guard let reopened = CGPDFDocument(temp as CFURL), reopened.numberOfPages == pageCount else {
            throw CompressError.verificationFailed
        }
        let directory = output.deletingLastPathComponent()
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if fm.fileExists(atPath: output.path) {
            _ = try fm.replaceItemAt(output, withItemAt: temp)
        } else {
            try fm.copyItem(at: temp, to: output)
        }
        let outputBytes = (try? fm.attributesOfItem(atPath: output.path)[.size] as? Int) ?? 0
        return PDFCompressCore.report(preset: preset, pages: pageCount,
                                      inputBytes: inputBytes, outputBytes: outputBytes)
    }

    /// CGImage → JPEG 数据 → 重新解码成 CGImage（让 PDF 里嵌的是压缩后的像素）。
    private static func jpegRoundTrip(_ image: CGImage, quality: Double) -> CGImage? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, "public.jpeg" as CFString, 1, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: min(1, max(0.05, quality)),
        ]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination),
              let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(jpegDataProviderSource: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
