import AppKit
import Foundation
import PDFKit

/// 涂黑副本导出 + 回读验证结果（v0.9.32 O-04）。验证失败时输出文件已删除。
struct PDFRedactionVerificationOutcome {
    let pages: Int
    let verification: PDFRedactionVerifyCore.Report
}

/// PDF 安全收尾（v0.9.20 ⑦-2，写层）：真涂黑（被涂页整页栅格化+黑块）、
/// 文字水印（逐页栅格化+平铺文字）、打开密码（PDFKit 写选项）。
/// 三者**输出必须是新文件**，拒绝覆盖源；涂黑/水印复用 flatten 的栅格化路径
///（含 v0.9.20 H5 的旋转修正）；已加密/锁定/带签名域的拒绝复用
/// `formFlattenRefusal` 的判断。
@MainActor
extension PDFWorkbenchModel {

    /// 涂黑/水印/加密共用的前置拒绝与输出校验。返回错误文案（nil = 可以继续）。
    /// 查看器入口在取到目标路径后先问一次，好在面板里说清原因（v0.9.21 ⑦-1b）。
    func securityRefusal(output: URL) -> String? {
        if PDFWorkbenchRegistry.shared.fileURL?.standardizedFileURL
            == output.standardizedFileURL {
            return String(localized: "Output must differ from the source")
        }
        if FileManager.default.fileExists(atPath: output.path) {
            return String(localized: "Output already exists")
        }
        if let refusal = formFlattenRefusal {
            return refusal.message
        }
        return nil
    }

