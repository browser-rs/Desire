import AppKit
import CoreGraphics
import CoreText
import Foundation
import PDFKit
import Vision

/// 扫描 PDF → 带不可见文本层的可搜索副本（v0.9.16 ⑦-2）。
///
/// 每页渲染成位图（保留视觉），用 Vision 识别文字，再在 CGPDFContext 上以
/// `.invisible` 文本模式写回同一位置；输出必须是新文件，失败删除半成品。
nonisolated enum SearchablePDFWriter {
    struct Result: Sendable {
        var pages: Int
        var textBlocks: Int
        var output: URL
    }

    enum WriteError: LocalizedError {
        case unreadable
        case encrypted
        case locked
        case signed
        case outputExists
        case samePath
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadable: "Could not read this PDF"
            case .encrypted: "Encrypted PDFs cannot be made searchable."
            case .locked: "Locked PDFs cannot be made searchable."
            case .signed: "Signed PDFs cannot be made searchable."
            case .outputExists: "Output already exists"
            case .samePath: "Output must differ from the source"
            case .writeFailed(let reason): "Could not write the searchable PDF: \(reason)"
            }
        }
    }

    static func makeSearchable(from source: URL, to output: URL) throws -> Result {
        guard source.standardizedFileURL != output.standardizedFileURL else {
            throw WriteError.samePath
        }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw WriteError.outputExists
        }
        guard let document = PDFDocument(url: source) else {
            throw WriteError.unreadable
        }
        if document.isEncrypted { throw WriteError.encrypted }
        if document.isLocked { throw WriteError.locked }
        if hasSignature(document) { throw WriteError.signed }
        guard document.pageCount > 0,
              let firstPage = document.page(at: 0) else {
            throw WriteError.unreadable
        }
        // 父 Pages 的 MediaBox 来自这里；传 .zero 会让页面变成 0×0，
        // PDFKit 读不到任何文本（pdftotext 仍能抽，v0.9.16 E2E 抓到）。
        var mediaBox = firstPage.bounds(for: .mediaBox)
        guard let consumer = CGDataConsumer(url: output as CFURL),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else { throw WriteError.writeFailed("could not create the PDF context") }

        var textBlocks = 0
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let size = bounds.size
            guard size.width > 1, size.height > 1 else { continue }
            let scale: CGFloat = 2
            let image = page.thumbnail(of: CGSize(width: size.width * scale,
                                                  height: size.height * scale),
                                       for: .mediaBox)
            guard let cgImage = image.cgImage(forProposedRect: nil, context: nil,
                                              hints: nil) else { continue }
            let observations = recognize(cgImage)
            let lines = observations.compactMap { observation -> PDFOCRCore.OCRLine? in
                guard let candidate = observation.topCandidates(1).first else {
                    return nil
                }
                return PDFOCRCore.OCRLine(
                    text: candidate.string,
                    confidence: Double(candidate.confidence),
                    box: observation.boundingBox)
            }
            let plan = PDFOCRCore.plan(pageIndex: index,
                                       width: Double(size.width),
                                       height: Double(size.height),
                                       lines: lines)
            let pageInfo: [CFString: Any] = [
                kCGPDFContextMediaBox: CGRect(origin: .zero, size: size)
            ]
            context.beginPDFPage(pageInfo as CFDictionary)
            context.draw(cgImage, in: CGRect(origin: .zero, size: size))
            context.setTextDrawingMode(.invisible)
            for line in plan.lines {
                drawInvisible(line, in: context)
            }
            context.endPDFPage()
            textBlocks += plan.lines.count
        }
        context.closePDF()
        guard FileManager.default.fileExists(atPath: output.path) else {
            throw WriteError.writeFailed("no output produced")
        }
        return Result(pages: document.pageCount, textBlocks: textBlocks,
                      output: output)
    }

    private static func hasSignature(_ document: PDFDocument) -> Bool {
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            if page.annotations.contains(where: { $0.widgetFieldType == .signature }) {
                return true
            }
        }
        return false
    }

    private static func recognize(_ image: CGImage) -> [VNRecognizedTextObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = PDFOCRCore.recognitionLanguages
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
            return request.results ?? []
        } catch {
            return []
        }
    }

    private static func drawInvisible(_ line: PDFOCRCore.PlannedLine,
                                      in context: CGContext) {
        let font = CTFontCreateWithName("Helvetica" as CFString,
                                        CGFloat(line.fontSize), nil)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.clear,
        ]
        let attributed = NSAttributedString(string: line.text,
                                            attributes: attributes)
        let ctLine = CTLineCreateWithAttributedString(attributed)
        context.textPosition = CGPoint(x: line.rect.minX, y: line.rect.minY)
        CTLineDraw(ctLine, context)
    }
}
