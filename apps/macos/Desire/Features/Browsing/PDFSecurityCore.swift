import CoreGraphics
import Foundation

/// PDF 安全收尾的纯逻辑（v0.9.20 ⑦-2，进 harness）：涂黑区域校验、水印平铺
/// 几何与输出名。真正的 PDFKit/CGPDFContext 写入在 `PDFWorkbenchModel` 扩展。
nonisolated enum PDFSecurityCore {
    enum RedactError: Error, Equatable {
        case noRects
        case rectOutOfBounds
        case emptyRegion
    }

    /// 校验涂黑区域：至少一条、区域内非空、不越界（pageRect 为该页 mediaBox）。
    /// 相交/重叠的区域**合并成一个**（避免拼缝漏字）。
    static func redactRects(_ raw: [[Double]], pageRect: CGRect)
        -> Result<[CGRect], RedactError> {
        var rects: [CGRect] = []
        for r in raw where r.count >= 4 {
            let rect = CGRect(x: r[0], y: r[1], width: r[2], height: r[3])
            guard rect.width > 1, rect.height > 1 else { return .failure(.emptyRegion) }
            guard pageRect.contains(rect) else {
                return .failure(.rectOutOfBounds)
            }
            rects.append(rect)
        }
        guard !rects.isEmpty else { return .failure(.noRects) }
        return .success(merge(rects))
    }

    /// 矩形合并：相交即合一，直到不再变化。
    static func merge(_ rects: [CGRect]) -> [CGRect] {
        var out = rects
        var changed = true
        while changed {
            changed = false
            outer: for i in out.indices {
                for j in out.indices where j != i {
                    if out[i].intersects(out[j]) {
                        out[i] = out[i].union(out[j])
                        out.remove(at: j)
                        changed = true
                        break outer
                    }
                }
            }
        }
        return out.sorted { $0.minX == $1.minX ? $0.minY < $1.minY : $0.minX < $1.minX }
    }

    /// 水印平铺：在 pageRect 上以 step 间距平铺（旋转由调用方在画布上统一
    /// 处理），返回每个水印的绘制原点。
    static func watermarkPositions(pageRect: CGRect, textWidth: CGFloat,
                                   textHeight: CGFloat, step: CGFloat = 180)
        -> [CGPoint] {
        guard textWidth > 0, textHeight > 0, step > 0 else { return [] }
        var out: [CGPoint] = []
        var y: CGFloat = textHeight
        while y < pageRect.height + textHeight {
            var x: CGFloat = -textWidth
            while x < pageRect.width + textWidth {
                out.append(CGPoint(x: x, y: pageRect.height - y))
                x += step + textWidth
            }
            y += step + textHeight
        }
        return out
    }

    /// 输出名：`<名字>-安全副本.pdf` 一类后缀，保证不覆盖源文件。
    static func suggestedOutput(_ source: URL, suffix: String) -> URL {
        let base = source.deletingPathExtension().lastPathComponent
        return source.deletingLastPathComponent()
            .appendingPathComponent("\(base)-\(suffix).pdf")
    }
}
