import AppKit
import CoreGraphics

/// 白板 PDF 导出（v0.7.24）：整板离屏渲染成图 → 按 A4 逐页纵向切分
///（布局数学在 `WhiteboardPDFLayout`，可单测）。不画分享卡头部——PDF 是
/// "打印/归档"形态，板名走 PDF 元数据（kCGPDFContextTitle）。
enum WhiteboardPDFExport {
    struct PDFResult {
        var data: Data
        var pages: Int
        var complete: Bool
        var truncated: Bool
        var warnings: [String]
        var pagination: String = "geometric-fallback"
        var avoidedSplits: Int = 0
        var splitCount: Int = 0
        var fallbackReason: String? = nil
    }

    /// 兼容旧调用（只关心 data/pages）。完整结果用 `pdfResult`。
    static func pdfData(board: WhiteboardSpec) async throws -> (data: Data, pages: Int) {
        let result = try await pdfResult(board: board)
        return (result.data, result.pages)
    }

    /// 导出 PDF 并如实返回渲染错误/高度截断（v0.9.34 O-06）。
    static func pdfResult(board: WhiteboardSpec, includeComments: Bool = false) async throws -> PDFResult {
        let contentWidth = CGFloat(WhiteboardPDFLayout.contentWidth)
        var forRender = board
        forRender.title = ""   // 标题走元数据，不在画布重复
        if includeComments, let comments = board.comments, !comments.isEmpty {
            let body = WhiteboardComment.ordered(comments).map { comment in
                "- **\(comment.author)**: \(comment.text)"
            }.joined(separator: "\n")
            forRender.blocks.append(WhiteboardBlock(type: WhiteboardBlock.Kind.note,
                                                    title: "Comments", content: body))
        }
        let rendered = try await BoardRenderService.shared.render(forRender, width: contentWidth)
        var warnings = rendered.errors
        let truncated = rendered.image.size.height >= 11_999
        let image = rendered.image
        guard image.size.height > 1,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw NSError(domain: "WhiteboardPDF", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "白板渲染成图失败"])
        }
        let totalHeight = Double(image.size.height)
        var slices = WhiteboardPDFLayout.slices(scaledHeight: totalHeight)
        var pagination = "geometric-fallback"
        var avoided = 0
        var splitCount = 0
        var fallbackReason: String? = nil
        let contentPageHeight = WhiteboardPDFLayout.contentHeight
        if !rendered.cardRects.isEmpty, rendered.renderedHeight > 1 {
            let scale = totalHeight / rendered.renderedHeight
            let atoms = rendered.cardRects.map { card in
                let top = card.top * scale
                let bottom = card.bottom * scale
                return PrintPaginationCore.Atomic(
                    id: card.id, top: top, bottom: bottom,
                    allowSplit: (bottom - top) > contentPageHeight)
            }
            switch PrintPaginationCore.plan(
                atomics: atoms, contentHeight: totalHeight,
                pageWidth: WhiteboardPDFLayout.contentWidth, pageHeight: contentPageHeight) {
            case .success(let plan) where plan.mode == .exact && !plan.slices.isEmpty:
                slices = plan.slices.map { (top: $0.top, height: $0.height) }
                pagination = "block-boundary"
                avoided = plan.avoidedSplits
                splitCount = plan.splitAtomicIDs.count
            case .success(let plan):
                fallbackReason = plan.fallbackReason ?? "no-atoms"
                warnings.append("pagination-geometric-fallback")
            case .failure(let error):
                fallbackReason = error.code
                warnings.append("pagination-geometric-fallback")
            }
        } else {
            fallbackReason = "no-card-rects"
            warnings.append("pagination-geometric-fallback")
        }
        guard !slices.isEmpty else {
            throw NSError(domain: "WhiteboardPDF", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "白板是空的"])
        }
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data) else {
            throw NSError(domain: "WhiteboardPDF", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "PDF 容器创建失败"])
        }
        var mediaBox = CGRect(x: 0, y: 0,
                              width: WhiteboardPDFLayout.pageWidth,
                              height: WhiteboardPDFLayout.pageHeight)
        let info: [String: Any] = [kCGPDFContextTitle as String: board.title]
        guard let context = CGContext(consumer: consumer, mediaBox: &mediaBox, info as CFDictionary) else {
            throw NSError(domain: "WhiteboardPDF", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "PDF 上下文创建失败"])
        }
        let margin = CGFloat(WhiteboardPDFLayout.margin)
        let contentHeight = CGFloat(WhiteboardPDFLayout.contentHeight)
        let contentRect = CGRect(x: margin, y: margin, width: contentWidth, height: contentHeight)
        for slice in slices {
            context.beginPDFPage(nil)
            context.saveGState()
            let clipHeight = min(max(1, CGFloat(slice.height)), contentHeight)
            let clipRect = CGRect(x: margin, y: contentRect.maxY - clipHeight,
                                  width: contentWidth, height: clipHeight)
            context.clip(to: clipRect)
            // CG 原点在左下：图顶对齐"内容区顶 + 已切掉的 top"，随 top 上移。
            let imageBottom = contentRect.maxY + CGFloat(slice.top) - image.size.height
            context.draw(cgImage, in: CGRect(x: margin, y: imageBottom,
                                             width: contentWidth, height: image.size.height))
            context.restoreGState()
            context.endPDFPage()
        }
        context.closePDF()
        let complete = warnings.isEmpty && !truncated
        return PDFResult(data: data as Data, pages: slices.count,
                         complete: complete, truncated: truncated, warnings: warnings,
                         pagination: pagination, avoidedSplits: avoided,
                         splitCount: splitCount, fallbackReason: fallbackReason)
    }

    /// 旧兼容包装（只返回 data/pages）。
    static func pdfDataLegacy(board: WhiteboardSpec) async throws -> (data: Data, pages: Int) {
        let result = try await pdfResult(board: board)
        return (result.data, result.pages)
    }
}
