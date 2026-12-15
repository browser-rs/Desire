import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// PDF 视觉对比 Service（v0.9.28 ⑦-1）：PDFKit 逐页渲染成白底方形 RGBA8 位图
/// （长边可调 400…1200，默认 800），比较交给 `PDFVisualDiffCore`；全部在
/// detached 任务里串行渲染并释放单页，不占主线程。
@MainActor
enum PDFVisualDiffService {
    enum Failure: LocalizedError, Sendable {
        case unreadable(String)
        case locked(String)

        var errorDescription: String? {
            switch self {
            case .unreadable(let name): "Could not read \(name)"
            case .locked(let name): "\(name) is password-protected — unlock it first"
            }
        }
    }

    struct Preview: Sendable {
        let aPNG: Data?
        let bPNG: Data?
    }

    static func compare(aURL: URL, bURL: URL,
                        options: PDFVisualDiffCore.Options = .init()) async
        -> Result<PDFVisualDiffCore.Report, Failure> {
        let aPath = aURL.path
        let bPath = bURL.path
        let opts = options
        return await Task.detached(priority: .userInitiated) {
            compareSync(aPath: aPath, bPath: bPath, options: opts)
        }.value
    }

    /// 选中页 A/B 预览 PNG（UI 覆盖查看按需加载；缺页一侧为 nil）。
    static func preview(aURL: URL, bURL: URL, pageIndex: Int, longEdge: Int = 800) async
        -> Result<Preview, Failure> {
        let aPath = aURL.path
        let bPath = bURL.path
        let size = PDFVisualDiffCore.clampedLongEdge(longEdge)
        return await Task.detached(priority: .userInitiated) {
            previewSync(aPath: aPath, bPath: bPath, pageIndex: pageIndex, longEdge: size)
        }.value
    }

    private nonisolated static func openDocument(_ path: String)
        -> Result<PDFDocument, Failure> {
        let name = URL(fileURLWithPath: path).lastPathComponent
        guard let doc = PDFDocument(url: URL(fileURLWithPath: path)) else {
            return .failure(.unreadable(name))
        }
        guard !doc.isLocked else { return .failure(.locked(name)) }
        return .success(doc)
    }

    private nonisolated static func compareSync(aPath: String, bPath: String,
                                               options: PDFVisualDiffCore.Options)
        -> Result<PDFVisualDiffCore.Report, Failure> {
        let aDoc: PDFDocument
        let bDoc: PDFDocument
        switch openDocument(aPath) {
        case .failure(let failure): return .failure(failure)
        case .success(let doc): aDoc = doc
        }
        switch openDocument(bPath) {
        case .failure(let failure): return .failure(failure)
        case .success(let doc): bDoc = doc
        }
        let maxPages = max(1, options.maxPages)
        let longEdge = PDFVisualDiffCore.clampedLongEdge(options.longEdge)
        let totalPages = max(aDoc.pageCount, bDoc.pageCount)
        var pages: [PDFVisualDiffCore.PageVisual] = []
        pages.reserveCapacity(totalPages)
        for index in 0..<totalPages {
            let pageIndex = index + 1
            if index >= maxPages {
                pages.append(.skipped(index: pageIndex))
                continue
            }
            let aPage = index < aDoc.pageCount ? aDoc.page(at: index) : nil
            let bPage = index < bDoc.pageCount ? bDoc.page(at: index) : nil
            if aPage == nil && bPage == nil {
                pages.append(.unavailable(index: pageIndex))
                continue
            }
            var aBitmap: PDFVisualDiffCore.Bitmap?
            var bBitmap: PDFVisualDiffCore.Bitmap?
            var failed = false
            if let aPage {
                if let bitmap = render(page: aPage, longEdge: longEdge) {
                    aBitmap = bitmap
                } else { failed = true }
            }
            if let bPage {
                if let bitmap = render(page: bPage, longEdge: longEdge) {
                    bBitmap = bitmap
                } else { failed = true }
            }
            if failed {
                pages.append(.unavailable(index: pageIndex))
                continue
            }
            pages.append(PDFVisualDiffCore.comparePage(index: pageIndex, a: aBitmap,
                                                       b: bBitmap, options: options))
        }
        return .success(PDFVisualDiffCore.report(pages: pages, maxPages: maxPages,
                                                  longEdge: longEdge))
    }

    private nonisolated static func previewSync(aPath: String, bPath: String,
                                               pageIndex: Int, longEdge: Int)
        -> Result<Preview, Failure> {
        let aDoc: PDFDocument
        let bDoc: PDFDocument
        switch openDocument(aPath) {
        case .failure(let failure): return .failure(failure)
        case .success(let doc): aDoc = doc
        }
        switch openDocument(bPath) {
        case .failure(let failure): return .failure(failure)
        case .success(let doc): bDoc = doc
        }
        let index = pageIndex - 1
        guard index >= 0 else { return .success(Preview(aPNG: nil, bPNG: nil)) }
        let aPage = index < aDoc.pageCount ? aDoc.page(at: index) : nil
        let bPage = index < bDoc.pageCount ? bDoc.page(at: index) : nil
        let aPNG = aPage.flatMap { render(page: $0, longEdge: longEdge) }.flatMap(pngData)
        let bPNG = bPage.flatMap { render(page: $0, longEdge: longEdge) }.flatMap(pngData)
        return .success(Preview(aPNG: aPNG, bPNG: bPNG))
    }

    private nonisolated static func render(page: PDFPage, longEdge: Int)
        -> PDFVisualDiffCore.Bitmap? {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let size = longEdge
        let bytesPerRow = size * 4
        var data = [UInt8](repeating: 255, count: size * size * 4)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &data, width: size, height: size,
                bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                    | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(size), height: CGFloat(size)))
        let scale = min(CGFloat(size) / bounds.width, CGFloat(size) / bounds.height)
        let drawWidth = bounds.width * scale
        let drawHeight = bounds.height * scale
        context.saveGState()
        context.translateBy(x: (CGFloat(size) - drawWidth) / 2,
                            y: (CGFloat(size) - drawHeight) / 2)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
        page.draw(with: .mediaBox, to: context)
        context.restoreGState()
        return PDFVisualDiffCore.Bitmap(width: size, height: size, rgba: data)
    }

    private nonisolated static func pngData(_ bitmap: PDFVisualDiffCore.Bitmap) -> Data? {
        let data = Data(bitmap.rgba)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(
                width: bitmap.width, height: bitmap.height,
                bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: bitmap.width * 4, space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false,
                intent: .defaultIntent) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