    /// 逐页栅格化重建文档：`transform` 在每页的位图画布上作画
    ///（pageRect 为该页的显示方向尺寸，坐标原点左上、y 向下）。
    /// `rasterizing` = 要重画的页号；nil = 全部。不在其中的页**原样保留**——涂黑不该让
    /// 没涂的页也丢了可选文字（v0.9.21 ⑦-1b 改；水印仍逐页重绘，传 nil）。
    private func rebuildRasterized(
        to url: URL,
        rasterizing: Set<Int>? = nil,
        transform: (Int, CGContext, CGRect, CGFloat) -> Void) -> Int? {
        guard document.pageCount > 0 else { return nil }
        let out = PDFDocument()
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            if let rasterizing, !rasterizing.contains(index) {
                out.insert(page, at: out.pageCount)
                continue
            }
            let box = page.bounds(for: .mediaBox)
            let rotated = [90, 270].contains(((page.rotation % 360) + 360) % 360)
            let scale: CGFloat = 2
            let width = max(1, box.width * scale)
            let height = max(1, box.height * scale)
            let pixelSize = rotated
                ? CGSize(width: height, height: width)
                : CGSize(width: width, height: height)
            let image = page.thumbnail(of: pixelSize, for: .mediaBox)
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                continue
            }
            let canvas = CGContext(data: nil, width: Int(pixelSize.width),
                                   height: Int(pixelSize.height), bitsPerComponent: 8,
                                   bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            guard let canvas else { continue }
            canvas.setFillColor(CGColor(gray: 1, alpha: 1))
            canvas.fill(CGRect(origin: .zero, size: pixelSize))
            canvas.draw(cg, in: CGRect(origin: .zero, size: pixelSize))
            canvas.scaleBy(x: scale, y: scale)
            // 位图 y 轴向下：转成页面坐标（y 向上）供调用方画。
            let pageRect = CGRect(x: 0, y: 0,
                                  width: pixelSize.width / scale,
                                  height: pixelSize.height / scale)
            canvas.saveGState()
            canvas.translateBy(x: 0, y: pageRect.height)
            canvas.scaleBy(x: 1, y: -1)
            transform(index, canvas, pageRect, scale)
            canvas.restoreGState()
            // 页面显示尺寸保持原页点数（像素尺寸是 2x 渲染分辨率，不放大 PDF 页面）；
            // NSImage 逻辑尺寸用显示点数，PDFPage 才会把 2x 位图缩放到原页大小。
            let displayBounds = rotated
                ? CGSize(width: box.height, height: box.width)
                : box.size
            let painted = canvas.makeImage().flatMap { NSImage(cgImage: $0, size: displayBounds) }
            guard let painted, let flat = PDFPage(image: painted) else { continue }
            flat.setBounds(CGRect(origin: .zero, size: displayBounds), for: .mediaBox)
            out.insert(flat, at: out.pageCount)
        }
        guard out.pageCount > 0, out.write(to: url) else { return nil }
        return out.pageCount
    }

    /// 真涂黑：被涂页整页栅格化 + 黑块。区域内文字真的没了（该页不可搜索）。
    /// 返回经过独立回读验证的结果；验证失败时输出已删除。
    func redactRegionsVerified(pageIndex: Int, rects: [[Double]], to url: URL)
        -> PDFRedactionVerificationOutcome? {
        if securityRefusal(output: url) != nil {
            return nil
        }
        guard let page = document.page(at: pageIndex) else {
            return nil
        }
        let pageRect = page.bounds(for: .mediaBox)
        let validated: [CGRect]
        switch PDFSecurityCore.redactRects(rects, pageRect: pageRect) {
        case .success(let rects): validated = rects
        case .failure: return nil
        }
        return redactValidatedVerified([pageIndex: validated], to: url)
    }

    /// 兼容旧入口：仅在验证通过时返回涂黑页数。
    func redactRegions(pageIndex: Int, rects: [[Double]], to url: URL) -> Int? {
        guard let outcome = redactRegionsVerified(pageIndex: pageIndex, rects: rects, to: url),
              outcome.verification.isVerified else { return nil }
        return outcome.pages
    }

    /// 已校验区域的涂黑（键 = 0 起页号）：被涂页整页栅格化 + 黑块 + 独立验证。
    private func redactValidatedVerified(_ rectsByPage: [Int: [CGRect]], to url: URL)
        -> PDFRedactionVerificationOutcome? {
        guard let sourceURL = fileURL else { return nil }
        let paintedCount = rebuildRasterized(
            to: url, rasterizing: Set(rectsByPage.keys)) { index, canvas, pageCanvasRect, _ in
            guard let rects = rectsByPage[index] else { return }
            canvas.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            for rect in rects {
                // 页面坐标（y 向上）→ 位图坐标（y 向下）。
                let flipped = CGRect(x: rect.minX,
                                     y: pageCanvasRect.height - rect.maxY,
                                     width: rect.width, height: rect.height)
                canvas.fill(flipped)
            }
        }
        guard let paintedCount else { return nil }
        let report = PDFRedactionVerifier.verify(
            source: sourceURL, output: url,
            redactedPages: Set(rectsByPage.keys), rectsByPage: rectsByPage)
        if !report.isVerified {
            try? FileManager.default.removeItem(at: url)
        }
        return PDFRedactionVerificationOutcome(pages: paintedCount, verification: report)
    }

    /// 矩形批注。`type` 不带斜杠（"Square"），常量 `PDFAnnotationSubtype.square.rawValue`
    /// 带（"/Square"）——两边直接比永远不相等（2026-12-13 实测：涂黑候选恒为 0）。
    private static func isRectangle(_ annotation: PDFAnnotation) -> Bool {
        let expected = PDFAnnotationSubtype.square.rawValue.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return annotation.type == expected
    }

    /// 查看器「导出涂黑副本」的候选（v0.9.21 ⑦-1b）：文档里的矩形批注框（矩形工具
    /// 画的那些）就是涂黑区域。返回 (涉及的页数, 框数)。
    func redactionCandidates() -> (pages: Int, rects: Int) {
        var pages = 0
        var rects = 0
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let count = page.annotations.filter(Self.isRectangle).count
            if count > 0 {
                pages += 1
                rects += count
            }
        }
        return (pages, rects)
    }

    /// 把全部矩形批注框涂黑，输出新文件。每页各自校验并钳进页面；任一页失败整体
    /// 不做（不留"只涂了一半"的副本）。批注本身不动——副本里被涂页已是图片。
    /// 导出后独立回读验证；失败删除输出并返回 failed 报告。
    func redactRectangleAnnotationsVerified(to url: URL) -> PDFRedactionVerificationOutcome? {
        if securityRefusal(output: url) != nil {
            return nil
        }
        var rectsByPage: [Int: [CGRect]] = [:]
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let pageRect = page.bounds(for: .mediaBox)
            let boxes = page.annotations.filter(Self.isRectangle)
            guard !boxes.isEmpty else { continue }
            let raw = boxes.map { box -> [Double] in
                // 描边可能让框略微越界：先钳进页面再交给纯逻辑校验。
                let clamped = box.bounds.intersection(pageRect)
                return [clamped.minX, clamped.minY, clamped.width, clamped.height]
            }
            switch PDFSecurityCore.redactRects(raw, pageRect: pageRect) {
            case .success(let validated): rectsByPage[index] = validated
            case .failure: return nil
            }
        }
        guard !rectsByPage.isEmpty else { return nil }
        return redactValidatedVerified(rectsByPage, to: url)
    }

    /// 兼容旧入口：仅在验证通过时返回涂黑页数。
    func redactRectangleAnnotations(to url: URL) -> Int? {
        guard let outcome = redactRectangleAnnotationsVerified(to: url),
              outcome.verification.isVerified else { return nil }
        return outcome.pages
    }

    /// 文字水印：逐页平铺（内容/透明度/角度/字号可调），输出新文件。
    func watermark(text: String, opacity: Double, angle: Double, fontSize: CGFloat,
                   pages: [Int]?, to url: URL) -> Int? {
        if securityRefusal(output: url) != nil {
            return nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let targets = Set(pages ?? Array(0..<document.pageCount))
        let color = CGColor(red: 0.6, green: 0.6, blue: 0.6, alpha: min(1, max(0.05, opacity)))
        let font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(cgColor: color) ?? .gray]
        let line = NSAttributedString(string: trimmed, attributes: attributes)
        let lineSize = line.size()
        let paintedCount = rebuildRasterized(to: url) { index, canvas, pageRect, _ in
            guard targets.isEmpty || targets.contains(index) else { return }
            for position in PDFSecurityCore.watermarkPositions(
                pageRect: pageRect, textWidth: lineSize.width, textHeight: lineSize.height) {
                canvas.saveGState()
                canvas.translateBy(x: position.x + lineSize.width / 2,
                                   y: position.y + lineSize.height / 2)
                canvas.rotate(by: CGFloat(angle) * .pi / 180)
                line.draw(at: CGPoint(x: -lineSize.width / 2, y: -lineSize.height / 2))
                canvas.restoreGState()
            }
        }
        guard let paintedCount else { return nil }
        return paintedCount
    }

    /// 打开密码（PDFKit 标准加密）：输出新文件；密码只经请求体与输入框。
    func encrypt(userPassword: String, to url: URL) -> Bool {
        if securityRefusal(output: url) != nil {
            return false
        }
        guard !userPassword.isEmpty,
              document.write(to: url, withOptions: [
                  PDFDocumentWriteOption.userPasswordOption: userPassword,
                  PDFDocumentWriteOption.ownerPasswordOption: userPassword,
              ]) else {
            return false
        }
        return true
    }
}
