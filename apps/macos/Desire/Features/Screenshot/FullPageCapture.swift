//
//  FullPageCapture.swift
//  Desire
//
//  整页截图 PNG 长图（v0.8.91 件 1）：`createPDF` 的整页 PDF → 按
//  `LongImagePolicy` 渲染成 PNG。菜单「整页截图（PNG）」、桥
//  `POST /screenshot/fullpage {format:"png"}` 与 Agent `screenshotFullPage`
//  共用这一条管线。
//
//  **分片**（E2E 首跑抓到）：PDF 规格的单页上限是 14400pt（200in），`createPDF`
//  超出部分被静默截掉——实测 15 带/30 带页面产物同为 14400pt。所以更长的页面
//  分片截取：临时给 `<html>` 一个负的上边距把文档顶上去，逐片出 PDF，渲染时
//  按偏移拼回一张（或按策略均分的几段）。
//

import AppKit
import CoreGraphics
import Foundation
import WebKit

nonisolated enum FullPageCapture {

    struct Rendered: Sendable {
        let url: URL
        let width: Int
        let height: Int
    }

    struct Output: Sendable {
        let files: [Rendered]
        /// 实际渲染倍率（PDF pt → 像素）。
        let scale: Double
        /// 从首选倍率降过档。
        let downgraded: Bool
        /// 切成了多段。
        let split: Bool
        /// 截取前后文档高度差超过 5%：懒加载/无限滚动页只截到**已加载**的内容。
        let truncated: Bool
    }

    struct CaptureError: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// 文件名里的时间戳（与 `ScreenshotCapture.defaultFilename()` 同格式）。
    static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"
        return formatter
    }()

    /// PDF 单页规格上限（14400pt = 200in）；`createPDF` 超出即被截断。
    static let pdfPageLimit: Double = 14_400
    /// 分片步长：留出余量，不踩规格边界。
    static let sliceStep: Double = 14_000
    /// 分片数保险（280 万 pt 的页面；正常页面远达不到）。
    static let maxSlices = 200

    /// 一片整页 PDF。
    struct Slice: Sendable {
        let data: Data
        /// 本片顶边距页面顶边的距离（pt）。
        let offset: Double
    }

    /// 截取结果：若干片 PDF + 文档高度（`truncated` 的判定依据）。
    struct Captured: Sendable {
        let slices: [Slice]
        /// 规划用的页面高（pt = CSS px × pageZoom）；单片时以 PDF 实际页高为准。
        let pageHeight: Double
        let heightBefore: Double
        let heightAfter: Double
    }

    /// 后台渲染的结果。
    struct RenderResult: Sendable {
        let files: [Rendered]
        let scale: Double
        let downgraded: Bool
    }

    // MARK: - 截取

    /// 取当前页面的整页 PDF（页面超过规格上限时分片）。
    @MainActor
    static func capture(webView: WKWebView) async throws -> Captured {
        // 先等页面高度稳定（最多 1.5s）：刚加载完还在长高的页面（懒加载/瀑布流）
        // 让它先长，截到的才完整。静态页面只多花一次 150ms 的复核。
        var heightBefore = try await documentHeight(webView)
        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(150))
            let next = try await documentHeight(webView)
            guard next != heightBefore else { break }
            heightBefore = next
        }
        let zoom = Double(webView.pageZoom)
        let heightPoints = heightBefore * zoom
        var slices: [Slice] = []
        if heightPoints <= sliceStep {
            slices = [Slice(data: try await makePDF(webView), offset: 0)]
        } else {
            var offset = 0.0
            var hiddenFixed = false
            do {
                // 首片保留 fixed/sticky（它们只出现在页首一次）；从第二片起隐藏——
                // 否则每一片顶部都会重复一遍悬浮导航/按钮。
                while offset < heightPoints && slices.count < maxSlices {
                    try await shiftDocument(webView, cssPixels: offset / zoom)
                    if offset > 0 && !hiddenFixed {
                        hiddenFixed = try await hideFixedElements(webView)
                    }
                    slices.append(Slice(data: try await makePDF(webView), offset: offset))
                    offset += sliceStep
                }
                try await shiftDocument(webView, cssPixels: 0)
                if hiddenFixed { try await restoreFixedElements(webView) }
            } catch {
                // 页面状态必须还原：负边距/隐藏的固定元素不能留给用户。
                try? await shiftDocument(webView, cssPixels: 0)
                if hiddenFixed { try? await restoreFixedElements(webView) }
                throw error
            }
        }
        // 截完隔一小会儿再量一次：页面还在长 = 只截到了当时已加载的内容。
        var heightAfter = try await documentHeight(webView)
        try await Task.sleep(for: .milliseconds(200))
        heightAfter = max(heightAfter, try await documentHeight(webView))
        return Captured(slices: slices, pageHeight: heightPoints,
                        heightBefore: heightBefore, heightAfter: heightAfter)
    }

    @MainActor
    private static func documentHeight(_ webView: WKWebView) async throws -> Double {
        let value: Any? = try await webView.evaluateJavaScript(
            "Math.max(document.documentElement.scrollHeight, document.body ? document.body.scrollHeight : 0)")
        return (value as? NSNumber)?.doubleValue ?? 0
    }

    @MainActor
    private static func makePDF(_ webView: WKWebView) async throws -> Data {
        let data: Data = await withCheckedContinuation { continuation in
            webView.createPDF(configuration: WKPDFConfiguration()) { result in
                switch result {
                case .success(let data): continuation.resume(returning: data)
                case .failure: continuation.resume(returning: Data())
                }
            }
        }
        guard !data.isEmpty else {
            throw CaptureError(message: String(localized: "Full-page capture failed (the page may be blank)"))
        }
        return data
    }

    /// 把文档整体上移 `cssPixels`（负上边距），让下一段内容落到 PDF 的可截范围内。
    /// 首次改动前记下页面自己的 `margin-top`，传 0 时原样还原（含优先级）。
    @MainActor
    private static func shiftDocument(_ webView: WKWebView, cssPixels: Double) async throws {
        let script = """
            (function (css) {
              var root = document.documentElement;
              if (css > 0) {
                if (!window.__desireFullPageMargin) {
                  window.__desireFullPageMargin = [
                    root.style.getPropertyValue('margin-top'),
                    root.style.getPropertyPriority('margin-top')];
                }
                root.style.setProperty('margin-top', '-' + css + 'px', 'important');
              } else if (window.__desireFullPageMargin) {
                var saved = window.__desireFullPageMargin;
                if (saved[0]) root.style.setProperty('margin-top', saved[0], saved[1]);
                else root.style.removeProperty('margin-top');
                window.__desireFullPageMargin = null;
              }
              window.scrollTo({ top: 0, left: 0, behavior: 'instant' });
              return root.getBoundingClientRect().top;
            })(\(Int(cssPixels)))
            """
        _ = try await webView.evaluateJavaScript(script)
    }

    /// 从第二片起隐藏 fixed/sticky 元素（`visibility: hidden`，不改变排版——
    /// 改成 static 会让它们挤进文档流、把后面的内容顶下去）。
    /// 返回是否改动过（用于决定要不要还原）。
    @MainActor
    private static func hideFixedElements(_ webView: WKWebView) async throws -> Bool {
        let value: Any? = try await webView.evaluateJavaScript("""
            (function () {
              var all = document.querySelectorAll('body *');
              var hidden = [];
              var limit = Math.min(all.length, 20000);
              for (var i = 0; i < limit; i++) {
                var el = all[i];
                var position = getComputedStyle(el).position;
                if (position === 'fixed' || position === 'sticky') {
                  hidden.push([el, el.style.getPropertyValue('visibility'), el.style.getPropertyPriority('visibility')]);
                  el.style.setProperty('visibility', 'hidden', 'important');
                }
              }
              window.__desireFullPageHidden = hidden;
              return hidden.length;
            })()
            """)
        return ((value as? NSNumber)?.intValue ?? 0) > 0
    }

    @MainActor
    private static func restoreFixedElements(_ webView: WKWebView) async throws {
        _ = try await webView.evaluateJavaScript("""
            (function () {
              var hidden = window.__desireFullPageHidden;
              if (!hidden) return 0;
              for (var i = 0; i < hidden.length; i++) {
                var entry = hidden[i];
                if (entry[1]) entry[0].style.setProperty('visibility', entry[1], entry[2]);
                else entry[0].style.removeProperty('visibility');
              }
              window.__desireFullPageHidden = null;
              return hidden.length;
            })()
            """)
    }

    // MARK: - 落盘

    /// 一条龙：截取 → 渲染 → 落盘。渲染与 PNG 编码在后台线程。
    ///
    /// - Parameters:
    ///   - directory: 输出目录（调用方保证存在）。
    ///   - baseName: 不带扩展名；多段时追加 `-01`、`-02`…
    ///   - preferredScale: 首选倍率（Retina 传 2）。
    @MainActor
    static func captureToFile(webView: WKWebView,
                              directory: URL,
                              baseName: String,
                              preferredScale: Double = 2) async throws -> Output {
        let captured = try await capture(webView: webView)
        return try await write(captured: captured, directory: directory, baseName: baseName,
                               preferredScale: preferredScale)
    }

    /// 已截好的整页 PDF 直接渲染落盘（渲染在后台线程）。
    static func write(captured: Captured,
                      directory: URL,
                      baseName: String,
                      preferredScale: Double = 2) async throws -> Output {
        let rendered = try await Task.detached(priority: .userInitiated) {
            try render(captured: captured, directory: directory, baseName: baseName,
                       preferredScale: preferredScale)
        }.value
        let before = captured.heightBefore
        let truncated = before > 0 && abs(captured.heightAfter - before) > before * 0.05
        return Output(files: rendered.files,
                      scale: rendered.scale,
                      downgraded: rendered.downgraded,
                      split: rendered.files.count > 1,
                      truncated: truncated)
    }

    /// 已打开的一片 PDF。
    private struct OpenedSlice {
        let page: CGPDFPage
        let box: CGRect
        let offset: Double
    }

    /// PDF → PNG 文件。CPU 密集（渲染 + PNG 编码），调用方放后台线程。
    static func render(captured: Captured,
                       directory: URL,
                       baseName: String,
                       preferredScale: Double) throws -> RenderResult {
        var slices: [OpenedSlice] = []
        for slice in captured.slices {
            guard let provider = CGDataProvider(data: slice.data as CFData),
                  let document = CGPDFDocument(provider),
                  let page = document.page(at: 1) else {
                throw CaptureError(message: String(localized: "Full-page capture failed (the page may be blank)"))
            }
            let box = page.getBoxRect(.mediaBox)
            guard box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0 else {
                throw CaptureError(message: String(localized: "Full-page capture failed (the page may be blank)"))
            }
            slices.append(OpenedSlice(page: page, box: box, offset: slice.offset))
        }
        guard let first = slices.first else {
            throw CaptureError(message: String(localized: "Full-page capture failed (the page may be blank)"))
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // 单片以 PDF 实际页高为准（短页面不出空白）；多片按量到的文档高规划。
        let pageHeight = slices.count == 1 ? first.box.height : captured.pageHeight
        let plan = LongImagePolicy.plan(pageWidth: first.box.width, pageHeight: pageHeight,
                                        preferredScale: preferredScale)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var files: [Rendered] = []
        do {
            for segment in plan.segments {
                let image = try renderSegment(slices: slices, pageWidth: first.box.width,
                                              segment: segment, scale: plan.scale,
                                              pixelWidth: plan.pixelWidth,
                                              pixelHeight: plan.pixelHeight, colorSpace: colorSpace)
                let name = LongImagePolicy.filename(base: baseName, index: segment.index,
                                                    count: plan.segments.count)
                let url = directory.appendingPathComponent(name)
                try writePNG(image, to: url)
                files.append(Rendered(url: url, width: plan.pixelWidth, height: plan.pixelHeight))
            }
        } catch {
            // 不留半套产物：多段里任一段失败，已写出的段一并清掉。
            for file in files { try? FileManager.default.removeItem(at: file.url) }
            throw error
        }
        return RenderResult(files: files, scale: plan.scale, downgraded: plan.downgraded)
    }

    /// 渲染一段。位图第 0 行是图像**顶部**（PDF 是左下原点），段内坐标自段顶向下，
    /// 换算到上下文坐标是 `段高 − y`。每一片只画它在本段里的可见范围（裁剪），
    /// 片与片之间的重叠由裁剪消化。
    private static func renderSegment(slices: [OpenedSlice],
                                      pageWidth: Double,
                                      segment: LongImagePolicy.Segment,
                                      scale: Double,
                                      pixelWidth: Int,
                                      pixelHeight: Int,
                                      colorSpace: CGColorSpace) throws -> CGImage {
        guard let context = CGContext(
            data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8,
            bytesPerRow: 0, space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw CaptureError(message: String(localized: "Could not create the full-page image (the page is too large)"))
        }
        // 白底：透明区域不落成黑块。
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        for slice in slices {
            // 本片顶边在段内（自段顶向下）的位置。
            let top = slice.offset - segment.top
            let visibleTop = max(0, top)
            let visibleBottom = min(segment.height, top + slice.box.height)
            guard visibleBottom > visibleTop else { continue }
            context.saveGState()
            context.clip(to: CGRect(x: 0, y: segment.height - visibleBottom,
                                    width: pageWidth, height: visibleBottom - visibleTop))
            // 本片可见底边对应的 PDF 纵坐标（左下原点）。
            let pdfBottom = slice.box.minY + slice.box.height - (visibleBottom - top)
            context.translateBy(x: -slice.box.minX, y: (segment.height - visibleBottom) - pdfBottom)
            context.drawPDFPage(slice.page)
            context.restoreGState()
        }
        context.restoreGState()
        guard let image = context.makeImage() else {
            throw CaptureError(message: String(localized: "Could not create the full-page image (the page is too large)"))
        }
        return image
    }

    private static func writePNG(_ image: CGImage, to url: URL) throws {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw CaptureError(message: String(localized: "Failed to encode PNG"))
        }
        try png.write(to: url, options: .atomic)
    }
}
